package com.example.convoy_mesh

/** One radio generation. Two accepted sockets at most. Each pair, including
 * the two clients, runs its own transcript, policy, pulse and inventory.
 * The temporary owner only switches opaque inner frames between verified links.
 * All operations run on the bridge's serial queue. */
internal class SharedOutingRoom(
    private val replica: SharedOutingReplica,
    private val host: Boolean,
    private val flags: Int,
) {
    private val sockets = linkedMapOf<Int, SharedOutingLink>()
    private var inner: SharedOutingLink? = null
    private var innerRx = 0L
    private var outerRx = 0L
    private var awaitingDrop = false
    private var epoch = 0
    private var paired = false
    private var inbound: Pair<Int, ByteArray>? = null
    // A one-byte local control cannot be a P9 frame. Reserve a separate
    // tunnel tag so older peers ignore it, even while a relay is closing.
    // The request conveys no approval, secret, name or right to join.
    private companion object {
        const val inviteTag = Int.MAX_VALUE
        const val request = -1
        const val closed = -2
    }
    private var inviteSignal: String? = null
    private var requester: SharedOutingLink? = null
    fun takeInviteSignal() = inviteSignal.also { inviteSignal = null }

    fun inviteControl(code: String?): List<Write> {
        val target = if (host) requester else sockets[0]
        val slot = sockets.entries.singleOrNull { it.value === target } ?: return emptyList()
        if (!slot.value.authenticated || !replica.isMember()) return emptyList()
        val signal = when {
            !host && replica.mayInvite() && inner == null -> request
            !host -> return emptyList()
            code == null -> { requester = null; closed }
            code.matches(Regex("[0-9]{2}")) -> code.toInt()
            else -> return emptyList()
        }
        return listOf(Write(slot.key, slot.value.wrap(inviteTag, byteArrayOf(signal.toByte()))))
    }

    private fun receiveInvite(link: SharedOutingLink, signal: Int) {
        val peer = link.connectedPeer ?: return
        if (host) {
            if (signal == request && sockets.size == 1 && replica.mayInvite() &&
                replica.authority?.membership(peer)?.sponsor == true) {
                requester = link
                inviteSignal = "request"
            }
        } else if (signal == closed) {
            inviteSignal = "closed"
        } else if (signal in 0..99 && inner == null) {
            inviteSignal = signal.toString().padStart(2, '0')
        }
    }
    val links get() = sockets.values.toList() + listOfNotNull(inner)
    val connected get() = links.filter { it.authenticated }
    val verifiedSlots get() = sockets.filterValues { it.authenticated }.keys.toList()
    private val verifying get() = sockets.entries.singleOrNull { it.value.sas != null }
    val sas get() = verifying?.value?.sas
    // Reuse the inner link's complementary roles for a direct rendezvous
    // if the relay disappears. A routing offer alone proves nothing.
    val relayOwnerNext: Boolean? get() = inner?.connectedPeer
        ?.takeIf { replica.isMember() && replica.isMember(it) }
        ?.let { replica.member.id < it }

    // Local scheduling hint only. innerRx advances on an authenticated
    // inner receive, even without GPS. Outer traffic cannot renew it.
    fun innerAgeMs(now: Long): Long? =
        if (relayOwnerNext == false) (now - innerRx).coerceAtLeast(0) else null

    data class Write(val slot: Int, val frame: ByteArray, val receipt: Boolean = false)
    private fun send(slot: Int, frames: List<ByteArray>) = frames.map { Write(slot, it) }
    private fun toInner(frames: List<ByteArray>): List<Write> {
        val outer = sockets.values.single()
        return if (!outer.authenticated) emptyList() else frames.map { Write(0, outer.wrap(epoch, it)) }
    }

    fun open(slot: Int, admission: Boolean): List<Write> {
        require(slot in 0..(if (host) 1 else 0) && slot !in sockets)
        if (sockets.isNotEmpty()) {
            require(host && sockets.values.single().authenticated)
            // Stop does not revoke a ticket. Capacity here is a free socket,
            // while the authority still enforces the distinct roster limit.
            if (admission) require(replica.mayInvite())
        }
        val session = SharedOutingLink(replica, host, admission, flags, route = { id, data ->
            inbound = id to data
        })
        sockets[slot] = session
        return listOf(Write(slot, session.start()))
    }

    fun approve(): List<Write> {
        val target = checkNotNull(verifying)
        return send(target.key, target.value.approve())
    }

    fun receive(slot: Int, frame: ByteArray, sample: (SharedOutingLink) -> SharedOutingFix?): List<Write> {
        val link = sockets.getValue(slot)
        val revision = replica.authorityRevision
        inbound = null
        val reply = link.receive(frame) { sample(link) }
        if (!host && link.authenticated) outerRx = replica.clock.elapsedMillis()
        val out = reply.mapTo(mutableListOf()) { Write(slot, it, link.acknowledgingWithdrawal) }
        val message = inbound
        inbound = null
        var source = link
        if (message != null) {
            val (id, payload) = message
            if (id == inviteTag && payload.size == 1) {
                receiveInvite(link, payload.single().toInt())
            } else if (host) {
                if (paired && id == epoch && payload.size >= 2 && payload[0].toInt() in 1..3) {
                    val other = sockets.getValue(1 - slot)
                    if (other.authenticated) out.add(Write(1 - slot, other.wrap(epoch, payload)))
                }
            } else if (payload.size == 1) {
                // One-byte control is impossible for a regular link frame.
                if (id == epoch && payload[0].toInt() == 0) closeInner()
            } else if (payload.size == 33 && payload[0].toInt() == 0) {
                require(id > epoch && inner == null && !awaitingDrop)
                epoch = id
                val peer = SharedOutingWire.hex(payload.copyOfRange(1, 33))
                require(peer != link.connectedPeer && replica.isMember(peer))
                val child = SharedOutingLink(replica, replica.member.id < peer, false, flags, peer)
                inner = child
                innerRx = replica.clock.elapsedMillis()
                out += toInner(listOf(child.start()))
            } else if (id == epoch && inner != null) {
                source = checkNotNull(inner)
                out += toInner(source.receive(payload) { sample(source) })
                if (source.authenticated) innerRx = replica.clock.elapsedMillis()
            }
        }
        if (revision != replica.authorityRevision) out += changed(source)
        if (host && !paired && sockets.size == 2 && sockets.values.all { it.authenticated }) {
            val a = checkNotNull(sockets.getValue(0).connectedPeer)
            val b = checkNotNull(sockets.getValue(1).connectedPeer)
            require(a != b)
            paired = true
            epoch++
            for ((target, session) in sockets) {
                val peer = if (target == 0) b else a
                out.add(Write(target, session.wrap(epoch, byteArrayOf(0) + SharedOutingWire.bytes(peer, 32))))
            }
        }
        return out
    }

    private fun all(make: (SharedOutingLink) -> List<ByteArray>) = buildList {
        for ((slot, session) in sockets) addAll(send(slot, make(session)))
        inner?.let { addAll(toInner(make(it))) }
    }

    fun pulse(): List<Write> {
        // A responsive owner does not prove that the other client is alive.
        // The owner checks its own slots on a different heartbeat. If it
        // has not confirmed the loss by our next pulse, recover normally.
        check(!awaitingDrop)
        inner?.let {
            val now = replica.clock.elapsedMillis()
            val timeout = if (it.authenticated) 30000 else 12000
            if (now - innerRx >= timeout) {
                // Expire the silent route immediately. Only an independently
                // live outer session in a verified trio may survive it.
                check(it.authenticated && relayOwnerNext != null &&
                    replica.authority?.memberIds()?.size == 3 &&
                    sockets[0]?.authenticated == true && outerRx - innerRx >= 5000 &&
                    now - outerRx in 0L until 30000L)
                closeInner()
                awaitingDrop = true
            }
        }
        return all { it.presence() }
    }
    fun capture(policyChanged: Boolean) = all {
        (if (policyChanged) it.authorityChanged() else emptyList()) + it.pump()
    }
    fun changed(except: SharedOutingLink? = null): List<Write> {
        val output = all { if (it === except) emptyList() else it.authorityChanged() }
        if (sockets.values.any { !it.authenticated }) closeInner()
        return output
    }

    private fun closeInner() {
        awaitingDrop = false
        inner?.close()
        inner = null
    }

    fun drop(slot: Int): List<Write> {
        if (sockets[slot] === requester) requester = null
        sockets.remove(slot)?.close()
        closeInner()
        if (!paired) return emptyList()
        paired = false
        return sockets.filterValues { it.authenticated }.map { (target, session) ->
            Write(target, session.wrap(epoch, byteArrayOf(0)))
        }
    }

    fun close() {
        closeInner()
        sockets.values.forEach { it.close() }
        sockets.clear()
        paired = false
    }
}
