@file:Suppress("UNUSED_PARAMETER")
package com.example.convoy_mesh
import android.content.Context
object ConvoyForegroundService { var isRunning: Boolean = true }
object WifiDirectLabService {
    var isActive = false
    fun start(context: Context, id: String, started: (Boolean) -> Unit, stopRequested: (String) -> Unit, stopped: (String, String) -> Unit) { error("LAB not used") }
    fun enableLocation(id:String):Boolean = error("LAB not used")
    fun stop(context: Context, id: String, onReleased: () -> Unit) { error("LAB not used") }
}
