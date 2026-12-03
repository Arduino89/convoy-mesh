package com.example.convoy_mesh

import android.content.Context
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel

// Copied over MainActivity only in the isolated test checkout. Synthetic
// session IDs stand in for two P2P groups on separate physical devices.
class MainActivity : FlutterActivity() {
    companion object {
        private const val ENGINE = "convoy-smoke"
        private var generation = 0
        private var labAdapter: ConvoyWifiDirectLabAdapter? = null
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine? =
        FlutterEngineCache.getInstance().get(ENGINE)
    override fun shouldDestroyEngineWithHost() = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        if (generation == 0) {
            super.configureFlutterEngine(flutterEngine)
            FlutterEngineCache.getInstance().put(ENGINE, flutterEngine)
            labAdapter = ConvoyWifiDirectLabAdapter(applicationContext) { false }.also {
                it.registerChannels(flutterEngine.dartExecutor.binaryMessenger)
            }
        }
        checkNotNull(labAdapter).attachHost(this)
        generation++
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "convoy_mesh/system")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "locationActivityGeneration" -> result.success(generation)
                    "recreateForGpsSmoke" -> {
                        result.success(true)
                        recreate()
                    }
                    "hasLabEventSubscriber" -> result.success(labAdapter?.hasEventSubscriber == true)
                    "exerciseLabLease" -> exerciseLabLease(result)
                    else -> result.notImplemented()
                }
            }
        val keys = mutableMapOf("organizer" to WifiDirectInviteKeys(), "joiner" to WifiDirectInviteKeys())
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ConvoyWifiDirectLabAdapter.METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                val id = call.argument<String>("sessionId")
                try {
                    if (call.method == "stopAll") {
                        id?.let { keys.remove(it) }
                        result.success(true)
                    } else if (call.method == "sealLabAead" || call.method == "openLabAead") {
                        WifiDirectLabAead.reply(call, result, id?.takeIf { keys.containsKey(it) })
                    } else {
                        val session = checkNotNull(id?.let { keys[it] })
                        session.reply(call, result, id)
                    }
                } catch (_: Exception) {
                    result.error("WIFI_DIRECT_LAB_NATIVE", null, null)
                }
            }
    }

    override fun onDestroy() {
        labAdapter?.detachHost(this)
        super.onDestroy()
    }

    private fun exerciseLabLease(result: MethodChannel.Result) {
        val app = applicationContext
        val first = "smoke-lease-first"
        var requested = false
        WifiDirectLabService.start(app, first, { started ->
            if (!started) result.error("LAB_LEASE_START", null, null)
            else {
                app.startService(Intent(app, WifiDirectLabService::class.java)
                    .setAction("convoy_mesh.WIFI_LAB_STOP").putExtra("session", first))
            }
        }, { requested = it == first }) { _, reason ->
            if (!requested || reason != "notification_stop" || WifiDirectLabService.isActive) {
                result.error("LAB_LEASE_FALLBACK", null, null)
            } else {
                val second = "smoke-lease-second"
                WifiDirectLabService.start(app, second, { started ->
                    if (!started) result.error("LAB_LEASE_RESTART", null, null)
                    else WifiDirectLabService.stop(app, second) {
                        result.success(!WifiDirectLabService.isActive)
                    }
                }, {}, { _, _ -> })
            }
        }
    }
}
