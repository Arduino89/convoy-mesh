package lab.convoy.aware

import java.net.DatagramSocket
import java.net.DatagramPacket
import java.net.SocketTimeoutException
import java.security.SecureRandom
import java.nio.ByteBuffer
import kotlin.math.*

const val FRESH = 5000L
val nickname = Regex("[\\p{L}0-9_-]{1,16}")

data class Fix(val lat: Double, val lon: Double, val accuracy: Float, val time: Long, val sampleId: Long = time) {
    fun valid() = lat in -90.0..90.0 && lon in -180.0..180.0 && accuracy > 0 && accuracy <= 120
    fun fresh(now: Long) = now - time in 0..FRESH
    fun meters(p: Fix): Double {
        val a = sin(Math.toRadians(lat-p.lat)/2).pow(2) +
            cos(Math.toRadians(lat))*cos(Math.toRadians(p.lat))*sin(Math.toRadians(lon-p.lon)/2).pow(2)
        return 12742000 * asin(sqrt(a.coerceIn(0.0,1.0)))
    }
    // GPS-only branch of PedestrianGpsFilter, monotonic clock.
    fun plausible(previous: Fix?): Boolean {
        if (!valid()) return false
        if (previous == null) return true
        if (time <= previous.time) return false
        val dt = max(1L,(time-previous.time)/1000)
        val d = meters(previous)
        val walk = 12.0/3.6 * dt
        val buffer = max(accuracy,previous.accuracy)*1.2
        return d/dt*3.6 <= 35 && d <= max(60.0,walk*3+buffer) &&
            (accuracy <= 25 || d <= max(25.0,walk+buffer))
    }
}

class Track {
    var live: Fix? = null
        private set
    val history = ArrayDeque<Fix>()
    fun accept(p: Fix) {
        live = p
        val last = history.lastOrNull()
        if (p.accuracy <= 50 && (last == null || p.meters(last) >= max(4.0,p.accuracy*0.4))) {
            if (history.size >= 120) history.removeFirst()
            history.addLast(p)
        }
    }
}

// Only replies to a current challenge carry a sample. Age is an upper
// bound (sender measurement age plus full RTT), never a wall-clock delta.
data class Sample(val name: String, val fix: Fix, val original: Long = fix.time) {
    fun encode(now: Long): ByteArray {
        require(nickname.matches(name) && fix.valid() && fix.fresh(now))
        val bytes = name.toByteArray()
        return ByteBuffer.allocate(32+bytes.size).putLong(fix.time).putInt((now-fix.time).toInt())
            .putDouble(fix.lat).putDouble(fix.lon).putFloat(fix.accuracy).put(bytes).array()
    }
}

class Receiver {
    private var sequence = -1L
    var reference: Long? = null
        private set
    var decision = "invalid"
        private set
    fun decode(bytes: ByteArray, sent: Long, now: Long): Sample? {
        reference = null
        decision = "invalid"
        if (bytes.size !in 33..96) return null
        val b = ByteBuffer.wrap(bytes)
        val seq = b.long
        val age = b.int
        val fix = Fix(b.double,b.double,b.float,sent-age,seq)
        val name = String(bytes,32,bytes.size-32,Charsets.UTF_8)
        if (age < 0 || seq < 0 || !fix.valid() || !nickname.matches(name)) return null
        reference = seq
        decision = when {
            seq <= sequence -> "duplicate_or_old"
            now-sent !in 0..FRESH || !fix.fresh(now) -> "expired"
            else -> "accepted"
        }
        if (decision != "accepted") return null
        sequence = seq
        return Sample(name,fix,seq)
    }
}

class EchoStats {
    val last = LongArray(2) { -10000 }
    val ok = IntArray(2)
    val first = LongArray(2) { -1 }
    var overlap = 0
    var lost = 0
    var recovered = 0
    private val up = BooleanArray(2)
    fun echo(edge: Int, elapsed: Long) {
        if (last[edge] >= 0 && elapsed-last[edge] >= 2000) { if (up[edge]) lost++; recovered++ }
        last[edge] = elapsed
        if (first[edge] < 0) first[edge] = elapsed
        ok[edge]++
        up[edge] = true
    }
    fun disconnect(edge: Int) {
        if (up[edge]) lost++
        up[edge] = false
        last[edge] = -10000
    }
    fun tick(elapsed: Long) {
        for (i in 0..1) if (up[i] && elapsed-last[i] >= 2000) {
            lost++
            up[i] = false
        }
        if (up.all { it }) overlap++
    }
}

class Lifetime {
    @Volatile var active = true
        private set
    @Synchronized fun ifActive(action: () -> Unit) { if (active) action() }
    @Synchronized fun stop(clean: () -> Unit) {
        if (!active) return
        active = false
        clean()
    }
}

// Connected UDP sockets on the requested Network only. A 128-bit
// ephemeral challenge, radio-only replies contain no payload.
fun echo(sock: DatagramSocket, life: Lifetime, practice: Boolean, now: () -> Long,
         sample: () -> Sample?, error: () -> Unit, sentSample: (Long) -> Unit = {}, received: (Long,Long,ByteArray) -> Unit) {
    val rng = SecureRandom()
    var next = 0L
    val nonce = ByteArray(17)
    var pending = false
    try {
        sock.soTimeout = 200
        while (!sock.isClosed) {
            val time = now()
            if (time >= next) {
                rng.nextBytes(nonce)
                nonce[0] = 1
                sock.send(DatagramPacket(nonce, nonce.size))
                next = time + 1000
                pending = true
            }
            val buf = ByteArray(128)
            val packet = DatagramPacket(buf, buf.size)
            try { sock.receive(packet) } catch (_: SocketTimeoutException) { continue }
            catch (_: java.net.PortUnreachableException) { continue }
            val n = packet.length
            if (n == 17 && buf[0].toInt() == 1) {
                life.ifActive {
                    buf[0] = 2
                    val at = now()
                    val own = if (!practice) null else sample()?.takeIf { it.fix.fresh(at) }
                    val extra = own?.encode(at)
                    extra?.copyInto(buf,17)
                    sock.send(DatagramPacket(buf,17+(extra?.size ?: 0)))
                    if (own != null) sentSample(own.fix.time)
                }
            } else if (pending && n in 17..113 && (practice || n == 17) &&
                buf[0].toInt() == 2 && buf.copyOfRange(1,17).contentEquals(nonce.copyOfRange(1,17))) {
                pending = false
                val at = now()
                val sent = next-1000
                received(at,sent,buf.copyOfRange(17,n))
            }
        }
    } catch (_: Exception) {
        if (!sock.isClosed) error()
    } finally { sock.close() }
}
