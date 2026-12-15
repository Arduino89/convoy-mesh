package lab.convoy.aware

import org.junit.Test
import org.junit.Assert.*
import java.net.*
import java.util.concurrent.*
import kotlin.concurrent.thread

class LabTest {
    private val point = Fix(45.0,9.0,6f,1000)
    private val sample = Sample("Tester",point)
    private val report = Report("secret",1,true,"a".repeat(40))
    private fun offer(gate: UploadGate,id: Long) =
        gate.offer(id,report,Outcome.STOP,Array(2){ Phase.IDLE },EchoStats(),120000)

    @Test fun ageAndReplay() {
        val rx = Receiver()
        val bytes = sample.encode(3000)
        assertNull(rx.decode(bytes,100,3101))
        assertEquals(-1900L,rx.decode(bytes,100,3100)!!.fix.time)
        assertNull(rx.decode(bytes,3200,3300))
        assertNull(rx.decode(bytes.take(28).toByteArray(),0,1))
        assertFalse(nickname.matches("x\ny"))
    }

    @Test fun filterAndHistory() {
        assertFalse(point.copy(lat=Double.NaN).valid())
        assertFalse(point.copy(accuracy=121f).valid())
        assertFalse(point.copy(lon=10.0,time=2000).plausible(point))
        assertTrue(point.copy(time=2000).plausible(point))
        val t = Track()
        t.accept(point)
        t.accept(point.copy(time=2000))
        assertEquals(1,t.history.size)
        assertFalse(t.live!!.fresh(7001))
    }

    @Test fun doubleTicks() {
        val s = EchoStats()
        repeat(120) {
            val t = it*1000L
            s.echo(0,t)
            if (it in 10..98) s.echo(1,t)
            s.tick(t)
        }
        assertEquals(90,s.overlap)
        assertEquals(120,s.ok[0])
        assertEquals(1,s.lost)
        s.echo(1,120000)
        assertEquals(1,s.recovered)
    }

    @Test fun denyAndRevoke() {
        var calls = 0
        for (gate in listOf(UploadGate(),UploadGate(true))) {
            for (local in listOf(true,false)) for (cloud in listOf(true,false)) {
                val id = gate.reset(local,cloud)
                offer(gate,id)
                gate.sync(0,false) { calls++; true }
                gate.reset(false,false)
                offer(gate,id)
                gate.sync(1,true) { calls++; true }
            }
        }
        for ((local,cloud) in listOf(false to true,true to false,false to false)) {
            val approved = UploadGate(true)
            offer(approved,approved.reset(local,cloud))
            approved.sync(0,true) { calls++; true }
        }
        val locked = UploadGate()
        offer(locked,locked.reset(true,true))
        locked.sync(0,true) { calls++; true }
        assertEquals(0,calls)
    }

    @Test fun syntheticRetry() {
        val gate = UploadGate(true)
        val bodies = mutableListOf<String>()
        val token = gate.reset(true,true)
        repeat(6) {
            offer(gate,token)
            gate.sync(it*20000L,true) { body -> bodies.add(body); false }
        }
        assertEquals(3,bodies.size)
        assertEquals(1,bodies.distinct().size)
        assertTrue(bodies.first().contains("aware_lab_v1"))
        for (field in listOf("Tester","secret","45.0","latitude","wifi_direct_p9"))
            assertFalse(bodies.first().contains(field))
    }

    @Test fun twoDuplexLinksAndStop() {
        val life = Lifetime()
        val seen = ConcurrentHashMap.newKeySet<Int>()
        val ready = CountDownLatch(4)
        val sockets = List(4) { DatagramSocket(0,InetAddress.getLoopbackAddress()) }
        val failures = ConcurrentLinkedQueue<Int>()
        sockets.forEachIndexed { i,s -> s.connect(sockets[i xor 1].localSocketAddress) }
        val workers = sockets.mapIndexed { i,s ->
            thread {
                echo(s,life,i>=2,{ 1200L },{ sample },{ failures.add(i) }) { _,_,body ->
                    if (if (i>=2) Receiver().decode(body,1200,1200)==sample else body.isEmpty())
                        if (seen.add(i)) ready.countDown()
                }
            }
        }
        try { assertTrue(ready.await(5,TimeUnit.SECONDS)) }
        finally { life.stop { sockets.forEach { it.close() } } }
        workers.forEach { it.join(1500); assertFalse(it.isAlive) }
        assertTrue(failures.isEmpty())
        life.ifActive { fail() }
        life.stop { fail() }
    }
}
