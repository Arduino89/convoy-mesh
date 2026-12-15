package lab.convoy.aware

import java.security.MessageDigest
import java.util.UUID

enum class Outcome { STOP, BACKGROUND, FINISHED, ATTACH, PERMISSION, API, UNSUPPORTED, UNAVAILABLE, GPS_OFF }
enum class Phase { IDLE, DISCOVERY, CONFIG, MESSAGE, REQUEST, TIMEOUT, NDP, LOST, UDP }
fun pseudonym(value: String) = MessageDigest.getInstance("SHA-256")
    .digest(value.toByteArray()).take(16).joinToString("") { "%02x".format(it) }

class Report(key: String, val role: Int, val practical: Boolean, val build: String) {
    private val session = pseudonym("aware-v1-$key")
    private val tester = pseudonym("$session-$role")
    val id = UUID.randomUUID()
    var feature = false
    var available = false
    var resources = -1
    var ndpPeak = 0
    var rttSum = 0L
    var firstFix = -1L
    var direct = 0
    var expired = 0
    var drops = 0
    var batteryDelta = -101
    fun json(result: Outcome, phases: Array<Phase>, stats: EchoStats, duration: Long): String {
        require(build.matches(Regex("[0-9a-f]{40}")) && role in 0..2)
        val count = stats.ok.sum()
        return """{"profile":"aware_lab_v2","event_id":"$id","session":"$session","tester":"$tester","build":"$build","role":$role,"practice":$practical,"feature":$feature,"available":$available,"paths":$resources,"peak_ndp":$ndpPeak,"ab":"${phases[0]}","bc":"${phases[1]}","echo_ab":${stats.ok[0]},"echo_bc":${stats.ok[1]},"first_ab_ms":${stats.first[0]},"first_bc_ms":${stats.first[1]},"double_ticks":${stats.overlap},"mean_rtt_ms":${if(count==0) -1 else rttSum/count},"fix_ms":$firstFix,"direct":$direct,"forwarded":0,"expired":$expired,"drops":$drops,"lost":${stats.lost},"echo_resumed":${stats.recovered},"battery_delta_pp":$batteryDelta,"duration_ms":$duration,"end":"$result"}"""
    }
}

fun accepted(status: String, quota: String?) =
    status in setOf("Ok","1") && quota in setOf(null,"[]","false")

fun canSend(batch: String, current: String?, validated: Boolean) =
    validated && batch.isNotEmpty() && batch == current
