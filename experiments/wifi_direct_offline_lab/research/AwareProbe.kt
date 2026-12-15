package lab.convoy.aware

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.net.*
import android.net.wifi.aware.*
import android.os.*
import android.view.WindowManager
import android.widget.*
import java.net.DatagramSocket
import java.net.InetSocketAddress
import java.security.SecureRandom
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec
import android.location.*
import android.content.Intent
import android.view.View

class AwareProbe : Activity() {
    private val ui = Handler(Looper.getMainLooper())
    private val cm by lazy { getSystemService(ConnectivityManager::class.java)!! }
    private val gps by lazy { getSystemService(LocationManager::class.java)!! }
    private lateinit var screen: TextView
    private lateinit var map: Viewport
    private lateinit var history: CheckBox
    private lateinit var setup: LinearLayout
    private lateinit var save: Button
    private lateinit var local: CheckBox
    private var summary: String? = null
    private var current: Trial? = null
    private val gate = UploadGate()
    private fun now() = SystemClock.elapsedRealtime()

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        val panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            val pad = (24*resources.displayMetrics.density).toInt()
            setPadding(pad,pad*2,pad,pad*2)
        }
        panel.addView(TextView(this).apply {
            textSize = 23f
            text = "Convoy Aware LAB  ·  API ${Build.VERSION.SDK_INT}"
        })
        setup = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        panel.addView(setup)
        fun input(label: String) = EditText(this).apply {
            hint = label
            isSaveEnabled = false
            isSingleLine = true
            importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
            setup.addView(this)
        }
        val secret = input("Codice monouso · 32 cifre hex")
        secret.inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD
        setup.addView(Button(this).apply {
            text = "Genera codice per i tre tester"
            setOnClickListener {
                secret.setText(ByteArray(16).also { SecureRandom().nextBytes(it) }.joinToString("") { "%02x".format(it) })
            }
        })
        fun option(label: String) = CheckBox(this).apply { text = label; isSaveEnabled = false }
        val admit = option("Ammetto i tester con questo codice. Solo radio per 120 s salvo scelta GPS.")
        setup.addView(admit)
        val name = input("Nome GPS · 1–16 lettere, cifre, _ o -")
        name.inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
        val share = option("Prova pratica · condivido nome e GPS preciso con i vicini diretti del codice per max 10 min. Stop revoca.")
        setup.addView(share)
        local = option("Diagnostica locale facoltativa in memoria · esiti, tempi, batteria e ID di prova. Deseleziona per cancellare.")
        local.setOnCheckedChangeListener { _, checked ->
            if (!checked) {
                current?.report = null
                gate.reset(false,false)
                summary = null
                save.visibility = View.GONE
            }
        }
        setup.addView(option("PostHog EU disattivato · consenso separato richiesto").apply { isEnabled = false })
        val roles = LinearLayout(this)
        setup.addView(roles)
        screen = TextView(this).apply { textSize = 16f }
        for (role in 0..2) roles.addView(Button(this).apply {
            text = "Avvia " + "ABC"[role]
            setOnClickListener {
                if (current != null) return@setOnClickListener
                val key = secret.text.toString()
                val practice = share.isChecked
                val user = if (practice) name.text.toString() else null
                if (!admit.isChecked || !key.matches(Regex("[a-f0-9]{32}")) || user != null && !nickname.matches(user)) {
                    screen.text = "Verifica codice, ammissione e nome se usi GPS"
                    return@setOnClickListener
                }
                summary = null
                save.visibility = View.GONE
                val generation = gate.reset(local.isChecked,false)
                val report = if (local.isChecked) Report(key,role,practice,Source.sha) else null
                fun fail(outcome: Outcome) {
                    screen.text = outcome.name
                    record(report,generation,outcome,Array(2){ Phase.IDLE },EchoStats(),0)
                }
                if (!packageManager.hasSystemFeature(PackageManager.FEATURE_WIFI_AWARE))
                    return@setOnClickListener fail(Outcome.UNSUPPORTED)
                report?.feature = true
                val needed = mutableListOf<String>()
                if (Build.VERSION.SDK_INT >= 33) needed.add(Manifest.permission.NEARBY_WIFI_DEVICES)
                if (Build.VERSION.SDK_INT < 33 || practice) {
                    needed.add(Manifest.permission.ACCESS_COARSE_LOCATION)
                    needed.add(Manifest.permission.ACCESS_FINE_LOCATION)
                }
                if (needed.any { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }) {
                    fail(Outcome.PERMISSION)
                    screen.text = "Permessi necessari · poi ripeti Avvia"
                    requestPermissions(needed.toTypedArray(),1)
                    return@setOnClickListener
                }
                val manager = getSystemService(WifiAwareManager::class.java)
                try {
                    if (manager == null || !manager.isAvailable) return@setOnClickListener fail(Outcome.UNAVAILABLE)
                } catch (_: SecurityException) {
                    return@setOnClickListener fail(Outcome.PERMISSION)
                } catch (_: RuntimeException) {
                    return@setOnClickListener fail(Outcome.API)
                }
                report?.available = true
                if (practice && !gps.isProviderEnabled(LocationManager.GPS_PROVIDER))
                    return@setOnClickListener fail(Outcome.GPS_OFF)
                secret.text.clear()
                name.text.clear()
                share.isChecked = false
                admit.isChecked = false
                local.isEnabled = local.isChecked
                setup.visibility = View.GONE
                history.isChecked = false
                if (practice) {
                    map.visibility = View.VISIBLE
                    history.visibility = View.VISIBLE
                }
                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                val trial = Trial(manager, role, user, report, generation)
                current = trial
                trial.safe { trial.start(key) }
            }
        },LinearLayout.LayoutParams(0,-2,1f))
        panel.addView(Button(this).apply {
            text = "Stop"
            setOnClickListener { current?.end(Outcome.STOP) }
        })
        panel.addView(screen)
        history = option("Mostra solo storia")
        history.visibility = View.GONE
        panel.addView(history)
        map = Viewport(this).apply { visibility = View.GONE }
        panel.addView(map,-1,(260*resources.displayMetrics.density).toInt())
        panel.addView(local)
        save = Button(this).apply {
            visibility = View.GONE
            text = "Esporta riepilogo · scegli memoria privata"
            setOnClickListener {
                startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    type = "application/json"
                    addCategory(Intent.CATEGORY_OPENABLE)
                    putExtra(Intent.EXTRA_TITLE,"aware.json")
                },2)
            }
        }
        panel.addView(save)
        setContentView(ScrollView(this).apply { addView(panel) })
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode,resultCode,data)
        if (requestCode != 2 || resultCode != RESULT_OK) return
        val uri = data?.data ?: return
        val bytes = summary?.toByteArray() ?: return
        runCatching { checkNotNull(contentResolver.openOutputStream(uri)).use { it.write(bytes) } }
            .onFailure { screen.append("\nEsportazione fallita") }
    }

    private fun record(report: Report?, generation: Long, outcome: Outcome, phases: Array<Phase>, stats: EchoStats, duration: Long) {
        if (report == null) return
        summary = report.json(outcome,phases,stats,duration)
        gate.offer(generation,report,outcome,phases,stats,duration)
        save.visibility = View.VISIBLE
    }

    override fun onStop() {
        current?.end(Outcome.BACKGROUND)
        super.onStop()
    }

    private inner class Trial(val manager: WifiAwareManager, val role: Int, val user: String?,
                              var report: Report?, val generation: Long) {
        private val start = now()
        private val life = Lifetime()
        private val registrations = mutableListOf<ConnectivityManager.NetworkCallback>()
        private val sockets = mutableListOf<DatagramSocket>()
        private var session: WifiAwareSession? = null
        private val stats = EchoStats()
        private val paths = arrayOfNulls<Network>(2)
        private val phase = Array(2) { Phase.IDLE }
        private val tracks = Array(3) { Track() }
        private val names = arrayOf("Io","AB","BC")
        private val receivers = Array(2) { Receiver() }
        private val expired = BooleanArray(3)
        @Volatile private var sample: Sample? = null
        private var listener: LocationListener? = null
        private fun battery() = getSystemService(BatteryManager::class.java)?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: -1
        private val initialBattery = if (report != null) battery() else -1
        private val tick = object : Runnable {
            override fun run() {
                if (current !== this@Trial) return
                val elapsed = now()-start
                if (elapsed >= (if(user == null) 120000 else 600000)) return end(Outcome.FINISHED)
                stats.tick(elapsed)
                render("${elapsed/1000} s")
                if (user != null) {
                    map.now = now()
                    map.history = history.isChecked
                    map.tracks = names.zip(tracks)
                    map.invalidate()
                    for (i in tracks.indices) {
                        if (i != 0 && phase[i-1] == Phase.IDLE) continue
                        val p = tracks[i].live
                        val status = when {
                            p == null -> "attesa GPS"
                            p.fresh(map.now) -> "live"
                            else -> {
                                if (!expired[i]) report?.let { it.expired++ }
                                expired[i] = true
                                "scaduto"
                            }
                        }
                        screen.append("\n${listOf("Io","AB","BC")[i]} · ${names[i]} · $status" + if(p == null) "" else " ${(map.now-p.time)/1000}s ±${p.accuracy.toInt()}m")
                    }
                }
                ui.postDelayed(this,1000)
            }
        }
        private var resources = -1
        private fun render(state: String) {
            fun side(i: Int) = if (current === this && now()-start-stats.last[i] in 0..1999) "diretto" else if (phase[i] == Phase.NDP) "NDP · senza echo" else phase[i].name
            screen.text = "$state · NDP iniziali $resources\nAB ${side(0)} · BC ${side(1)}\n" +
                "Echo ${stats.ok.joinToString("/")} · primo ms ${stats.first.joinToString("/")}\nDoppi ${stats.overlap}"
        }
        fun safe(block: () -> Unit) {
            if (current !== this) return
            try { block() }
            catch (_: SecurityException) { end(Outcome.PERMISSION) }
            catch (_: Exception) { end(Outcome.API) }
        }
        fun end(reason: Outcome) {
            if (current !== this) return
            current = null
            life.stop {
                sample = null
                ui.removeCallbacks(tick)
                listener?.let { runCatching { gps.removeUpdates(it) } }
                sockets.forEach { it.close() }
                registrations.forEach { runCatching { cm.unregisterNetworkCallback(it) } }
                runCatching { session?.close() }
            }
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            map.tracks = emptyList()
            map.visibility = View.GONE
            history.visibility = View.GONE
            local.isEnabled = true
            setup.visibility = View.VISIBLE
            report?.let { r ->
                val finalBattery = battery()
                if (initialBattery in 0..100 && finalBattery in 0..100) r.batteryDelta = finalBattery-initialBattery
            }
            record(report,generation,reason,phase,stats,now()-start)
            render(reason.name)
        }
        fun start(key: String) {
            resources = manager.availableAwareResources?.availableDataPathsCount ?: -1
            report?.resources = resources
            if (user != null) {
                val callback = LocationListener { loc -> safe {
                    val p = Fix(loc.latitude,loc.longitude,loc.accuracy,loc.elapsedRealtimeNanos/1000000)
                    if (loc.isMock || p.time < start || !p.fresh(now()) || !p.plausible(tracks[0].live)) {
                        report?.let { it.drops++ }
                    } else {
                        if (sample == null) report?.firstFix = now()-start
                        tracks[0].accept(p)
                        expired[0] = false
                        sample = Sample(user,p)
                    }
                } }
                listener = callback
                gps.requestLocationUpdates(LocationManager.GPS_PROVIDER,1000L,0f,callback,mainLooper)
            }
            tick.run()
            manager.attach(object : AttachCallback() {
                override fun onAttachFailed() = end(Outcome.ATTACH)
                override fun onAttached(s: WifiAwareSession) {
                    if (current !== this@Trial) return s.close()
                    session = s
                    safe {
                        if (role < 2) discover(s, role, true, key)
                        if (role > 0) discover(s, role-1, false, key)
                    }
                }
            }, ui)
        }
        private fun discover(s: WifiAwareSession, edge: Int, publish: Boolean, key: String) {
            fun derive(label: String) = Mac.getInstance("HmacSHA256").apply {
                init(SecretKeySpec(key.toByteArray(), "HmacSHA256"))
            }.doFinal("${user != null}-$edge-$label".toByteArray()).joinToString("") { "%02x".format(it) }
            val name = "cm-" + derive("service").take(24)
            val pass = derive("psk").take(48)
            phase[edge] = Phase.DISCOVERY
            val cb = object : DiscoverySessionCallback() {
                lateinit var discovery: DiscoverySession
                var requested = false
                var selected: PeerHandle? = null
                override fun onPublishStarted(p: PublishDiscoverySession) { discovery = p }
                override fun onSubscribeStarted(p: SubscribeDiscoverySession) { discovery = p }
                override fun onSessionConfigFailed() { phase[edge] = Phase.CONFIG }
                var retries = 0
                override fun onMessageSendFailed(id: Int) = safe {
                    phase[edge] = Phase.MESSAGE
                    if (++retries <= 2) ui.postDelayed({ safe {
                        if (phase[edge] == Phase.MESSAGE)
                            selected?.let { discovery.sendMessage(it,id,byteArrayOf(id.toByte())) }
                    } },500)
                }
                override fun onServiceDiscovered(peer: PeerHandle, info: ByteArray?, filter: List<ByteArray>?) = safe {
                    if (!publish && selected == null) {
                        selected = peer
                        discovery.sendMessage(peer, 1, byteArrayOf(1))
                    }
                }
                override fun onMessageReceived(peer: PeerHandle, data: ByteArray) = safe {
                    if (requested || !data.contentEquals(byteArrayOf(if (publish) 1 else 2))) return@safe
                    if (!publish && peer != selected) return@safe
                    selected = peer
                    requested = true
                    val spec = WifiAwareNetworkSpecifier.Builder(discovery, peer).setPskPassphrase(pass).build()
                    val req = NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_WIFI_AWARE)
                        .setNetworkSpecifier(spec).build()
                    val net = object : ConnectivityManager.NetworkCallback() {
                        var launched = false
                        var socket: DatagramSocket? = null
                        override fun onUnavailable() { phase[edge] = Phase.TIMEOUT }
                        override fun onLost(network: Network) {
                            paths[edge] = null
                            stats.last[edge] = -10000
                            phase[edge] = Phase.LOST
                            socket?.close()
                        }
                        override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = safe capsBlock@{
                            val addr = (caps.transportInfo as? WifiAwareNetworkInfo)?.peerIpv6Addr ?: return@capsBlock
                            if (!launched) {
                                if (paths[1-edge] == network) {
                                    phase[edge] = Phase.CONFIG
                                    return@capsBlock
                                }
                                paths[edge] = network
                                launched = true
                                phase[edge] = Phase.NDP
                                report?.let { r -> r.ndpPeak = maxOf(r.ndpPeak,paths.count { it != null }) }
                                val udp = DatagramSocket(null)
                                socket = udp
                                sockets.add(udp)
                                network.bindSocket(udp)
                                val port = 41810 + edge
                                udp.bind(InetSocketAddress(port))
                                udp.connect(addr, port)
                                Thread { echo(udp, edge) }.start()
                            }
                        }
                    }
                    phase[edge] = Phase.REQUEST
                    cm.requestNetwork(req, net, ui, 30000)
                    registrations.add(net)
                    if (publish) discovery.sendMessage(peer, 2, byteArrayOf(2))
                }
            }
            if (publish) s.publish(PublishConfig.Builder().setServiceName(name).build(), cb, ui)
            else s.subscribe(SubscribeConfig.Builder().setServiceName(name).build(), cb, ui)
        }
        private fun echo(sock: DatagramSocket, edge: Int) {
            echo(sock, life, user != null, ::now, { sample }, {
                ui.post { safe { phase[edge] = Phase.UDP } }
            }) { at, sent, payload ->
                ui.post { safe {
                    if (!sock.isClosed) {
                        stats.echo(edge,at-start)
                        report?.let { it.rttSum += at-sent }
                        if (payload.isNotEmpty()) {
                            val received = receivers[edge].decode(payload,sent,now())
                            if (received == null) report?.let { it.drops++ }
                            else {
                                names[edge+1] = received.name
                                tracks[edge+1].accept(received.fix)
                                expired[edge+1] = false
                                report?.let { it.direct++ }
                            }
                        }
                    }
                } }
            }
        }
    }
}
