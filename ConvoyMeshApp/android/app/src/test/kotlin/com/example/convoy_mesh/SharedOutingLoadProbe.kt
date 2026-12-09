package com.example.convoy_mesh

import java.lang.management.ManagementFactory
import java.security.KeyPairGenerator
import java.security.spec.ECGenParameterSpec

private val volatileStore = object : SharedOutingStore {
    override fun commit(state: SharedOutingState?, points: List<SharedOutingPoint>, scope: String) {
        check(points.isEmpty())
    }
}

private fun replica(): SharedOutingReplica {
    val generator = KeyPairGenerator.getInstance("EC")
    generator.initialize(ECGenParameterSpec("secp256r1"))
    val key = generator.generateKeyPair()
    return SharedOutingReplica(SharedOutingAuthority.MemberKeys(key.public, key.private), false, volatileStore)
}

/** Opt-in JVM load fixture. It never opens a socket or a database. */
object SharedOutingLoadProbe {
    @JvmStatic
    fun main(args: Array<String>) {
        val flags = SharedOutingAuthority.relay or SharedOutingAuthority.history
        val phones = List(20) { replica() }
        val collector = phones.first()
        collector.create(flags)
        for (peer in phones.drop(1)) {
            val (offer, secret) = collector.makeOffer(peer.member.publicKey)
            peer.join(collector.scope!!, collector.bundle(), collector.member.publicKey, offer, secret, flags)
            secret.fill(0)
            collector.merge(peer.bundle())
        }
        val cpu = ManagementFactory.getOperatingSystemMXBean() as com.sun.management.OperatingSystemMXBean
        val cpuStart = cpu.processCpuTime
        val started = System.nanoTime()
        var bytes = 0L
        var batches = 0
        for ((i, author) in phones.withIndex()) {
            repeat(5760) { sample ->
                check(author.capture(1, 100000L + sample * 5000L, sample + i, -sample, 40))
            }
            if (author !== collector) {
                author.visible().chunked(SharedOutingReplica.batchSize).forEach { batch ->
                    val (ram, disk) = collector.receive(author.member.id, batch, author.member.id)
                    check(ram == batch.size && disk == 0)
                    bytes += SharedOutingWire.pack { batch.forEach { it.writeTo(this) } }.size
                    batches++
                }
            }
            if (i + 1 in listOf(3, 15, 20)) {
                val rows = collector.visible().groupingBy { it.author }.eachCount()
                check(rows.size == i + 1 && rows.values.all { it == 5760 })
                println("author_count=${rows.size} eight_hour_points=${rows.values.sum()} first_four_hour_points=${collector.visible().count { it.id <= 2880 }}")
            }
        }
        check(collector.verified == 19 * 5760)
        println("point_payload_bytes=$bytes received_batches=$batches verified=${collector.verified} elapsed_ms=${(System.nanoTime() - started)/1000000} process_cpu_ms=${(cpu.processCpuTime-cpuStart)/1000000}")
    }
}
