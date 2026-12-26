package com.example.convoy_mesh

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import okhttp3.Cache
import okhttp3.Call
import okhttp3.Callback
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import java.io.File
import java.io.IOException
import java.util.concurrent.TimeUnit

/** Owns only the requests admitted by a foreground Wi-Fi LAB map. */
internal class WifiLabBasemap(
    private val app: Context,
    private val foreground: () -> Boolean,
    private val validatedInternet: () -> Boolean,
) {
    private data class Lease(val token: Int, val group: String)
    @Volatile private var lease: Lease? = null
    private val connectivity = app.getSystemService(ConnectivityManager::class.java)
    private val client = lazy {
        OkHttpClient.Builder()
            .cache(Cache(File(app.cacheDir, "wifi-lab-tiles"), 16L * 1024 * 1024))
            .callTimeout(10, TimeUnit.SECONDS)
            .followRedirects(false)
            .followSslRedirects(false)
            .retryOnConnectionFailure(false)
            .addInterceptor { chain ->
                val request = chain.request()
                if (!allowed(request.tag(Lease::class.java))) throw IOException("Tile lease ended")
                chain.proceed(request)
            }
            .addNetworkInterceptor { chain ->
                val request = chain.request()
                if (!allowed(request.tag(Lease::class.java))) throw IOException("Tile lease ended")
                chain.proceed(request)
            }
            .build()
    }
    private val networkCallback = object : ConnectivityManager.NetworkCallback() {
        override fun onLost(network: Network) = cancelIfOffline()
        override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = cancelIfOffline()
    }

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "convoy_mesh/wifi_basemap").setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(foreground() && WifiDirectLabService.activeSessionId != null && validatedInternet())
                "open" -> result.success(open(call.arguments as? Int))
                "close" -> {
                    if (lease?.token == call.arguments) close()
                    result.success(null)
                }
                "tile" -> load(call, result)
                "attribution" -> {
                    if (allowed(lease)) {
                        val intent = Intent(Intent.ACTION_VIEW, Uri.parse("https://www.openstreetmap.org/copyright"))
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        runCatching { app.startActivity(intent) }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun open(token: Int?): Boolean {
        val group = WifiDirectLabService.activeSessionId ?: return false
        if (token == null || !foreground() || !validatedInternet() || connectivity == null) return false
        close()
        return try {
            connectivity.registerDefaultNetworkCallback(networkCallback)
            lease = Lease(token, group)
            true
        } catch (_: RuntimeException) {
            false
        }
    }

    fun close() {
        if (lease == null) return
        lease = null
        if (client.isInitialized()) client.value.dispatcher.cancelAll()
        runCatching { connectivity?.unregisterNetworkCallback(networkCallback) }
    }

    private fun cancelIfOffline() {
        if (!validatedInternet() && client.isInitialized()) client.value.dispatcher.cancelAll()
    }

    private fun allowed(requestLease: Lease?): Boolean = requestLease != null &&
        requestLease === lease && requestLease.group == WifiDirectLabService.activeSessionId &&
        foreground() && validatedInternet()

    private fun load(call: MethodCall, result: MethodChannel.Result) {
        val current = lease
        val zoom = call.argument<Int>("z")
        val x = call.argument<Int>("x")
        val y = call.argument<Int>("y")
        val request = tileRequest(zoom, x, y)
        if (current == null || current.token != call.argument<Int>("lease") || !allowed(current) || request == null) {
            result.success(null)
            return
        }
        client.value.newCall(request.newBuilder().tag(Lease::class.java, current).build())
            .enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) = result.success(null)
                override fun onResponse(call: Call, response: Response) {
                    val bytes = runCatching {
                        response.use {
                            val body = it.body ?: return@use null
                            if (!allowed(current) || !it.isSuccessful || body.contentType()?.toString() != "image/png") return@use null
                            val source = body.source()
                            if (source.request(512L * 1024 + 1)) return@use null
                            source.readByteArray()
                        }
                    }.getOrNull()
                    result.success(bytes.takeIf { allowed(current) })
                }
            })
    }

    companion object {
        internal fun tileRequest(zoom: Int?, x: Int?, y: Int?): Request? {
            if (zoom == null || x == null || y == null || zoom !in 0..19) return null
            val limit = 1 shl zoom
            if (x !in 0 until limit || y !in 0 until limit) return null
            return Request.Builder()
                .url("https://tile.openstreetmap.org/$zoom/$x/$y.png")
                .header("User-Agent", "ConvoyMesh-Outdoor (+https://github.com/Arduino89/convoy-mesh)")
                .build()
        }
    }
}
