package lab.convoy.aware

import android.content.Context
import android.net.*
import android.os.*
import org.json.JSONObject
import java.net.URL
import java.time.Instant
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import javax.net.ssl.HttpsURLConnection

// One process owner. Private credential-encrypted storage, excluded from backup.
class Cloud private constructor(context: Context) {
    companion object {
        private var instance: Cloud? = null
        @Synchronized fun get(c: Context) = instance ?: Cloud(c.applicationContext).also { instance = it }
    }
    private val cm = context.getSystemService(ConnectivityManager::class.java)!!
    private val prefs = context.getSharedPreferences("aware2",0)
    private val db = context.openOrCreateDatabase("pending2",0,null)
    private val worker = Executors.newSingleThreadScheduledExecutor()
    private val delivery = Delivery(worker,prefs.getString("generation",null))
    private val generation get() = delivery.generation
    @Volatile private var active: HttpsURLConnection? = null
    private var seq = 0
    private var base: JSONObject? = null
    private var cost = 0L
    private var dropped = 0
    private var queued = 0
    private var next = 0L
    private var failures = 0
    init {
        db.execSQL("CREATE TABLE IF NOT EXISTS q(g TEXT, t INTEGER, body TEXT)")
        db.execSQL("DELETE FROM q WHERE g IS NOT ?",arrayOf(generation))
        worker.scheduleWithFixedDelay({ runCatching { flush() } },5,15,TimeUnit.SECONDS)
    }
    fun pending() = delivery.closing || db.rawQuery("SELECT 1 FROM q LIMIT 1",null).use { it.moveToFirst() }
    fun status() = "Coda EU: " + db.rawQuery("SELECT count(*) FROM q",null).use { it.moveToFirst();it.getInt(0) } +
        " · scaduti " + prefs.getInt("expired",0)
    fun revoke(done: (Boolean) -> Unit) {
        base = null
        val connection = active
        delivery.revoke({
            check(prefs.edit().remove("generation").commit())
            db.delete("q",null,null)
        }) { ok -> Handler(Looper.getMainLooper()).post { done(ok) } }
        if (connection != null) Thread { runCatching { connection.disconnect() } }.start()
    }
    fun start(key: String, role: Int, user: String?) {
        check(Source.token.isNotEmpty())
        val id = prefs.getString("device",null) ?: UUID.randomUUID().toString()
        val g = UUID.randomUUID().toString()
        check(prefs.edit().putString("device",id).putString("generation",g).commit())
        delivery.begin(g)
        base = JSONObject().put("distinct_id",id).put("session",pseudonym("aware2-$key"))
            .put("generation",g).put("role",role).put("nickname",user)
            .put("api",Build.VERSION.SDK_INT).put("model",Build.MODEL).put("source",Source.sha)
            .put("\$process_person_profile",false).put("\$geoip_disable",true)
        seq = 0
        cost = 0
        dropped = 0
        queued = 0
        event("start")
    }
    fun event(kind: String, fields: JSONObject.() -> Unit = {}) {
        val template = base ?: return
        val began = SystemClock.elapsedRealtimeNanos()
        if (++seq > 5000 && kind != "end") { dropped++; return }
        runCatching {
            val p = JSONObject(template.toString()).put("seq",seq).put("kind",kind)
                .put("mono_ms",began/1000000).apply(fields)
            if (kind=="end") p.put("enqueue_us",cost/1000).put("dropped",dropped).put("queued",queued)
            val now = System.currentTimeMillis()
            val body = JSONObject().put("event","aware_lab_v2").put("properties",p)
                .put("uuid",UUID.randomUUID().toString()).put("timestamp",Instant.ofEpochMilli(now).toString())
                .toString()
            require(body.length <= 4096)
            db.execSQL("INSERT INTO q VALUES(?,?,?)",arrayOf<Any?>(generation,now,body))
            queued++
        }.onFailure { dropped++ }
        cost += SystemClock.elapsedRealtimeNanos()-began
    }
    fun finish() { base = null }
    private fun valid(n: Network): Boolean {
        val c = cm.getNetworkCapabilities(n) ?: return false
        return readyInternet(n == cm.activeNetwork,c.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET),
            c.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED),c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI_AWARE))
    }
    private fun flush() {
        val g = generation ?: return
        val expired = db.delete("q","g=? AND t<?",arrayOf(g,(System.currentTimeMillis()-86400000).toString()))
        if (expired>0) prefs.edit().putInt("expired",prefs.getInt("expired",0)+expired).apply()
        if (SystemClock.elapsedRealtime()<next || Source.token.isEmpty()) return
        val network = cm.activeNetwork ?: return
        if (!valid(network)) return
        val batch = mutableListOf<String>()
        var last = 0L
        db.rawQuery("SELECT rowid,body FROM q WHERE g=? ORDER BY rowid LIMIT 100",arrayOf(g)).use {
            while (it.moveToNext()) { last=it.getLong(0); batch.add(it.getString(1)) }
        }
        if (batch.isEmpty()) return
        val conn = network.openConnection(URL("https://eu.i.posthog.com/batch/")) as HttpsURLConnection
        active = conn
        try {
            conn.instanceFollowRedirects = false
            conn.connectTimeout = 7000
            conn.readTimeout = 7000
            conn.requestMethod = "POST"
            conn.doOutput = true
            conn.setRequestProperty("Content-Type","application/json")
            val bytes = """{"api_key":"${Source.token}","batch":[${batch.joinToString(",")}]}""".toByteArray()
            conn.setFixedLengthStreamingMode(bytes.size)
            if (!canSend(g,generation,valid(network))) return
            conn.outputStream.use {
                delivery.write(g,{ valid(network) }) { it.write(bytes) }
            }
            check(conn.responseCode == 200)
            val ack = JSONObject(conn.inputStream.bufferedReader().use { it.readText() })
            check(accepted(ack.optString("status"),ack.opt("quota_limited")?.toString()))
            db.delete("q","g=? AND rowid<=?",arrayOf(g,last.toString()))
            failures = 0
        } catch (_: Exception) {
            if (generation != g) return
            failures = minOf(failures+1,7)
            next = SystemClock.elapsedRealtime() + retryDelay(failures)
        } finally { active = null; conn.disconnect() }
    }
}
