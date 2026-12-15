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

    @Test fun revokedOrOffline() {
        assertFalse(canSend("a",null,true))
        assertFalse(canSend("a","b",true))
        assertFalse(canSend("a","a",false))
        assertTrue(canSend("a","a",true))
    }
    @Test fun ndpLossIsNotEchoRecovery() {
        val stats = EchoStats()
        stats.echo(0,100)
        stats.disconnect(0)
        stats.tick(3100)
        stats.echo(0,3200)
        assertEquals(1,stats.lost)
        assertEquals(0,stats.recovered)
    }
    @Test fun strictAck() {
        assertTrue(accepted("1","[]"))
        assertFalse(accepted("Ok","[1]"))
        assertFalse(accepted("200",null))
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
    @Test fun revokeDuringTransport() {
        val serial = Executors.newSingleThreadExecutor()
        val entered = CountDownLatch(1)
        val release = CountDownLatch(1)
        val confirmed = CountDownLatch(1)
        val delivery = Delivery(serial,"old")
        val log = mutableListOf<String>()
        try {
            val writer = serial.submit {
                delivery.write("old",{ true }) {
                    entered.countDown()
                    check(release.await(5,TimeUnit.SECONDS))
                    log.add("ambiguous")
                }
            }
            assertTrue(entered.await(5,TimeUnit.SECONDS))
            delivery.revoke({ log.add("purge") }) { if (it) confirmed.countDown() }
            assertEquals(1L,confirmed.count)
            release.countDown()
            writer.get()
            assertTrue(confirmed.await(5,TimeUnit.SECONDS))
            assertEquals(listOf("ambiguous","purge"),log)
            delivery.begin("new")
            assertThrows(IllegalStateException::class.java) {
                delivery.write("old",{true}) { fail() }
            }
            delivery.write("new",{true}) { log.add("new") }
            assertEquals("new",log.last())
        } finally { release.countDown(); serial.shutdownNow() }
    }

    @Test fun unavailableStorageAndNetwork() {
        val d = Delivery(Executor { it.run() },"test")
        var confirmed = true
        d.revoke({ error("disk") }) { confirmed = it }
        assertFalse(confirmed)
        assertNull(d.generation)
        assertFalse(readyInternet(true,true,true,true))
        assertFalse(readyInternet(true,true,false,false))
        assertFalse(readyInternet(false,true,true,false))
        assertTrue(readyInternet(true,true,true,false))
        assertEquals(30000L,retryDelay(1))
        assertEquals(retryDelay(7),retryDelay(9))
    }

    @Test fun projectionReferences() {
        val rx = Receiver()
        val bytes = sample.encode(1100)
        val t = Track()
        t.accept(rx.decode(bytes,2000,2100)!!.fix)
        assertEquals(point.time,t.history.last().sampleId)
        assertNull(rx.decode(bytes,2200,2300))
        assertEquals(point.time,rx.reference)
        assertEquals("duplicate_or_old",rx.decision)
        assertNull(rx.decode(ByteArray(1),2200,2300))
        assertNull(rx.reference)
    }
}
