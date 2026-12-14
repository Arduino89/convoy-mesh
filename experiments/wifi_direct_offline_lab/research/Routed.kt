package com.example.convoy_mesh

import java.security.KeyPairGenerator
import java.security.spec.ECGenParameterSpec

// A synthetic line. Each neighbour has an authenticated P9 transport. A
// circuit is an ordered, loop-free slice of the line, provisioned in memory.
// No global trust key, new crypto, radio, database, or changes to the APK.
private class Line(val n: Int, val denied: Int = -1) {
    var now = 100000L
    var bytes = 0L
    val phones = List(n) {
        val pair = KeyPairGenerator.getInstance("EC").apply {
            initialize(ECGenParameterSpec("secp256r1"))
        }.generateKeyPair()
        SharedOutingReplica(SharedOutingAuthority.MemberKeys(pair.public, pair.private),
            false, object : SharedOutingStore {
                override fun commit(state: SharedOutingState?, points: List<SharedOutingPoint>, scope: String) {
                    check(points.isEmpty())
                }
            }, clock = SharedOutingClock({ now }, { now }))
    }
    private val sessions = mutableMapOf<Pair<Int, Int>, SharedOutingLink>()
    private var arrived: Pair<Int, ByteArray>? = null
    private var stopped = false
    private var detour = false
    private fun adjacent(a: Int, b: Int) =
        if (detour && (a == 2 || b == 2)) false
        else kotlin.math.abs(a-b) == 1 || detour && minOf(a,b) == 1 && maxOf(a,b) == 3

    // A pre-provisioned alternate physical edge is in range on the trail.
    // Tear down the old transcript before reopening the same endpoints.
    fun bypassMiddle() {
        check(n == 5)
        for ((key, session) in sessions.toMap()) {
            if (key.first == 2 || key.second == 2 || !adjacent(key.first,key.second)) {
                session.close()
                sessions.remove(key)
            }
        }
        detour = true
        open(1,3)
        open(0,4)
    }

    init {
        val root = phones.first()
        root.create(SharedOutingAuthority.relay)
        // Capture before admission: this must not cross a later floor.
        check(root.capture(1, now, 12, 34, 20))
        for (i in 1 until n) {
            val p = phones[i]
            val (offer, secret) = root.makeOffer(p.member.publicKey)
            p.join(root.scope!!, root.bundle(), root.member.publicKey, offer, secret,
                if (i == denied) 0 else SharedOutingAuthority.relay)
            secret.fill(0)
            root.merge(p.bundle())
        }
        // Fixture starts with the same signed roster and per-recipient floors.
        for (p in phones.drop(1)) {
            p.merge(root.bundle())
            root.merge(p.bundle())
        }
        phones.drop(1).forEach { it.merge(root.bundle()) }
    }

    fun link(a: Int, b: Int) = sessions.getValue(a to b)

    fun open(a: Int, b: Int) {
        check(!stopped && a < b)
        for ((i,j) in listOf(a to b, b to a)) {
            sessions.remove(i to j)?.close()
            sessions[i to j] = SharedOutingLink(phones[i], i < j, false, 0,
                phones[j].member.id, if (adjacent(a,b)) { id, data ->
                    check(arrived == null)
                    arrived = id to data
                } else null)
        }
        exchange(a, b, listOf(link(a,b).start()), listOf(link(b,a).start()))
        check(link(a,b).authenticated && link(b,a).authenticated)
    }

    fun transmit(a: Int, b: Int, frame: ByteArray): ByteArray {
        check(!stopped && a != b)
        if (adjacent(a,b)) {
            bytes += frame.size
            return frame
        }
        val step = if (a < b) 1 else -1
        val label = 1 + a*n + b // unique per direction within this fixture
        var node = a
        var payload = frame
        while (node != b) {
            val next = if (detour && node + step == 2) node + 2*step else node + step
            check(adjacent(node,next))
            for (p in listOf(phones[node], phones[next])) {
                check(p.isMember(phones[a].member.id) && p.isMember(phones[b].member.id))
            }
            val outer = link(node,next).wrap(label, payload)
            bytes += outer.size
            check(link(next,node).receive(outer).isEmpty())
            val result = checkNotNull(arrived)
            arrived = null
            check(result.first == label)
            payload = result.second
            node = next
        }
        return payload
    }

    fun exchange(a: Int, b: Int, left: List<ByteArray>, right: List<ByteArray> = emptyList()) {
        val pending = ArrayDeque<Pair<Int,ByteArray>>()
        left.forEach { pending.add(a to it) }
        right.forEach { pending.add(b to it) }
        var budget = 10000
        while (pending.isNotEmpty()) {
            check(--budget > 0)
            val (from, frame) = pending.removeFirst()
            val to = if (from == a) b else a
            val endpoint = link(to,from)
            endpoint.receive(transmit(from,to,frame)) {
                endpoint.liveSample(1, now, 12, 34, 20)
            }.forEach { pending.add(to to it) }
        }
    }

    fun stop() {
        stopped = true
        sessions.values.forEach { it.close() }
        sessions.clear()
    }
}

private fun checkGuards() {
    val r = Line(5, denied = 1)
    for (i in 0..3) r.open(i,i+1)
    r.open(0,4)
    check(r.phones[4].visible().none())
    r.now += 5000
    check(r.link(0,1).liveSample(1, 100000L, 12, 34, 20) == null)
    r.exchange(0,1,r.link(0,1).presence())
    check(r.link(0,1).direct() == null) // member without sharing consent
    val request = r.transmit(0,4,r.link(0,4).presence().single())
    val response = r.link(4,0).receive(request) { r.link(4,0).liveSample(1,r.now,12,34,20) }.single()
    r.now += 5001
    r.link(0,4).receive(r.transmit(4,0,response))
    check(r.link(0,4).direct() == null)
    r.exchange(0,4,r.link(0,4).presence())
    check(r.link(0,4).direct() != null)
    check(runCatching { r.link(0,4).receive(response) }.isFailure)
    r.bypassMiddle()
    check(runCatching { r.link(0,4).receive(response) }.isFailure)
    r.open(0,4)
    r.now += 5000
    r.exchange(0,4,r.link(0,4).presence())
    check(r.link(0,4).direct()?.point?.author == r.phones[4].member.id)
    check(r.phones[4].capture(1,r.now,123,456,20))
    r.exchange(4,0,r.link(4,0).pump())
    check(r.phones[0].visible(r.phones[4].member.id).single().id == 1)
    check(r.phones[3].visible().none()) // opaque carriage, no implicit archive
    // The delegate and last phone can still communicate without the creator.
    r.open(1,4)
    r.now += 5000
    r.exchange(1,4,r.link(1,4).presence())
    check(r.link(1,4).direct()?.point?.author == r.phones[4].member.id)
    val owner = r.phones[0]
    owner.revoke(owner.authority!!.membership(r.phones[4].member.id)!!.ticket)
    check(r.link(0,4).direct() == null && r.link(0,4).presence().isEmpty())
    r.phones[3].merge(owner.bundle())
    check(runCatching { r.transmit(4,1,response) }.isFailure)
    r.stop()
    check(runCatching { r.transmit(4,0,response) }.isFailure)
}

fun main() {
    checkGuards()
    println("guards OK")
    for (n in listOf(3,4,6,10,20)) {
        val r = Line(n)
        val start = System.nanoTime()
        for (distance in 1 until n) for (a in 0 until n-distance) r.open(a,a+distance)
        val setup = (System.nanoTime()-start)/1000000
        val setupBytes = r.bytes
        val times = mutableListOf<Long>()
        repeat(3) {
            r.now += 5000
            val t = System.nanoTime()
            for (a in 0 until n) for (b in a+1 until n) {
                r.exchange(a,b,r.link(a,b).presence(),r.link(b,a).presence())
                for ((i,j) in listOf(a to b,b to a)) {
                    val p = checkNotNull(r.link(i,j).direct()).point
                    check(p.timeMs == r.now && p.author == r.phones[j].member.id)
                }
            }
            times.add((System.nanoTime()-t)/1000000)
        }
        println("n=$n setupMs=$setup setupB=$setupBytes tickMs=$times meanTickB=${(r.bytes-setupBytes)/3}")
        r.stop()
    }
}
