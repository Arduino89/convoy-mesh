package com.example.convoy_mesh

import android.content.Intent
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Installed only in the isolated smoke build. Production keeps its system and
// LAB channels; this channel controls recreation and synthetic invite peers.
internal fun MainActivity.registerConvoySmoke(flutterEngine: FlutterEngine) {
    val messenger = flutterEngine.dartExecutor.binaryMessenger
    MethodChannel(messenger, "convoy_mesh/smoke").setMethodCallHandler { call, result ->
        when (call.method) {
            "recreate" -> {
                result.success(true)
                recreate()
            }
            "labLeaseActive" -> result.success(WifiDirectLabService.isActive)
            "stopFromNotification" -> {
                applicationContext.startService(Intent(applicationContext, WifiDirectLabService::class.java)
                    .setAction("convoy_mesh.WIFI_LAB_STOP")
                    .putExtra("session", call.argument<String>("sessionId")))
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    val keys = mutableMapOf("organizer" to WifiDirectInviteKeys(), "joiner" to WifiDirectInviteKeys())
    MethodChannel(messenger, "convoy_mesh/smoke_invite").setMethodCallHandler { call, result ->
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
