package com.example.convoy_mesh

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.wifi.WifiManager
import android.net.wifi.WpsInfo
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pDevice
import android.net.wifi.p2p.WifiP2pManager
import android.net.wifi.p2p.nsd.WifiP2pDnsSdServiceInfo
import android.net.wifi.p2p.nsd.WifiP2pDnsSdServiceRequest
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import java.util.Locale
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Isolated native adapter for the Wi-Fi Direct Offline Lab (First Gate).
 *
 * Uses Android platform [WifiP2pManager] and [WifiP2pConfig] only.
 * - Lazy initialization: zero receivers or P2P channels are created in Outdoor +20.
 * - Isolated LAB requires Bluetooth OFF. Shared Outing reuses P2P under its existing foreground owner.
 * - Never exposes hardware MAC addresses, device names, or group SSIDs/passphrases
 *   to Flutter or logs; discovered peers are mapped in-memory to ephemeral
 *   synthetic slot IDs (`peer-01`, `peer-02`, ...) and cleared on [stopAll].
 */
class ConvoyWifiDirectLabAdapter(
    context: Context,
    private val canStartBackground: () -> Boolean,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL = "convoy_mesh/wifi_direct_lab"
        const val EVENT_CHANNEL = "convoy_mesh/wifi_direct_lab_events"
        const val REQUEST_CODE_WIFI_P2P_PERMISSION = 4109
        private const val CONVOY_NAME_INSTANCE = "convoy-lab"
        private const val CONVOY_NAME_SERVICE = "_convoy-lab._tcp"
        private const val SHARED_NAME_SERVICE = "_convoy-outing._tcp"
        private const val CONVOY_NAME_FIELD = "label"
        // Android can replace the adapter before asynchronous release finishes.
        private var pendingCleanup: WifiDirectCleanup? = null
        private const val PERMISSION_NEARBY_WIFI_DEVICES = "android.permission.NEARBY_WIFI_DEVICES"
    }

    private val app: Context = context.applicationContext
    private var activity: Activity? = null
    private val handler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null

    private var p2pManager: WifiP2pManager? = null
    private var p2pChannel: WifiP2pManager.Channel? = null
    private var p2pReceiver: BroadcastReceiver? = null
    private var p2pBroadcastEnabled: Boolean? = null
    private var p2pChannelGeneration = 0
    private var p2pSession: WifiDirectSession? = null
    private var pendingDiscoverResult: MethodChannel.Result? = null
    private var pendingNameResult: MethodChannel.Result? = null
    private var advertisedService: WifiP2pDnsSdServiceInfo? = null
    private val cleaningSessionId get() = pendingCleanup?.sessionId
    private var pendingConnectResult: MethodChannel.Result? = null

    private val inviteKeys = WifiDirectInviteKeys()
    private var backgroundSessionId: String? = null
    // A separate, non-authoritative observer. Never pass a peer, TXT payload,
    // error string or invitation to it. Enabled only for a consented attempt.
    private var trace: P9RadioObserver? = null
    private var sharedSessionId: String? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    private fun createReceiver(session: WifiDirectSession) = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (!session.isActive) return
            when (intent?.action) {
                WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION -> {
                    val state = intent.getIntExtra(
                        WifiP2pManager.EXTRA_WIFI_STATE,
                        WifiP2pManager.WIFI_P2P_STATE_DISABLED,
                    )
                    val enabled = state == WifiP2pManager.WIFI_P2P_STATE_ENABLED
                    if (!enabled && p2pBroadcastEnabled != false) resetP2pTransport(session)
                    trace?.note("state", if (enabled) "enabled" else "disabled")
                    p2pBroadcastEnabled = enabled
                    emitEvent(
                        session,
                        mapOf(
                            "type" to "p2p_state_changed",
                            "enabled" to enabled,
                            "wifi_enabled" to isWifiEnabled(),
                        ),
                    )
                    if (enabled) requestCurrentConnectionInfo(session)
                }

                WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION -> {
                    trace?.note("peersChanged", "received")
                    requestCurrentPeers(session)
                }

                WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION -> {
                    requestCurrentConnectionInfo(session)
                }
            }
        }
    }

    fun registerChannels(messenger: BinaryMessenger) {
        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler(this)
        EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(this)
    }

    fun attachHost(host: Activity) {
        activity = host
    }

    fun detachHost(host: Activity) {
        if (activity !== host) return
        activity = null
        pendingPermissionResult?.error("PERMISSION_REQUEST_CANCELLED", null, null)
        pendingPermissionResult = null
        if (sharedSessionId != null && ConvoyForegroundService.isRunning) return
        val id = p2pSession?.id ?: backgroundSessionId ?: sharedSessionId ?: return
        stopAllInternal(id)
        // The EventChannel belongs to the cached engine. Keep its sink for
        // the route that is still listening across Activity recreation.
        eventSink?.success(mapOf("type" to "p2p_disconnected", "reason" to "activity_detached",
            "session_ended" to true, "session_id" to id))
    }

    fun stopSharedRuntime() {
        val id = sharedSessionId ?: return
        val session = p2pSession
        if (session?.id == id) endSession(session, "outing_runtime_stopped")
        else stopAllInternal(id)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "getEnvironmentStatus" -> result.success(buildEnvironmentStatus())
                "requestRequiredPermission" -> handleRequestRequiredPermission(result)
                "openWifiSettings" -> {
                    app.startActivity(
                        Intent(Settings.ACTION_WIFI_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    )
                    result.success(true)
                }
                "openBluetoothSettings" -> {
                    app.startActivity(
                        Intent(Settings.ACTION_BLUETOOTH_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    )
                    result.success(true)
                }
                "openLocationSettings" -> {
                    app.startActivity(
                        Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    )
                    result.success(true)
                }
                "openAppSettings" -> {
                    val intent = Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", app.packageName, null),
                    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    app.startActivity(intent)
                    result.success(true)
                }
                "discoverPeers" -> handleDiscoverPeers(call, result)
                "createOwnerGroup" -> handleCreateOwnerGroup(call, result)
                "connectPeer" -> handleConnectPeer(call, result)
                "advertiseConvoyName" -> handleAdvertiseConvoyName(call, result)
                "startSharedOutingRadio" -> {
                    val id = call.argument<String>("sessionId")
                    pendingCleanup?.let {
                        it.run()
                        result.error("P2P_CLEANUP_IN_PROGRESS", null, null)
                        return
                    }
                    val preflight = checkP2pPreflight(shared = true)
                    when {
                        id.isNullOrBlank() -> result.error("INVALID_SESSION", null, null)
                        preflight != null -> result.error(preflight.first, null, null)
                        p2pSession != null || backgroundSessionId != null || sharedSessionId != null ||
                            WifiDirectLabService.isActive -> result.error("P2P_OPERATION_IN_PROGRESS", null, null)
                        else -> {
                            sharedSessionId = id
                            trace = if (call.argument<Boolean>("observe") == true) {
                                P9RadioObserver({ System.nanoTime() / 1_000_000L }) { row ->
                                    eventSink?.success(row + ("session_id" to id))
                                }
                            } else null
                            // A Wi-Fi fallback in the preflight is not a P2P broadcast.
                            trace?.note("state", when (p2pBroadcastEnabled) {
                                true -> "enabled"
                                false -> "disabled"
                                null -> "unknown"
                            })
                            result.success(true)
                        }
                    }
                }
                "openSharedInvite" -> {
                    // A verified owner can replace its scoped announcement
                    // without disconnecting the first client or creating a radio.
                    val session = p2pSession
                    val manager = p2pManager
                    val channel = p2pChannel
                    val hint = WifiDirectSession.cleanSharedCode(call.argument<String>("hint"))
                        ?.takeUnless { it.startsWith("inv-") }
                    val code = WifiDirectSession.cleanSharedCode(call.argument<String>("room"))
                        ?.takeIf { it.startsWith("inv-") }
                    if (code != null && hint != null && session?.shared == true &&
                        session.id == call.argument<String>("sessionId") && session.wasGroupFormed &&
                        session.acceptsGroup(owner = true) && session.hostCode == hint &&
                        session.advertisedCode == hint && manager != null && channel != null
                    ) {
                        session.hostCode = code
                        updateNameAdvertisement(manager, channel, session, null) {
                            result.success(it && session.advertisedCode == code)
                        }
                    } else result.success(false)
                }
                "closeSharedInvite" -> {
                    val session = p2pSession
                    val manager = p2pManager
                    val channel = p2pChannel
                    val hint = WifiDirectSession.cleanSharedCode(call.argument<String>("hint"))
                        ?.takeUnless { it.startsWith("inv-") }
                    if (session?.shared == true && session.id == call.argument<String>("sessionId") &&
                        session.hostCode?.startsWith("inv-") == true && manager != null && channel != null
                    ) {
                        // Retire the public invite before advertising the scoped return hint.
                        session.hostCode = hint
                        updateNameAdvertisement(manager, channel, session, null) {
                            result.success(it && session.advertisedCode == hint)
                        }
                    } else {
                        // Failed before opening. Only a confirmed private
                        // advertisement on this live owner makes close a no-op.
                        result.success(session?.shared == true && session.id == sharedSessionId &&
                            session.id == call.argument<String>("sessionId") && session.wasGroupFormed &&
                            session.acceptsGroup(owner = true) && p2pBroadcastEnabled != false &&
                            manager != null && channel != null && advertisedService != null &&
                            hint != null && session.hostCode == hint && session.advertisedCode == hint)
                    }
                }
                "startBackgroundLab" -> {
                    val id = call.argument<String>("sessionId")
                    pendingCleanup?.let {
                        it.run()
                        result.error("P2P_CLEANUP_IN_PROGRESS", null, null)
                        return
                    }
                    if (id.isNullOrBlank() || activity == null || !canStartBackground() ||
                        checkP2pPreflight() != null || p2pSession != null ||
                        backgroundSessionId != null || sharedSessionId != null || WifiDirectLabService.isActive ||
                        (Build.VERSION.SDK_INT >= 33 && !hasPermission(Manifest.permission.POST_NOTIFICATIONS))
                    ) {
                        result.success(false)
                        return
                    }
                    backgroundSessionId = id
                    WifiDirectLabService.start(app, id, { started ->
                        if (!started && backgroundSessionId == id) backgroundSessionId = null
                        result.success(started)
                    }, { stoppingId ->
                        if (backgroundSessionId == stoppingId) {
                            eventSink?.success(mapOf("type" to "notification_stop_requested",
                                "session_id" to stoppingId))
                        }
                    }) { stoppedId, reason ->
                        if (backgroundSessionId == stoppedId) {
                            val session = p2pSession
                            if (session?.id == stoppedId) endSession(session, reason)
                            else {
                                stopAllInternal(stoppedId)
                                eventSink?.success(mapOf("type" to "p2p_disconnected",
                                    "reason" to reason, "session_ended" to true, "session_id" to stoppedId))
                            }
                        }
                    }
                }
                "createInviteKey", "deriveInviteKey" -> {
                    val activeId = backgroundSessionId?.takeIf { p2pSession?.id == it }
                    inviteKeys.reply(call, result, activeId)
                }
                "enableLabLocation" -> {
                    val id = call.argument<String>("sessionId")
                    result.success(id != null && id == backgroundSessionId &&
                        hasPermission(Manifest.permission.ACCESS_FINE_LOCATION) &&
                        WifiDirectLabService.enableLocation(id))
                }
                "sealLabAead", "openLabAead" -> {
                    val activeId = backgroundSessionId?.takeIf { p2pSession?.id == it }
                    WifiDirectLabAead.reply(call, result, activeId)
                }
                "stopAll" -> {
                    val sessionId = call.argument<String>("sessionId")
                    stopAllInternal(sessionId, result)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("WIFI_DIRECT_LAB_NATIVE", e.message ?: e.toString(), null)
        }
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        @Suppress("UNUSED_PARAMETER") permissions: Array<out String>,
        @Suppress("UNUSED_PARAMETER") grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_CODE_WIFI_P2P_PERMISSION) return false
        val callback = pendingPermissionResult
        pendingPermissionResult = null
        callback?.success(buildEnvironmentStatus())
        return true
    }

    private fun isWifiEnabled(): Boolean = try {
        (app.getSystemService(Context.WIFI_SERVICE) as? WifiManager)?.isWifiEnabled == true
    } catch (_: Exception) {
        false
    }

    private fun buildEnvironmentStatus(): Map<String, Any?> {
        val sdkInt = Build.VERSION.SDK_INT
        val pm = app.packageManager
        val wifiDirectFeatureSupported = pm.hasSystemFeature(PackageManager.FEATURE_WIFI_DIRECT)
        val manager = app.getSystemService(Context.WIFI_P2P_SERVICE) as? WifiP2pManager
        val wifiEnabled = isWifiEnabled()
        val bluetoothAdapter =
            (app.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter
        val bluetoothEnabled = try {
            bluetoothAdapter?.isEnabled == true
        } catch (_: SecurityException) {
            false
        }
        val nearbyWifiGranted = if (sdkInt >= 33) {
            hasPermission(PERMISSION_NEARBY_WIFI_DEVICES)
        } else {
            true
        }
        val fineLocationGranted = hasPermission(Manifest.permission.ACCESS_FINE_LOCATION)
        val requiredRuntimeGranted = if (sdkInt >= 33) nearbyWifiGranted else fineLocationGranted
        val requiredPermissionName =
            if (sdkInt >= 33) "NEARBY_WIFI_DEVICES" else "ACCESS_FINE_LOCATION"
        val locationServiceEnabled = isLocationServiceEnabled()
        val internetValidated = isInternetValidated()
        val manifestPermissionsOk = checkDeclaredManifestPermissions(sdkInt)

        return mapOf(
            "sdkInt" to sdkInt,
            "wifiDirectFeatureSupported" to wifiDirectFeatureSupported,
            "wifiP2pServiceAvailable" to (manager != null),
            "wifiEnabled" to wifiEnabled,
            "p2pStateEnabled" to (p2pBroadcastEnabled ?: wifiEnabled),
            "bluetoothEnabled" to bluetoothEnabled,
            "internetValidated" to internetValidated,
            "nearbyWifiPermissionGranted" to nearbyWifiGranted,
            "fineLocationPermissionGranted" to fineLocationGranted,
            "requiredRuntimePermissionGranted" to requiredRuntimeGranted,
            "requiredPermissionName" to requiredPermissionName,
            "locationServiceEnabled" to locationServiceEnabled,
            "manifestPermissionsOk" to manifestPermissionsOk,
            "foregroundServiceRunning" to ConvoyForegroundService.isRunning,
        )
    }

    private fun handleRequestRequiredPermission(result: MethodChannel.Result) {
        val sdkInt = Build.VERSION.SDK_INT
        val permissionToRequest = if (sdkInt >= 33) {
            PERMISSION_NEARBY_WIFI_DEVICES
        } else {
            Manifest.permission.ACCESS_FINE_LOCATION
        }
        if (hasPermission(permissionToRequest)) {
            result.success(buildEnvironmentStatus())
            return
        }
        if (pendingPermissionResult != null) {
            result.error("PERMISSION_REQUEST_IN_PROGRESS", "Richiesta permesso già in corso", null)
            return
        }
        val host = activity
        if (host == null) {
            result.error("PERMISSION_REQUEST_NO_ACTIVITY", null, null)
            return
        }
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(
            host,
            arrayOf(permissionToRequest),
            REQUEST_CODE_WIFI_P2P_PERMISSION,
        )
    }

    @SuppressLint("MissingPermission")
    private fun handleCreateOwnerGroup(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("sessionId")
        val shared = id != null && id == sharedSessionId
        val code = call.argument<String>("hostCode")
        val room = if (shared) WifiDirectSession.cleanSharedCode(code) else WifiDirectSession.cleanGroupCode(code)
        if (id.isNullOrBlank() || (!shared && id != backgroundSessionId) || room == null) {
            result.error("P2P_HOST_SESSION_REQUIRED", "Sessione di gruppo LAB non disponibile", null)
            return
        }
        val preflight = if (shared) checkP2pPreflight(shared = true) else checkP2pPreflight()
        if (preflight != null) {
            result.error(preflight.first, preflight.second, null)
            return
        }
        if (cleaningSessionId != null || pendingConnectResult != null ||
            pendingDiscoverResult != null || pendingNameResult != null ||
            (p2pSession != null && p2pSession?.id != id)
        ) {
            result.error("P2P_OPERATION_IN_PROGRESS", "Operazione Wi-Fi Direct in corso", null)
            return
        }
        val session = p2pSession ?: WifiDirectSession(id, shared).also { p2pSession = it }
        if (session.wasGroupFormed) {
            requestCurrentConnectionInfo(session)
            result.success(true)
            return
        }
        val (manager, channel) = ensureP2pChannelAndReceiver(session) ?: run {
            result.error("WIFI_P2P_UNAVAILABLE", "Canale Wi-Fi Direct non disponibile", null)
            return
        }
        pendingConnectResult = result
        session.hostCode = room
        val name = WifiDirectSession.cleanDeclaredName(call.argument<String>("declaredName"))
        val current = { session.isActive && pendingConnectResult === result && p2pChannel === channel }
        updateNameAdvertisement(manager, channel, session, name) { advertised ->
            if (!current()) return@updateNameAdvertisement
            if (!advertised || session.advertisedCode != room) {
                pendingConnectResult = null
                result.error("P2P_HOST_NOT_ADVERTISED", "Annuncio del gruppo non disponibile", null)
                return@updateNameAdvertisement
            }
            session.expectSharedGroup(owner = true)
            runP2pAction(current, observer = trace, stage = "createGroup", start = { manager.createGroup(channel, it) }) { outcome, code ->
                if (!current()) return@runP2pAction
                pendingConnectResult = null
                if (outcome == "accepted") {
                    result.success(true)
                } else {
                    result.error("P2P_CREATE_GROUP_FAILED", "Android non ha ancora confermato il gruppo", code)
                }
                // A delayed callback can coexist with a formed group.
                requestCurrentConnectionInfo(session)
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun handleDiscoverPeers(call: MethodCall, result: MethodChannel.Result) {
        val sessionId = call.argument<String>("sessionId")
        if (sessionId.isNullOrBlank()) {
            result.error("INVALID_SESSION", "Sessione Wi-Fi Direct mancante", null)
            return
        }
        val shared = sessionId == sharedSessionId
        if (sharedSessionId != null && !shared) {
            result.error("P2P_OPERATION_IN_PROGRESS", null, null)
            return
        }
        val preflightError = checkP2pPreflight(shared)
        if (preflightError != null) {
            result.error(preflightError.first, preflightError.second, null)
            return
        }
        if (cleaningSessionId != null || (p2pSession != null && p2pSession?.id != sessionId)) {
            result.error("P2P_CLEANUP_IN_PROGRESS", "Attendere la chiusura della sessione precedente", null)
            return
        }
        val session = p2pSession ?: WifiDirectSession(sessionId, shared).also { p2pSession = it }
        if (pendingDiscoverResult != null || pendingNameResult != null ||
            pendingConnectResult != null || session.wasGroupFormed
        ) {
            result.error("DISCOVERY_IN_PROGRESS", "Operazione Wi-Fi Direct già in corso", null)
            return
        }
        val (manager, channel) = ensureP2pChannelAndReceiver(session)
            ?: run {
                result.error("WIFI_P2P_UNAVAILABLE", "Canale WifiP2pManager non inizializzabile", null)
                return
            }

        pendingDiscoverResult = result
        // Android can restore the group before the new channel is ready.
        if (backgroundSessionId == sessionId && session.transportRevision > 0) {
            requestCurrentConnectionInfo(session)
        }
        val code = session.cleanCode(call.argument<String>("hostCode"))
        if (session.shared) {
            session.expectedCode = code
            if (code == null) {
                pendingDiscoverResult = null
                result.error("P2P_SHARED_HINT_REQUIRED", null, null)
                return
            }
        } else session.hostCode = code
        session.beginNameDiscovery()
        val revision = session.nameDiscoveryRevision
        val current = { session.isActive && session.nameDiscoveryAllowed &&
            session.nameDiscoveryRevision == revision && !session.wasGroupFormed }
        val name = if (shared) null else WifiDirectSession.cleanDeclaredName(call.argument<String>("declaredName"))

        fun finish(accepted: Boolean, code: Int? = null) {
            if (pendingDiscoverResult !== result) return
            pendingDiscoverResult = null
            if (accepted) {
                result.success(mapOf("accepted" to true))
                requestCurrentPeers(session)
            } else {
                session.nameDiscoveryAllowed = false
                val reason = code?.let(::p2pReasonToText) ?: "callback_unavailable"
                result.error("DISCOVER_PEERS_FAILED_${code ?: "UNAVAILABLE"}", "discoverPeers fallito: $reason", code)
            }
        }

        // Service discovery already scans for peers on Android. Only start the
        // generic scan if DNS-SD cannot be started, never alongside it.
        updateNameAdvertisement(manager, channel, session, name) { safe ->
            if (!safe || !current()) {
                finish(false)
                return@updateNameAdvertisement
            }
            discoverConvoyNames(manager, channel, session, current) { outcome ->
                if (outcome == "timed_out") {
                    finish(false)
                    endSession(session, "dns_sd_callback_timed_out")
                } else if (outcome == "accepted" || !current()) {
                    finish(outcome == "accepted")
                } else if (session.shared) {
                    finish(false)
                } else {
                    runP2pAction(current, start = { manager.discoverPeers(channel, it) }) { outcome, code ->
                        finish(outcome == "accepted", code)
                        if (outcome == "timed_out") endSession(session, "peer_scan_callback_timed_out")
                    }
                }
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun handleConnectPeer(call: MethodCall, result: MethodChannel.Result) {
        val session = p2pSession
        if (session == null || session.id != call.argument<String>("sessionId")) {
            result.error("INVALID_SESSION", "Ripetere la scoperta Wi-Fi Direct", null)
            return
        }
        val peerId = call.argument<String>("peerId")?.trim().orEmpty()
        val userConsented = call.argument<Boolean>("userConsented") == true
        if (!userConsented) {
            result.error("CONSENT_REQUIRED", "Consenso locale richiesto per connettersi al peer", null)
            return
        }
        if (peerId.isEmpty()) {
            result.error("INVALID_PEER_ID", "ID peer sintetico mancante", null)
            return
        }
        if (pendingConnectResult != null || pendingDiscoverResult != null || pendingNameResult != null) {
            result.error("CONNECT_IN_PROGRESS", "Richiesta Wi-Fi Direct già in corso: attendere o usare Stop", null)
            return
        }
        val preflightError = checkP2pPreflight(session.shared)
        if (preflightError != null) {
            emitEvent(
                session,
                mapOf(
                    "type" to "native_error",
                    "stage" to "connect_preflight",
                    "code" to preflightError.first,
                    "message" to preflightError.second,
                ),
            )
            result.error(preflightError.first, preflightError.second, null)
            return
        }
        val rawAddress = session.addressForPeer(peerId)
        if (rawAddress.isNullOrBlank() || session.shared &&
            (session.expectedCode == null || session.groupCodeForAddress(rawAddress) != session.expectedCode)) {
            result.error(
                "PEER_NOT_FOUND",
                "Peer $peerId non presente nella sessione corrente: ripetere la scoperta",
                null,
            )
            return
        }
        val (manager, channel) = ensureP2pChannelAndReceiver(session)
            ?: run {
                result.error("WIFI_P2P_UNAVAILABLE", "Canale WifiP2pManager non disponibile", null)
                return
            }

        session.nameDiscoveryAllowed = false
        pendingConnectResult = result

        fun reject(code: String, message: String, reasonCode: Int? = null) {
            if (!session.isActive || pendingConnectResult !== result) return
            pendingConnectResult = null
            emitEvent(
                session,
                mapOf(
                    "type" to "native_error",
                    "stage" to "connect_peer",
                    "code" to code,
                    "message" to message,
                ),
            )
            result.error(code, message, reasonCode)
        }

        // Let Android stop discovery as part of connect. An explicit
        // stopPeerDiscovery() can flush supplicant peer state before negotiation.
        val config = WifiP2pConfig().apply {
            deviceAddress = rawAddress
            if (session.shared) groupOwnerIntent = 0
            wps.setup = WpsInfo.PBC
        }
        session.expectSharedGroup(owner = false)
        val obs = observeRequest("connect")
        try {
            manager.connect(
                channel,
                config,
                object : WifiP2pManager.ActionListener {
                    override fun onSuccess() {
                        obs?.finish("accepted")
                        session.post(handler::post) {
                            if (!session.isActive || pendingConnectResult !== result) return@post
                            pendingConnectResult = null
                            result.success(
                                mapOf(
                                    "accepted" to true,
                                    "peer_id" to peerId,
                                ),
                            )
                            if (session.shared && !session.wasGroupFormed) requestCurrentConnectionInfo(session)
                        }
                    }

                    override fun onFailure(reasonCode: Int) {
                        obs?.finish("rejected", reasonCode)
                        session.post(handler::post) {
                            reject(
                                "CONNECT_PEER_FAILED_$reasonCode",
                                "connect($peerId) fallito: ${p2pReasonToText(reasonCode)} " +
                                    "(code=$reasonCode). Usare Stop su entrambi i telefoni, " +
                                    "ripetere la scoperta e connettere da uno solo.",
                                reasonCode,
                            )
                        }
                    }
                },
            )
        } catch (e: Exception) {
            obs?.finish("exception")
            reject("CONNECT_REQUEST_EXCEPTION", "Connessione P2P non avviata: ${e.javaClass.simpleName}")
        }
    }

    @SuppressLint("MissingPermission")
    private fun observeRequest(stage: String): P9RadioObserver.Call? {
        val observation = trace?.start(stage) ?: return null
        // Diagnostic deadline only. Do not retry or terminate the operation.
        handler.postDelayed({ observation.timeout() }, 5000L)
        return observation
    }

    @SuppressLint("MissingPermission")
    private fun requestCurrentPeers(session: WifiDirectSession) {
        val manager = p2pManager ?: return
        val channel = p2pChannel ?: return
        if (checkP2pPreflight(session.shared) != null) {
            trace?.note("requestPeers", "blocked")
            return
        }
        val obs = observeRequest("requestPeers")
        try {
            val revision = ++session.peerSnapshotRevision
            manager.requestPeers(channel) { peerList ->
                if (!session.isActive || session.peerSnapshotRevision != revision) {
                    obs?.finish("stale")
                    return@requestPeers
                }
                val devices = peerList?.deviceList ?: emptyList()
                obs?.finish("received", devices.size)
                val syntheticPeers = devices.mapNotNull { device ->
                    val rawAddress = device.deviceAddress?.trim()?.lowercase(Locale.ROOT).orEmpty()
                    if (session.shared && (session.expectedCode == null ||
                        session.groupCodeForAddress(rawAddress) != session.expectedCode)) return@mapNotNull null
                    val nameWasPending = session.declaredNameForAddress(rawAddress) == null
                    val syntheticId = session.peerForAddress(rawAddress) ?: return@mapNotNull null
                    val name = session.declaredNameForAddress(rawAddress)
                    if (nameWasPending && name != null) emitDnsSdStatus(session, "peer_mapping", "mapped")
                    mapOf(
                        "peer_id" to syntheticId,
                        "status" to deviceStatusToText(device.status),
                        "declared_name" to name,
                        "group_hint" to session.groupCodeForAddress(rawAddress),
                    )
                }
                obs?.note("filtered", syntheticPeers.size)
                emitEvent(
                    session,
                    mapOf(
                        "type" to "peers_updated",
                        "peer_count" to syntheticPeers.size,
                        "peers" to syntheticPeers,
                    ),
                )
            }
        } catch (e: SecurityException) {
            obs?.finish("denied")
            emitEvent(
                session,
                mapOf(
                    "type" to "native_error",
                    "stage" to "request_peers",
                    "code" to "PERMISSION_DENIED",
                    "message" to "Permesso mancante durante requestPeers",
                ),
            )
        }
    }

    @SuppressLint("MissingPermission")
    private fun requestCurrentConnectionInfo(session: WifiDirectSession) {
        if (p2pBroadcastEnabled == false) return
        val manager = p2pManager ?: return
        val channel = p2pChannel ?: return
        val obs = observeRequest("connectionInfo")
        try {
            val revision = ++session.connectionInfoRevision
            manager.requestConnectionInfo(channel) { info ->
                if (!session.isActive || session.connectionInfoRevision != revision) {
                    obs?.finish("stale")
                    return@requestConnectionInfo
                }
                obs?.finish(when {
                    info == null || !info.groupFormed -> "absent"
                    info.groupOwnerAddress == null -> "noAddress"
                    !session.acceptsGroup(info.isGroupOwner) -> "wrongRole"
                    info.isGroupOwner -> "owner"
                    else -> "client"
                })
                if (info != null && info.groupFormed && info.groupOwnerAddress != null) {
                    if (!session.acceptsGroup(info.isGroupOwner)) return@requestConnectionInfo
                    session.nameDiscoveryAllowed = false
                    session.wasGroupFormed = true
                    val formed = mapOf(
                        "type" to "group_formed",
                        "role" to if (info.isGroupOwner) "group_owner" else "client",
                        "is_group_owner" to info.isGroupOwner,
                        "group_owner_host" to info.groupOwnerAddress?.hostAddress.orEmpty(),
                    )
                    // P9 only needs connection info. The optional LAB client count can stall.
                    if (session.shared) {
                        emitEvent(session, formed)
                        return@requestConnectionInfo
                    }
                    try {
                        manager.requestGroupInfo(channel) { group ->
                            if (!session.isActive || !session.wasGroupFormed ||
                                session.connectionInfoRevision != revision
                            ) return@requestGroupInfo
                            emitEvent(session, formed + ("client_count" to (group?.clientList?.size ?: 0)))
                        }
                    } catch (_: SecurityException) {
                        emitEvent(session, formed + ("client_count" to 0))
                    }
                } else if (session.wasGroupFormed) {
                    session.wasGroupFormed = false
                    emitEvent(
                        session,
                        mapOf(
                            "type" to "p2p_disconnected",
                            "reason" to "p2p_group_lost",
                        ),
                    )
                }
            }
        } catch (_: Exception) {
            obs?.finish("exception")
        }
    }

    @SuppressLint("MissingPermission")
    private fun handleAdvertiseConvoyName(call: MethodCall, result: MethodChannel.Result) {
        val session = p2pSession
        val manager = p2pManager
        val channel = p2pChannel
        if (session == null || manager == null || channel == null ||
            session.id != call.argument<String>("sessionId")
        ) {
            result.success(false)
            return
        }
        if (pendingDiscoverResult != null || pendingConnectResult != null || pendingNameResult != null) {
            result.error("P2P_OPERATION_IN_PROGRESS", "Attendere l'operazione Wi-Fi Direct corrente", null)
            return
        }
        val name = WifiDirectSession.cleanDeclaredName(call.argument<String>("declaredName"))
        // Register on the next scan if the group is already active.
        if (name != null && !session.nameDiscoveryAllowed) {
            result.success(true)
            return
        }
        pendingNameResult = result
        val scanActive = session.nameDiscoveryAllowed && !session.wasGroupFormed
        fun finish(safe: Boolean) {
            if (pendingNameResult !== result) return
            pendingNameResult = null
            if (safe) result.success(true)
            else result.error("NAME_ADVERTISEMENT_UNAVAILABLE", "Annuncio del nome non disponibile", null)
        }
        updateNameAdvertisement(manager, channel, session, name) { safe ->
            if (safe && scanActive && session.nameDiscoveryAllowed && !session.wasGroupFormed) {
                session.beginNameDiscovery(clearNames = false)
                val revision = session.nameDiscoveryRevision
                discoverConvoyNames(manager, channel, session, {
                    session.isActive && session.nameDiscoveryAllowed &&
                        session.nameDiscoveryRevision == revision && !session.wasGroupFormed
                }) { outcome ->
                    finish(true)
                    if (outcome == "timed_out") endSession(session, "dns_sd_callback_timed_out")
                }
            } else finish(safe)
        }
    }

    private fun emitDnsSdStatus(
        session: WifiDirectSession,
        stage: String,
        outcome: String,
        details: Map<String, Any?> = emptyMap(),
    ) {
        emitEvent(session, mapOf("type" to "dns_sd_status", "stage" to stage, "outcome" to outcome) + details)
    }

    private fun runP2pAction(
        current: () -> Boolean,
        onBusyRetry: (() -> Unit)? = null,
        observer: P9RadioObserver? = null,
        stage: String = "discovery",
        start: (WifiP2pManager.ActionListener) -> Unit,
        complete: (String, Int?) -> Unit,
    ) {
        fun attempt(mayRetry: Boolean) {
            if (!current()) {
                complete("unavailable", null)
                return
            }
            val observation = observer?.start(stage)
            val callback = WifiDirectActionReply { outcome, code ->
                if (observation != null && !current()) observation.note("stale")
                if (current() && mayRetry && code == WifiP2pManager.BUSY) {
                    observer?.note(stage, "busyRetry")
                    onBusyRetry?.invoke()
                    handler.postDelayed({ attempt(false) }, 350L)
                } else {
                    complete(if (current()) outcome else "unavailable", code)
                }
            }
            // The one-shot reply owns operational completion. The captured
            // observer can still record a later Android callback for this call.
            val timeout = Runnable {
                observation?.timeout()
                callback.finish("timed_out")
            }
            handler.postDelayed(timeout, 1_500L)
            try {
                start(object : WifiP2pManager.ActionListener {
                    override fun onSuccess() {
                        handler.removeCallbacks(timeout)
                        observation?.finish("accepted")
                        callback.finish("accepted")
                    }

                    override fun onFailure(reason: Int) {
                        handler.removeCallbacks(timeout)
                        observation?.finish("rejected", reason)
                        callback.finish("rejected", reason)
                    }
                })
            } catch (_: RuntimeException) {
                handler.removeCallbacks(timeout)
                observation?.finish("unavailable")
                callback.finish("unavailable")
            }
        }
        attempt(onBusyRetry != null)
    }

    @SuppressLint("MissingPermission")
    private fun updateNameAdvertisement(
        manager: WifiP2pManager,
        channel: WifiP2pManager.Channel,
        session: WifiDirectSession,
        name: String?,
        complete: (Boolean) -> Unit,
    ) {
        val room = session.hostCode
        if ((name == null && room == null && advertisedService == null) ||
            (advertisedService != null && session.requestedName == name && session.advertisedCode == room)
        ) {
            complete(true)
            return
        }
        val revision = session.transportRevision
        val current = { session.isActive && session.transportRevision == revision &&
            p2pChannel === channel && p2pBroadcastEnabled != false }
        fun add() {
            if ((name == null && room == null) || !current()) {
                complete(current())
                return
            }
            val fields = mutableMapOf<String, String>()
            if (name != null) fields[CONVOY_NAME_FIELD] = name
            if (room != null) fields["room"] = room
            val info = WifiP2pDnsSdServiceInfo.newInstance(CONVOY_NAME_INSTANCE, nameService(session), fields)
            runDnsAction(session, "advertisement", current, { manager.addLocalService(channel, info, it) }) { outcome ->
                if (outcome == "accepted") {
                    advertisedService = info
                    session.requestedName = name
                    session.advertisedCode = room
                }
                if (outcome == "timed_out") {
                    complete(false)
                    endSession(session, "name_advertisement_callback_timed_out")
                } else if (outcome == "unavailable" && session.shared && room?.startsWith("inv-") == true && current()) {
                    // A throwing platform call does not prove that the public
                    // service was never installed. Tear down the whole session.
                    complete(false)
                    endSession(session, "name_advertisement_unconfirmed")
                } else {
                    complete(current())
                }
            }
        }
        val previous = advertisedService
        if (previous == null) {
            add()
            return
        }
        runDnsAction(session, "remove_advertisement", current, { manager.removeLocalService(channel, previous, it) }) { outcome ->
            if (outcome == "accepted") {
                session.requestedName = null
                session.advertisedCode = null
                advertisedService = null
                add()
            } else if (current()) {
                // Do not retain an old name when Android cannot confirm removal.
                complete(false)
                endSession(session, "name_advertisement_cleanup_failed")
            } else {
                complete(false)
            }
        }
    }

    private fun runDnsAction(
        session: WifiDirectSession,
        stage: String,
        current: () -> Boolean,
        start: (WifiP2pManager.ActionListener) -> Unit,
        complete: (String) -> Unit,
    ) = runP2pAction(
        current,
        observer = trace, stage = stage,
        onBusyRetry = { emitDnsSdStatus(session, stage, "retrying", mapOf("android_code" to WifiP2pManager.BUSY)) },
        start = start,
    ) { outcome, code ->
        if (current()) {
            val details = if (code == null) emptyMap() else mapOf("android_code" to code)
            emitDnsSdStatus(session, stage, outcome, details)
        }
        complete(outcome)
    }

    @SuppressLint("MissingPermission")
    private fun discoverConvoyNames(
        manager: WifiP2pManager,
        channel: WifiP2pManager.Channel,
        session: WifiDirectSession,
        current: () -> Boolean,
        complete: (String) -> Unit,
    ) {
        try {
            val observer = trace
            observer?.note("dnsListener", "call")
            manager.setDnsSdResponseListeners(channel, { _, _, _ ->
                if (current()) observer?.note("dnsService", "received")
            }) { domain, txt, peer ->
                if (!current()) return@setDnsSdResponseListeners
                val matches = domain.trimEnd('.').equals("$CONVOY_NAME_INSTANCE.${nameService(session)}.local", ignoreCase = true)
                val address = peer.deviceAddress?.trim()?.lowercase(Locale.ROOT).orEmpty()
                val groupChanged = matches && session.receiveGroupCode(address, txt["room"])
                observer?.note("dnsTxt", when {
                    !matches -> "otherDomain"
                    address.isEmpty() -> "noAddress"
                    session.groupCodeForAddress(address) == null -> "missing"
                    session.groupCodeForAddress(address) != session.expectedCode -> "different"
                    else -> "match"
                })
                val mapping = if (matches) session.mapDeclaredName(address, txt[CONVOY_NAME_FIELD]) else null
                session.countTxt(matches, mapping)?.let { emitDnsSdStatus(session, "txt", "received", it) }
                if (groupChanged || (matches && session.recheckMissingPeer(address)) ||
                    mapping == WifiDirectSession.NameMapping.MAPPED ||
                    mapping == WifiDirectSession.NameMapping.WAITING_PEER
                ) requestCurrentPeers(session)
            }
            observer?.note("dnsListener", "accepted")
            fun query() {
                runDnsAction(session, "query", current, { manager.discoverServices(channel, it) }) { outcome -> complete(outcome) }
            }
            if (session.nameRequestRegistered) {
                query()
            } else {
                val request = WifiP2pDnsSdServiceRequest.newInstance(CONVOY_NAME_INSTANCE, nameService(session))
                runDnsAction(session, "add_request", current, { manager.addServiceRequest(channel, request, it) }) { outcome ->
                    session.nameRequestRegistered = outcome == "accepted"
                    if (session.nameRequestRegistered) query() else complete(outcome)
                }
            }
        } catch (_: RuntimeException) {
            if (current()) trace?.note("dnsListener", "exception")
            if (current()) emitDnsSdStatus(session, "query", "unavailable")
            complete("unavailable")
        }
    }

    private fun nameService(session: WifiDirectSession) =
        if (session.shared) SHARED_NAME_SERVICE else CONVOY_NAME_SERVICE

    private fun checkP2pPreflight(shared: Boolean = false): Pair<String, String>? {
        if (shared && !ConvoyForegroundService.isRunning) return "OUTING_RUNTIME_REQUIRED" to "Uscita terminata"
        val status = buildEnvironmentStatus()
        if (status["wifiDirectFeatureSupported"] != true || status["wifiP2pServiceAvailable"] != true) {
            return "WIFI_DIRECT_UNSUPPORTED" to "Wi-Fi Direct non supportato dal dispositivo (PackageManager)"
        }
        if (!shared && status["bluetoothEnabled"] == true) {
            return "BLUETOOTH_MUST_BE_OFF" to "Bluetooth attivo: spegnere il Bluetooth per eseguire il laboratorio Wi-Fi Direct isolato"
        }
        if (status["wifiEnabled"] != true) {
            return "WIFI_DISABLED" to "Wi-Fi disabilitato: attivare il Wi-Fi (senza connessione Internet)"
        }
        if (status["requiredRuntimePermissionGranted"] != true) {
            val perm = status["requiredPermissionName"] ?: "NEARBY_WIFI_DEVICES"
            return "PERMISSION_DENIED" to "Permesso runtime $perm non concesso"
        }
        if (status["locationServiceEnabled"] != true) {
            return "LOCATION_SERVICES_DISABLED_P2P" to
                "Attiva Posizione nelle impostazioni Android per la scoperta Wi-Fi Direct"
        }
        return null
    }

    private fun ensureP2pChannelAndReceiver(session: WifiDirectSession): Pair<WifiP2pManager, WifiP2pManager.Channel>? {
        var manager = p2pManager
        if (manager == null) {
            manager = app.getSystemService(Context.WIFI_P2P_SERVICE) as? WifiP2pManager ?: return null
            p2pManager = manager
        }
        var channel = p2pChannel
        if (channel == null) {
            val generation = ++p2pChannelGeneration
            channel = manager.initialize(app, Looper.getMainLooper()) {
                session.post(handler::post) {
                    if (generation != p2pChannelGeneration) return@post
                    if (backgroundSessionId == session.id) {
                        p2pChannel = null
                        resetP2pTransport(session)
                        emitEvent(session, mapOf("type" to "p2p_disconnected",
                            "reason" to "p2p_channel_disconnected"))
                    } else endSession(session, "p2p_channel_disconnected")
                }
            } ?: return null
            p2pChannel = channel
        }
        if (p2pReceiver == null) {
            val receiver = createReceiver(session)
            val filter = IntentFilter().apply {
                addAction(WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION)
                addAction(WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION)
                addAction(WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION)
                addAction(WifiP2pManager.WIFI_P2P_THIS_DEVICE_CHANGED_ACTION)
            }
            if (Build.VERSION.SDK_INT >= 33) {
                app.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                app.registerReceiver(receiver, filter)
            }
            p2pReceiver = receiver
        }
        return manager to channel
    }

    private fun endSession(session: WifiDirectSession, reason: String) {
        if (!session.isActive) return
        stopAllInternal(session.id)
        eventSink?.success(mapOf("type" to "p2p_disconnected", "reason" to reason,
            "session_ended" to true, "session_id" to session.id))
    }

    private fun stopAllInternal(
        sessionId: String? = p2pSession?.id ?: backgroundSessionId ?: sharedSessionId,
        result: MethodChannel.Result? = null,
    ) {
        fun reply(released: Boolean) {
            if (released) result?.success(true)
            else result?.error("P2P_CLEANUP_INCOMPLETE", null, null)
        }
        val pending = pendingCleanup
        if (pending != null && sessionId == pending.sessionId) {
            pending.run(::reply)
            return
        }
        if (sessionId == null || (p2pSession?.id != sessionId && backgroundSessionId != sessionId && sharedSessionId != sessionId)) {
            reply(true)
            return
        }

        val shared = sessionId == sharedSessionId
        val observer = trace
        trace = null
        inviteKeys.clear()
        backgroundSessionId = null
        sharedSessionId = null
        val hadP2pSession = p2pSession != null || p2pChannel != null
        p2pSession?.invalidate()
        p2pSession = null
        cancelPendingP2pActions()
        advertisedService = null
        var firstChannel = p2pChannel
        p2pChannel = null
        p2pChannelGeneration++
        p2pBroadcastEnabled = null
        p2pReceiver?.let { receiver ->
            try {
                app.unregisterReceiver(receiver)
            } catch (_: IllegalArgumentException) {
            }
        }
        p2pReceiver = null

        val cleanup = WifiDirectCleanup(sessionId, release = { complete ->
            var radioReleased = false
            var leaseReleased = shared
            var settled = false
            val deadline = Runnable {
                settled = true
                complete(false)
            }
            handler.postDelayed(deadline, 5_000L)
            fun finish(released: Boolean) {
                if (settled) return
                settled = true
                handler.removeCallbacks(deadline)
                complete(released)
            }
            fun resolve() {
                if (radioReleased && leaseReleased) finish(true)
            }

            if (!shared) try {
                WifiDirectLabService.stop(app, sessionId) {
                    leaseReleased = true
                    resolve()
                }
            } catch (_: RuntimeException) {
                // The deadline reports that release could not be confirmed.
            }
            if (!hadP2pSession) {
                radioReleased = true
                resolve()
            } else {
                val manager = p2pManager ?: app.getSystemService(Context.WIFI_P2P_SERVICE) as? WifiP2pManager
                val channel = firstChannel ?: try {
                    manager?.initialize(app, Looper.getMainLooper(), null)
                } catch (_: RuntimeException) {
                    null
                }
                firstChannel = null
                if (manager == null || channel == null) {
                    finish(false)
                } else {
                    releaseP2p(manager, channel, observer, { !settled }) { cleared ->
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                            try {
                                channel.close()
                            } catch (_: RuntimeException) {
                            }
                        }
                        if (!cleared) finish(false)
                        else {
                            radioReleased = true
                            resolve()
                        }
                    }
                }
            }
        }, finished = { pendingCleanup = null })
        pendingCleanup = cleanup
        cleanup.run(::reply)
    }

    @SuppressLint("MissingPermission")
    private fun releaseP2p(
        manager: WifiP2pManager,
        channel: WifiP2pManager.Channel,
        observer: P9RadioObserver?,
        current: () -> Boolean,
        complete: (Boolean) -> Unit,
    ) {
        for (request in listOf<() -> Unit>(
            { manager.clearLocalServices(channel, null) },
            { manager.clearServiceRequests(channel, null) },
            { manager.stopPeerDiscovery(channel, null) },
            { manager.cancelConnect(channel, null) },
        )) {
            try {
                request()
            } catch (_: RuntimeException) {
            }
        }
        runP2pAction(current, onBusyRetry = {}, observer = observer, stage = "removeGroup",
            start = { manager.removeGroup(channel, it) },
        ) { _, _ ->
            // Android can reject removeGroup when there was no group to remove.
            // Verify the actual state before acknowledging either outcome.
            fun checkAbsent(remaining: Int) {
                if (!current()) {
                    complete(false)
                    return
                }
                val obs = observer?.start("cleanupCheck")
                val reply = WifiDirectActionReply { outcome, _ ->
                    if (outcome == "absent") complete(true)
                    else if (remaining > 0) handler.postDelayed({ checkAbsent(remaining - 1) }, 200L)
                    else complete(false)
                }
                handler.postDelayed({
                    obs?.timeout()
                    reply.finish("timed_out")
                }, 350L)
                try {
                    manager.requestGroupInfo(channel) { group ->
                        val result = if (group == null) "absent" else "present"
                        obs?.finish(result)
                        reply.finish(result)
                    }
                } catch (_: RuntimeException) {
                    obs?.finish("unavailable")
                    reply.finish("unavailable")
                }
            }
            checkAbsent(3)
        }
    }

    private fun resetP2pTransport(session: WifiDirectSession) {
        session.resetTransport()
        advertisedService = null
        cancelPendingP2pActions()
    }

    private fun cancelPendingP2pActions() {
        pendingDiscoverResult?.error("DISCOVERY_CANCELLED", "Scoperta P2P annullata", null)
        pendingDiscoverResult = null
        pendingNameResult?.error("NAME_ADVERTISEMENT_CANCELLED", "Annuncio annullato", null)
        pendingNameResult = null
        pendingConnectResult?.error("CONNECT_CANCELLED", "Connessione P2P annullata", null)
        pendingConnectResult = null
    }

    private fun hasPermission(permission: String): Boolean =
        ContextCompat.checkSelfPermission(app, permission) == PackageManager.PERMISSION_GRANTED

    private fun isLocationServiceEnabled(): Boolean {
        val lm = app.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return false
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                lm.isLocationEnabled
            } else {
                lm.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                    lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
            }
        } catch (_: Exception) {
            false
        }
    }

    internal fun isInternetValidated(): Boolean {
        val cm = app.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return false
        return try {
            val active = cm.activeNetwork ?: return false
            val caps = cm.getNetworkCapabilities(active) ?: return false
            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
        } catch (_: Exception) {
            false
        }
    }

    private fun checkDeclaredManifestPermissions(sdkInt: Int): Boolean {
        return try {
            val pkgInfo = if (Build.VERSION.SDK_INT >= 33) {
                app.packageManager.getPackageInfo(
                    app.packageName,
                    PackageManager.PackageInfoFlags.of(PackageManager.GET_PERMISSIONS.toLong()),
                )
            } else {
                @Suppress("DEPRECATION")
                app.packageManager.getPackageInfo(app.packageName, PackageManager.GET_PERMISSIONS)
            }
            val declared = pkgInfo.requestedPermissions?.toSet() ?: emptySet()
            val baseOk = declared.contains(Manifest.permission.ACCESS_WIFI_STATE) &&
                declared.contains(Manifest.permission.CHANGE_WIFI_STATE) &&
                declared.contains(Manifest.permission.INTERNET)
            if (sdkInt >= 33) {
                baseOk && declared.contains(PERMISSION_NEARBY_WIFI_DEVICES)
            } else {
                baseOk && declared.contains(Manifest.permission.ACCESS_FINE_LOCATION)
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun deviceStatusToText(status: Int): String = when (status) {
        WifiP2pDevice.AVAILABLE -> "available"
        WifiP2pDevice.INVITED -> "invited"
        WifiP2pDevice.CONNECTED -> "connected"
        WifiP2pDevice.FAILED -> "failed"
        WifiP2pDevice.UNAVAILABLE -> "unavailable"
        else -> "unknown"
    }

    private fun p2pReasonToText(reasonCode: Int): String = when (reasonCode) {
        WifiP2pManager.P2P_UNSUPPORTED -> "p2p_unsupported"
        WifiP2pManager.BUSY -> "framework_busy"
        WifiP2pManager.ERROR -> "internal_error"
        WifiP2pManager.NO_SERVICE_REQUESTS -> "no_service_requests"
        else -> "unknown_reason"
    }

    private fun emitEvent(session: WifiDirectSession, payload: Map<String, Any?>) {
        val sink = eventSink ?: return
        val revision = session.transportRevision
        session.post(handler::post) {
            if (eventSink === sink && (payload["type"] == "p2p_state_changed" ||
                    session.transportRevision == revision)) {
                sink.success(payload + ("session_id" to session.id))
            }
        }
    }
}
