package com.example.convoy_mesh

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Copied over MainActivity only in the isolated test checkout. Synthetic
// session IDs stand in for two P2P groups on separate physical devices.
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val keys = mapOf("organizer" to WifiDirectInviteKeys(), "joiner" to WifiDirectInviteKeys())
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ConvoyWifiDirectLabAdapter.METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                val id = call.argument<String>("sessionId")
                try {
                    val session = checkNotNull(id?.let { keys[it] })
                    if (call.method == "sealLabAead" || call.method == "openLabAead") {
                        WifiDirectLabAead.reply(call, result, id)
                    } else {
                        session.reply(call, result, id)
                    }
                } catch (_: Exception) {
                    result.error("WIFI_DIRECT_LAB_NATIVE", null, null)
                }
            }
    }
}
