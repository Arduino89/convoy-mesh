package com.example.convoy_mesh

import org.junit.Assert.*
import org.junit.Test
import java.security.KeyPairGenerator
import java.security.spec.ECGenParameterSpec
import java.util.ArrayDeque

class SharedOutingIntegrationTest {
    @Test fun threeIndependentLinksDuringBacklogAndAfterOwnerLoss() = triangle(false)
    @Test fun outerFramesCannotRefreshASilentInnerPeerWithoutGps() = triangle(false, route = Route.AGE)
    @Test fun expiredInnerDoesNotTakeDownFreshRelay() = triangle(false, route = Route.DROP)
    @Test fun anUnconfirmedRouteClosureDoesNotWaitForever() = triangle(false, route = Route.NO_DROP)
    @Test fun simultaneousSilenceDoesNotRetainTheOwner() = triangle(false, route = Route.BOTH)
    @Test fun previouslyUnknownPeersLearnOneAnotherAndEnforceRevocation() = triangle(true)

    @Test fun thirdMemberNeedsBothApprovalsWhilePairStaysAuthenticated() = triangle(true, true)

    // Characterize current authority before deciding how to change the protocol.
    @Test fun forwardingTheCodeDoesNotDelegateSasToTheRequester() =
        triangle(true, thirdAdmission = true, viaClient = true)

    @Test fun pendingInnerDeadlineDoesNotMeanTheOuterMemberWasRevoked() =
        triangle(true, thirdAdmission = true, pendingInner = true)

    @Test fun namesRequireMutualAdmissionAndNeverEnterHistory() {
        val a = Phone(0).apply { replica.create(flags); replica.displayName = "  Lù 🥾  " }
        val b = Phone(0).apply { replica.displayName = "Ari" }
        val before = Contact(a, b, true)
        before.begin()
        before.queue(before.b, before.a.approve()); before.drive()
        assertTrue(a.replica.participantNames.isEmpty() && b.replica.participantNames.isEmpty())
        before.queue(before.a, before.b.approve()); before.drive()
        assertEquals(mapOf(b.key.id to "Ari"), a.replica.participantNames)
        assertEquals(mapOf(a.key.id to "Lù 🥾"), b.replica.participantNames)
        assertNull(before.a.direct())
        assertTrue(a.journal.disk.isEmpty() && b.journal.disk.isEmpty())
        before.close()
        assertEquals("Ari", a.replica.participantNames[b.key.id])
        b.reboot()
        assertTrue(b.replica.participantNames.isEmpty())
        assertNull(b.replica.displayName)
        b.reconnect(a).close()
        assertTrue(a.replica.participantNames.isEmpty())
        assertEquals("Lù 🥾", b.replica.participantNames[a.key.id])
        b.replica.displayName = "Cielo"
        a.reconnect(b).close()
        assertEquals("Cielo", a.replica.participantNames[b.key.id])
        b.replica.withdraw()
        assertNull(b.replica.displayName)
        assertTrue(b.replica.participantNames.isEmpty())
        a.replica.finish()
        assertTrue(a.replica.participantNames.isEmpty())
        assertNull(a.replica.displayName)
    }

    @Test fun malformedNamesAreAnonymousAndCannotOverrideAnotherMember() {
        val a = Phone().apply { replica.create(flags) }
        val b = Phone()
        val outsider = Phone()
        a.invite(b).close()
        val value = "🥾".repeat(10)
        a.replica.displayName = value
        assertEquals(value, a.replica.displayName)
        val good = value.toByteArray()
        assertEquals(40, good.size)
        for (invalid in listOf("", "            ", "0123456789Z", "a\nb", "a\u202eb", "b\u2066c", "a\u0085b")) {
            a.replica.displayName = invalid
            assertNull(a.replica.displayName)
            a.replica.receivedName(b.key.id, good)
            assertEquals(value, a.replica.participantNames[b.key.id])
            a.replica.receivedName(b.key.id, invalid.toByteArray())
            assertTrue(a.replica.participantNames.isEmpty())
        }
        a.replica.receivedName(b.key.id, byteArrayOf(0xc3.toByte(), 0x28))
        assertTrue(a.replica.participantNames.isEmpty())
        for (other in listOf(outsider, a)) {
            assertThrows(IllegalArgumentException::class.java) { a.replica.receivedName(other.key.id, good) }
        }
    }

    @Test fun onlyTwoActiveMembersCanPlanComplementaryResume() {
        val a = Phone().apply { replica.create(flags) }
        val b = Phone()
        assertNull(a.replica.pairOwner())
        assertNull(b.replica.pairOwner())
        a.invite(b).close()
        a.reboot(); b.reboot()
        assertEquals(a.key.id < b.key.id, a.replica.pairOwner())
        assertEquals(b.key.id < a.key.id, b.replica.pairOwner())
        a.invite(Phone()).close()
        assertNull(a.replica.pairOwner())
        b.replica.withdraw()
        assertNull(b.replica.pairOwner())
    }

    private enum class Route { AGE, DROP, NO_DROP, BOTH }

    private fun triangle(
        history: Boolean, thirdAdmission: Boolean = false,
        pendingInner: Boolean = false, route: Route? = null, viaClient: Boolean = false,
    ) {
        val rights = if (history) SharedOutingAuthority.allRights else SharedOutingAuthority.relay
        val a = Phone(rights).apply { replica.create(flags) }
        val b = Phone(rights)
        val c = Phone(rights)
        a.invite(b).close()
        if (!thirdAdmission) a.invite(c).close() // B has not yet learned C.
        if (!history) {
            a.reconnect(b).close()
            b.reconnect(c).close() // All consent floors precede the first vertex.
        }
        val phones = listOf(a, b, c)
        val labels = listOf("Riva 1", "Colle", "Lù 🥾")
        phones.forEachIndexed { i, phone -> phone.replica.displayName = labels[i] }
        fun checkNames() {
            val allNames = phones.mapIndexed { i, phone -> phone.key.id to labels[i] }.toMap()
            phones.forEach { phone -> assertEquals(allNames - phone.key.id, phone.replica.participantNames) }
        }
        phones.filter { it !== c || !thirdAdmission }.forEach { phone -> repeat(96) { phone.point(it) } }
        val rooms = phones.map { SharedOutingRoom(it.replica, it === a, it.flags) }
        val traffic = ArrayDeque<Pair<Int, SharedOutingRoom.Write>>()
        fun enqueue(from: Int, frames: List<SharedOutingRoom.Write>) {
            frames.forEach { traffic.add(from to it) }
        }
        var frames = 0
        var gps = true
        fun step() {
            check(++frames < 5000)
            val (from, write) = traffic.removeFirst()
            val to = if (from == 0) write.slot + 1 else 0
            val phone = phones[to]
            enqueue(to, rooms[to].receive(if (to == 0) from - 1 else 0, write.frame) {
                if (gps) it.liveSample(1, phone.wall, 123, 456, 30) else null
            })
        }
        fun drain() { while (traffic.isNotEmpty()) step() }
        fun tick() {
            phones.forEach { it.wall += 5000; it.elapsed += 5000 }
            rooms.forEachIndexed { index, room -> enqueue(index, room.pulse()) }
        }
        fun open(i: Int, admission: Boolean = false) {
            enqueue(0, rooms[0].open(i - 1, admission))
            enqueue(i, rooms[i].open(0, admission))
        }
        open(1)
        while (rooms[0].connected.isEmpty()) step()
        if (thirdAdmission) {
            drain()
            val first = rooms[0].connected.single()
            if (viaClient) {
                enqueue(1, rooms[1].inviteControl(null)); drain()
                assertEquals("request", rooms[0].takeInviteSignal())
                enqueue(0, rooms[0].inviteControl("42")); drain()
                assertEquals("42", rooms[1].takeInviteSignal())
            }
            open(2, true); drain()
            assertNotNull(rooms[0].sas)
            assertEquals(rooms[0].sas, rooms[2].sas)
            assertNull(rooms[1].sas)
            if (viaClient) {
                assertThrows(IllegalStateException::class.java) { rooms[1].approve() }
            }
            enqueue(0, rooms[0].approve()); drain()
            tick(); drain()
            assertSame(first, rooms[0].connected.single())
            assertNotNull(first.direct())
            assertTrue(rooms[2].connected.isEmpty())
            assertFalse(a.replica.isMember(c.key.id))
            assertTrue(c.replica.participantNames.isEmpty())
            assertFalse(a.replica.participantNames.containsKey(c.key.id))
            enqueue(2, rooms[2].approve())
            if (pendingInner) {
                // Pause after the route offer, before the inner handshake.
                // The bridge and C are already mutually authenticated.
                val client = rooms[2]
                while (client.links.size < 2) step()
                val outer = client.connected.single()
                assertEquals(a.key.id, outer.connectedPeer)
                c.elapsed += 11999
                assertTrue(client.pulse().isNotEmpty())
                c.elapsed++
                assertThrows(IllegalStateException::class.java) { client.pulse() }
                assertTrue(c.replica.isMember() && c.replica.isMember(a.key.id))
                assertSame(outer, client.connected.single())
                rooms.forEach { it.close() }
                return
            }
            drain()
            checkNames()
            assertTrue(rooms.all { it.connected.size == 2 && it.sas == null })
            assertSame(first, rooms[0].connected.first())
            assertTrue(runCatching { rooms[0].approve() }.isFailure)
            rooms.forEach { it.close() }
            return
        }
        open(2)
        assertTrue(rooms.all { it.relayOwnerNext == null && it.innerAgeMs(a.elapsed) == null })
        while (rooms.any { it.connected.size < 2 }) step()
        assertNull(rooms[0].relayOwnerNext)
        assertEquals(b.key.id < c.key.id, rooms[1].relayOwnerNext)
        assertEquals(c.key.id < b.key.id, rooms[2].relayOwnerNext)
        assertTrue(rooms.any { it.links.any { link -> !link.idle } })
        tick()
        while (rooms.any { it.connected.any { link -> link.direct() == null } }) step()
        assertTrue(rooms.any { it.links.any { link -> !link.idle } })
        drain()
        repeat(3) {
            tick(); drain()
            rooms.forEachIndexed { i, room ->
                val fixes = room.connected.map { checkNotNull(it.direct()) }
                assertEquals(phones.filterIndexed { j, _ -> i != j }.map { it.key.id }.toSet(),
                    fixes.map { it.point.author }.toSet())
                assertTrue(fixes.all { it.point.timeMs == phones[i].wall })
                assertEquals(288, phones[i].replica.visible().count())
            }
        }
        gps = false
        tick(); drain()
        checkNames()
        assertTrue(rooms.all { it.connected.all { link -> link.direct() == null } })
        if (route == Route.BOTH) {
            // The very last frame from A reached B just after C's.
            // Expiry of the inner path can precede Dart's outer timer.
            phones.forEach { it.wall += 92; it.elapsed += 92 }
            enqueue(0, rooms[0].pulse().filter { it.slot == 0 }); drain()
            phones.forEach { it.wall += 29907; it.elapsed += 29907 }
            val client = rooms[1]
            client.pulse()
            phones.forEach { it.wall++; it.elapsed++ }
            assertThrows(IllegalStateException::class.java) { client.pulse() }
            rooms.forEach { it.close() }
            assertTrue(client.connected.isEmpty())
            return
        }
        if (route == Route.DROP || route == Route.NO_DROP) {
            // C is silent. The owner is still sending authenticated traffic.
            // Neither GPS data nor the owner's own heartbeat may renew C.
            val client = rooms[1]
            val direct = client.connected.single { it.connectedPeer == a.key.id }
            val old = rooms[2].pulse()
            phones.forEach { it.wall += 29999; it.elapsed += 29999 }
            enqueue(0, rooms[0].pulse().filter { it.slot == 0 }); drain()
            assertEquals(2, client.connected.size)
            phones.forEach { it.wall++; it.elapsed++ }
            enqueue(1, client.pulse()); drain()
            assertSame(direct, client.connected.single())
            assertNull(client.relayOwnerNext)
            assertFalse(client.connected.any { it.connectedPeer == c.key.id })
            assertTrue(b.replica.isMember(c.key.id))
            // A frame of the retired inner session cannot revive it.
            // C is out of range. Only deliver writes addressed to B.
            for (write in old) {
                val routed = rooms[0].receive(1, write.frame) { null }
                enqueue(0, routed.filter { it.slot == 0 })
            }
            drain()
            assertSame(direct, client.connected.single())
            if (route == Route.DROP) {
                rooms[2].close()
                enqueue(0, rooms[0].drop(1)); drain()
                enqueue(1, client.pulse()); drain()
                open(2); drain()
                assertTrue(rooms.all { it.connected.size == 2 })
                assertTrue(direct in client.connected)
            } else {
                b.elapsed += 5000
                assertThrows(IllegalStateException::class.java) { client.pulse() }
            }
            rooms.forEach { it.close() }
            return
        }
        if (route == Route.AGE) {
            val scanner = (1..2).single { rooms[it].relayOwnerNext == false }
            val client = rooms[scanner]
            val clock = phones[scanner]
            assertTrue(rooms.filter { it !== client }.all { it.innerAgeMs(clock.elapsed) == null })
            assertEquals(0L, client.innerAgeMs(clock.elapsed))
            phones.forEach { it.wall += 11000; it.elapsed += 11000 }
            enqueue(0, rooms[0].pulse()); drain()
            assertEquals(11000L, client.innerAgeMs(clock.elapsed))
            tick(); drain()
            assertEquals(0L, client.innerAgeMs(clock.elapsed))
            assertTrue(client.connected.size == 2 && client.connected.all { it.direct() == null })
            rooms.forEach { it.close() }
            assertNull(client.innerAgeMs(clock.elapsed))
            return
        }
        gps = true
        tick(); drain()
        assertTrue(rooms.all { it.connected.all { link -> link.direct() != null } })
        if (history) {
            a.replica.revoke(a.replica.authority!!.membership(c.key.id)!!.ticket)
            enqueue(0, rooms[0].changed()); drain()
            assertEquals(0, b.count(c))
            assertEquals(0, a.count(c))
            assertFalse(a.replica.participantNames.containsKey(c.key.id))
            assertFalse(b.replica.participantNames.containsKey(c.key.id))
            assertTrue(c.replica.participantNames.isEmpty())
            assertTrue(rooms[2].connected.isEmpty())
            assertTrue(rooms.all { it.relayOwnerNext == null })
            assertEquals(a.key.id, rooms[1].connected.single().connectedPeer)
            rooms.forEach { it.close() }
            return
        }
        val stale = rooms[2].pulse().last()
        rooms[2].close()
        enqueue(0, rooms[0].drop(1)); drain()
        assertTrue(rooms.all { it.relayOwnerNext == null && it.innerAgeMs(b.elapsed) == null })
        assertEquals(1, rooms[1].connected.size)
        open(2); drain()
        tick(); drain()
        assertTrue(rooms.all { it.connected.size == 2 })
        b.elapsed += 30000
        assertTrue(runCatching { rooms[1].pulse() }.isFailure)
        assertTrue(runCatching { rooms[0].receive(1, stale.frame) { null } }.isFailure)
        rooms.forEach { it.close() }
        assertTrue(rooms.all { it.links.isEmpty() })
        assertTrue(rooms.all { it.relayOwnerNext == null })
        b.point(96); c.point(96)
        c.reconnect(b).close()
        checkNames()
        assertEquals(97, b.count(c))
        assertEquals(97, c.count(b))
        b.reconnect(a).close()
        assertEquals(97, a.count(c))
    }
    @Test fun historicalLiveCannotBeRelabelledAfterPulse() = checkHistoricalFloor(true, false)
    @Test fun historicalLiveCannotBeRelabelledBeforeFirstPulse() = checkHistoricalFloor(false, false)
    @Test fun volatileLiveStillUsesMatchingVertexFloor() = checkHistoricalFloor(false, true)

    private fun checkHistoricalFloor(priorPulse: Boolean, volatileFirst: Boolean) {
        val a = Phone().apply { replica.create(flags) }
        val b = Phone()
        val link = a.invite(b)
        fun advance() { a.wall += 1000; a.elapsed += 1000 }
        fun pulse(): SharedOutingPoint? {
            val reply = link.a.receive(link.b.presence().single()) {
                link.a.liveSample(1, a.wall, 123, 456, 30)
            }
            link.b.receive(reply.single())
            return link.b.direct()?.point
        }
        advance()
        if (volatileFirst) {
            assertTrue(pulse()!!.id > SharedOutingReplica.maxPointId)
            advance()
        }
        assertTrue(a.replica.capture(1, a.wall, 123, 456, 30))
        if (priorPulse) assertEquals(1, pulse()!!.id)
        val auth = a.replica.authority!!
        val limited = auth.with(auth.consent(a.key, SharedOutingAuthority.relay))
        a.replica.merge(limited.with(limited.historyGrants(a.key, 2).single()).bundle())
        // B retains permissive rights. Only the sender can prevent this disclosure.
        assertFalse(a.replica.authority!!.permits(a.key.id, b.key.id, 1))
        assertTrue(a.replica.authority!!.permits(a.key.id, b.key.id, 2))
        assertNull(pulse())
        assertNull(pulse())
        advance()
        assertEquals(a.wall, pulse()!!.timeMs)
        assertEquals(1, a.replica.stored)
    }

    @Test fun cachedLiveLosesRelayEvenWhenBothMembersRemain() {
        val a = Phone().apply { replica.create(flags) }
        val b = Phone()
        val link = a.invite(b)
        a.wall += 1000; a.elapsed += 1000
        fun sample() = link.a.liveSample(1, a.wall, 123, 456, 30)
        assertNotNull(sample())
        val auth = a.replica.authority!!
        a.replica.merge(auth.with(auth.consent(a.key, 0)).bundle())
        assertTrue(link.a.authenticated && a.replica.isMember(b.key.id) && a.replica.isMember())
        // Keep B on its old permissive authority to prove A suppresses the payload.
        val response = link.a.receive(link.b.presence().single()) { sample() }
        link.b.receive(response.single())
        assertNull(link.b.direct())
        assertNull(sample())
    }

    @Test fun cachedLiveCannotCrossRaisedFloorEvenAfterHistoryAdvances() {
        checkRaisedFloor(retryBeforeCapture = true)
        checkRaisedFloor(retryBeforeCapture = false)
    }

    private fun checkRaisedFloor(retryBeforeCapture: Boolean) {
        val a = Phone().apply { replica.create(flags) }
        val b = Phone()
        val link = a.invite(b)
        a.wall += 1000; a.elapsed += 1000
        val time = a.wall
        fun sample(at: Long) = link.a.liveSample(1, at, 123, 456, 30)
        val old = sample(time)!!
        val auth = a.replica.authority!!
        val limited = auth.with(auth.consent(a.key, SharedOutingAuthority.relay))
        a.replica.merge(limited.with(limited.historyGrants(a.key, 2).single()).bundle())
        val current = a.replica.authority!!
        assertFalse(current.permits(a.key.id, b.key.id, 1))
        assertTrue(current.permits(a.key.id, b.key.id, old.point.id))
        if (retryBeforeCapture) assertNull(sample(time))
        a.elapsed += 1000; a.wall += 1000
        if (retryBeforeCapture) assertNull(sample(a.wall))
        assertTrue(a.replica.capture(1, a.wall, 123, 456, 30))
        assertNull(sample(time))
        if (retryBeforeCapture) assertNull(sample(a.wall))
        a.elapsed += 1000; a.wall += 1000
        assertTrue(sample(a.wall)!!.point.id > old.point.id)
    }

    @Test fun interruptedOffersReuseTicketAcrossRebootAndRequireApproval() {
        val host = Phone().apply { replica.create(flags) }
        val guest = Phone()
        val first = host.replica.makeOffer(guest.key.publicKey).first
        repeat(40) {
            if (it % 10 == 0) host.reboot()
            assertArrayEquals(first, host.replica.makeOffer(guest.key.publicKey).first)
        }
        assertEquals(1, host.journal.state!!.issued.size)
        assertFalse(host.replica.isMember(guest.key.id))
        host.invite(guest).close()
        assertTrue(host.journal.state!!.pendingOffers.isEmpty())
        assertEquals(1, host.journal.state!!.issued.size)
        host.replica.revoke(SharedOutingAuthority.ticket(first))
        host.reboot()
        assertFalse(host.replica.isMember(guest.key.id))
        assertFalse(first.contentEquals(host.replica.makeOffer(guest.key.publicKey).first))
    }

    @Test fun distinctOffersStillRespectWithdrawalBudget() {
        val host = Phone().apply { replica.create(flags) }
        repeat(32) { host.replica.makeOffer(Phone().key.publicKey) }
        host.reboot()
        assertFalse(host.replica.mayInvite())
        assertThrows(IllegalArgumentException::class.java) { host.replica.makeOffer(Phone().key.publicKey) }
        host.replica.withdraw()
        assertNotNull(host.replica.pendingWithdrawal())
    }

    @Test fun liveWithdrawalReceiptsOnlyFollowAnAuthorityCommit() {
        for (rollback in listOf(false, true)) {
            val host = Phone().apply { replica.create(flags); replica.displayName = "Ponte" }
            val guest = Phone()
            val contact = host.invite(guest)
            assertEquals("Ponte", guest.replica.participantNames[host.key.id])
            val latePulse = contact.b.presence().single()
            host.replica.withdraw()
            val notice = contact.a.authorityChanged().single()
            // A pulse already in flight cannot produce a fix after withdrawal.
            assertTrue(contact.a.receive(latePulse) { error("No GPS after withdrawal") }.isEmpty())
            assertFalse(contact.a.authenticated)
            assertNotNull(host.replica.pendingWithdrawal())
            guest.journal.failNextState = rollback
            if (rollback) {
                assertThrows(IllegalStateException::class.java) { contact.b.receive(notice) }
                assertFalse(contact.b.acknowledgingWithdrawal)
            } else {
                val receipt = contact.b.receive(notice).single()
                assertTrue(contact.b.acknowledgingWithdrawal)
                assertTrue(guest.replica.participantNames.isEmpty())
                assertNotNull(host.replica.pendingWithdrawal())
                assertTrue(contact.a.receive(receipt).isEmpty())
                assertFalse(contact.a.acknowledgingWithdrawal)
            }
            contact.close()
            guest.reboot(); host.reboot()
            assertFalse(host.replica.isMember())
            assertEquals(rollback, guest.replica.isMember(host.key.id))
            assertEquals(rollback, host.replica.pendingWithdrawal() != null)
        }
    }

    private class Journal : SharedOutingStore {
        var state: SharedOutingState? = null
        val disk = linkedMapOf<Pair<String, Int>, SharedOutingPoint>()
        var failNextData = false
        var failNextState = false
        val batches = mutableListOf<Int>()
        override fun commit(state: SharedOutingState?, points: List<SharedOutingPoint>, scope: String) {
            check(state == null || state.scope == scope)
            if (state != null && failNextState) {
                failNextState = false
                error("Synthetic authority rollback")
            }
            if (points.isNotEmpty() && failNextData) {
                failNextData = false
                error("Synthetic SQLite rollback")
            }
            if (state != null) this.state = state
            if (points.isNotEmpty()) batches.add(points.size)
            points.forEach { disk[it.author to it.id] = it }
        }
    }

    private class Phone(val flags: Int = SharedOutingAuthority.allRights) {
        val key = KeyPairGenerator.getInstance("EC").run {
            initialize(ECGenParameterSpec("secp256r1")); generateKeyPair()
        }.let { SharedOutingAuthority.MemberKeys(it.public, it.private) }
        val journal = Journal()
        var wall = 1_000_000L
        var elapsed = 40_000L
        val clock = SharedOutingClock({ wall }, { elapsed })
        var replica = SharedOutingReplica(key, flags and SharedOutingAuthority.archive != 0, journal, clock = clock)
        fun reboot() {
            replica = SharedOutingReplica(key, replica.archive, journal, journal.state, journal.disk.values, clock)
        }
        fun point(n: Int = 0) = check(replica.capture(1, 100000L + n * 5000,
            11_000_000 + n, -22_000_000 - n, 40))
        fun authors() = replica.visible().map { it.author }.toSet()
        fun count(author: Phone) = replica.visible().count { it.author == author.key.id }
    }

    private class Contact(host: Phone, guest: Phone, admission: Boolean) {
        val a = SharedOutingLink(host.replica, true, admission, host.flags)
        val b = SharedOutingLink(guest.replica, false, admission, guest.flags)
        private val mailbox = ArrayDeque<Pair<SharedOutingLink, ByteArray>>()
        var frames = 0
            private set
        fun queue(recipient: SharedOutingLink, messages: List<ByteArray>) {
            messages.forEach { mailbox.add(recipient to it) }
        }
        fun drive(afterReceive: () -> Boolean = { true }) {
            while (mailbox.isNotEmpty()) {
                check(++frames < 10000)
                val (recipient, frame) = mailbox.removeFirst()
                val output = recipient.receive(frame)
                if (!afterReceive()) { mailbox.clear(); return }
                queue(if (recipient === a) b else a, output)
            }
        }
        fun begin(until: () -> Boolean = { true }) {
            queue(b, listOf(a.start())); queue(a, listOf(b.start())); drive(until)
        }
        fun close() { a.close(); b.close() }
        fun approve() {
            assertNotNull(a.sas)
            assertEquals(a.sas, b.sas)
            assertFalse(a.authenticated)
            queue(b, a.approve()); drive()
            assertFalse(a.authenticated)
            queue(a, b.approve()); drive()
            assertTrue(a.authenticated && b.authenticated)
        }
    }

    private fun Phone.invite(other: Phone) = Contact(this, other, true).apply { begin(); approve() }
    private fun Phone.reconnect(other: Phone) = Contact(this, other, false).apply {
        begin()
        assertTrue(a.authenticated && b.authenticated)
        assertNull(a.sas)
        assertNull(b.sas)
    }

    @Test fun detachedMembersRelayAndDelegateWithoutTheCreatorOrAdditionalTrustRoots() {
        val a = Phone().apply { replica.create(flags); repeat(67) { point(it) } }
        val b = Phone()
        val c = Phone(flags = SharedOutingAuthority.relay or SharedOutingAuthority.history)
        a.invite(b)
        a.invite(c)
        b.point()
        c.point()
        b.reconnect(c)
        assertEquals(67, c.count(a))
        assertEquals(1, b.count(c))
        assertEquals(0, b.journal.disk.keys.count { it.first == c.key.id })
        assertTrue(b.journal.batches.any { it == SharedOutingReplica.batchSize })

        val d = Phone()
        assertNull(d.replica.authority)
        b.invite(d)
        assertEquals(67, d.count(a))
        d.point()
        c.reconnect(d)
        assertEquals(1, c.count(d))
        assertEquals(setOf(a, b, c, d).map { it.key.id }.toSet(), d.authors())
        val oldIncarnation = d.replica.incarnation
        val previousId = d.replica.visible(d.key.id).single().id
        d.reboot()
        d.point(1)
        assertNotEquals(oldIncarnation, d.replica.incarnation)
        assertTrue(d.replica.visible(d.key.id).last().id > previousId + 1)
        d.reconnect(a)
        assertEquals(2, a.count(d))

        val relay = b.reconnect(c)
        b.replica.withdraw()
        relay.queue(relay.b, relay.a.authorityChanged())
        relay.drive()
        assertEquals(0, c.count(b))
        assertTrue(c.replica.authority?.membership(d.key.id) != null)
        c.reconnect(d)
        assertEquals(0, d.count(b))
        d.reboot()
        assertEquals(0, d.count(b))
        assertTrue(d.replica.isMember())
    }

    @Test fun targetedRevocationDoesNotAllowTheRecipientsOwnKeyToBypassRestore() {
        val a = Phone().apply { replica.create(flags) }
        val b = Phone()
        val c = Phone()
        val d = Phone()
        val e = Phone()
        a.invite(b); a.invite(c); b.reconnect(c); b.invite(d)
        d.invite(e).close()
        d.point()
        c.reconnect(d)
        assertEquals(1, c.count(d))
        assertTrue(c.replica.isMember(e.key.id))
        val ticket = b.replica.authority!!.membership(d.key.id)!!.ticket
        b.replica.revoke(ticket)
        b.reconnect(c)
        val revoked = Contact(c, d, false)
        revoked.begin()
        assertFalse(revoked.b.authenticated)
        assertEquals(0, c.count(d))
        assertFalse(c.replica.isMember(e.key.id))
        d.reboot()
        assertFalse(d.replica.isMember())
        assertFalse(d.replica.capture(1, 123000, 0, 0, 0))
        assertNull(d.replica.discoveryHint())
        assertEquals(0, d.count(d))
    }

    @Test fun historyPermissionSurvivesProcessRestartAndPartialReceiveIsIdempotent() {
        val a = Phone(flags = SharedOutingAuthority.relay or SharedOutingAuthority.archive)
            .apply { replica.create(flags); repeat(70) { point(it) } }
        val b = Phone()
        a.invite(b)
        assertEquals(0, b.count(a))
        a.reboot()
        repeat(75) { a.point(80 + it) }

        b.journal.failNextData = true
        val rollback = Contact(a, b, false)
        assertThrows(IllegalStateException::class.java) { rollback.begin() }
        assertEquals(0, b.count(a))
        assertEquals(0, rollback.a.durableReceipts)

        val lostAck = Contact(a, b, false)
        lostAck.queue(lostAck.b, listOf(lostAck.a.start()))
        lostAck.queue(lostAck.a, listOf(lostAck.b.start()))
        lostAck.drive { b.journal.disk.isEmpty() }
        assertEquals(32, b.journal.disk.size)
        assertEquals(0, lostAck.a.durableReceipts)
        b.reboot()
        val resumed = a.reconnect(b)
        assertEquals(75, b.count(a))
        assertEquals(43, resumed.a.durableReceipts)
        assertEquals(43, resumed.a.dataSent)
        assertTrue(resumed.a.offeredPages > 0)
        assertEquals(43, resumed.b.requestedPoints)
        assertEquals(43, resumed.b.receivedPoints)
        assertEquals(32, lostAck.b.receivedPoints)
        assertEquals(0, rollback.b.receivedPoints)
        assertEquals(75, b.replica.visible(a.key.id).map { it.id }.toSet().size)
        val unchanged = b.reconnect(a)
        assertEquals(0, unchanged.a.dataSent + unchanged.b.dataSent)
        println("P8 synthetic reconnection: commit lost before ACK, 43 missing of 75; " +
            "resume ${resumed.a.sentBytes + resumed.b.sentBytes} B, no-change ${unchanged.a.sentBytes + unchanged.b.sentBytes} B of binary frames")
        assertTrue(unchanged.a.idle && unchanged.b.idle)
    }

    @Test fun knownContactRejectsOldFramesAndOtherOutingsAndValidatesPointOrigin() {
        val a = Phone().apply { replica.create(flags) }
        val b = Phone()
        a.invite(b)
        val live = a.reconnect(b)
        val frame = live.a.presence().single()
        val reply = live.b.receive(frame)
        assertEquals(1, reply.size)
        assertTrue(live.a.receive(reply.single()).isEmpty())
        assertThrows(javax.crypto.AEADBadTagException::class.java) { live.b.receive(frame) }
        val next = a.reconnect(b)
        assertThrows(javax.crypto.AEADBadTagException::class.java) { next.b.receive(frame) }

        val outside = Phone().apply { replica.create(flags) }
        assertThrows(IllegalArgumentException::class.java) { Contact(b, outside, false).begin() }
        assertThrows(IllegalArgumentException::class.java) { b.replica.merge(outside.replica.bundle()) }
        a.point()
        val record = a.replica.visible(a.key.id).single()
        assertThrows(IllegalArgumentException::class.java) {
            b.replica.receive(a.key.id, listOf(record.copy(latE7 = record.latE7 + 1)), a.key.id)
        }
        assertEquals(0, b.count(a))
    }

    @Test fun onlyFirstPartyLiveDataSetsTheMarkerAndArchiveRequiresBothChoices() {
        val a = Phone().apply { replica.create(flags) }
        val b = Phone()
        // Receiver B may consent to its own archive while declining peer copies.
        b.replica = SharedOutingReplica(b.key, false, b.journal, clock = b.clock)
        val c = Phone()
        a.invite(b); a.invite(c)
        assertTrue(a.replica.capture(1, a.wall, 0, 0, 40))
        val direct = a.reconnect(b)
        assertEquals(1, direct.a.volatileReceipts)
        assertEquals(0, b.journal.disk.size)
        assertEquals(a.key.id, direct.b.direct()?.point?.author)
        val forwarded = b.reconnect(c)
        assertEquals(1, c.count(a))
        assertEquals(1, c.journal.disk.size)
        assertNull(forwarded.b.direct())
    }

    @Test fun acceptedSourceIdsPreserveAnIntentionalGapAcrossTheLink() {
        val a = Phone().apply { replica.create(flags) }
        val b = Phone()
        a.invite(b)
        assertTrue(a.replica.capture(1, 100000, 10, 10, 40, sourceId = 1))
        assertTrue(a.replica.capture(1, 105000, 20, 20, 40, sourceId = 3))
        a.reconnect(b)
        assertEquals(listOf(1, 3), b.replica.visible(a.key.id).map { it.id }.toList())
    }

    @Test fun stationarySupportIsLiveOnlyAcrossPulsesAndReconnection() {
        val a = Phone(SharedOutingAuthority.relay).apply { replica.create(flags) }
        val b = Phone(SharedOutingAuthority.relay)
        val c = Phone(0)
        val link = a.invite(b)
        fun advance(ms: Long) {
            for (p in listOf(a,b,c)) { p.wall += ms; p.elapsed += ms }
        }
        fun checkPulse(sender: SharedOutingLink, receiver: SharedOutingLink, time: Long, delay: Long = 0) {
            val reply = sender.receive(receiver.presence().single()) {
                sender.liveSample(1, time, 123, 456, 30)
            }.single()
            advance(delay)
            receiver.receive(reply)
        }
        checkPulse(link.a, link.b, a.wall - 1)
        assertNull(link.b.direct())
        repeat(6) {
            advance(15000)
            checkPulse(link.a, link.b, a.wall)
            checkPulse(link.b, link.a, b.wall)
            assertEquals(a.wall, link.b.direct()!!.point.timeMs)
            assertEquals(b.wall, link.a.direct()!!.point.timeMs)
        }
        val sample = link.b.direct()!!.point
        assertThrows(IllegalArgumentException::class.java) {
            b.replica.receive(a.key.id, listOf(sample), a.key.id)
        }
        assertEquals(0, a.replica.stored + b.replica.stored)
        assertTrue(a.journal.disk.isEmpty() && b.journal.disk.isEmpty())
        advance(15000)
        checkPulse(link.a, link.b, sample.timeMs)
        assertEquals(15000L, link.b.direct()!!.ageAt(b.elapsed))
        advance(15001)
        checkPulse(link.a, link.b, sample.timeMs)
        assertNull(link.b.direct())
        checkPulse(link.a, link.b, a.wall, 5001)
        assertNull(link.b.direct())
        a.wall += 60000
        checkPulse(link.a, link.b, a.wall)
        assertNull(link.b.direct())
        advance(5000)
        // A fresh historical capture after the clock reset must not regress
        // the live identifier behind the last volatile response.
        assertTrue(a.replica.capture(1, a.wall, 123, 456, 30))
        checkPulse(link.a, link.b, a.wall)
        assertEquals(a.wall, link.b.direct()!!.point.timeMs)
        link.close()
        assertNull(link.b.direct())
        val other = a.invite(c)
        advance(5000)
        checkPulse(other.b, other.a, c.wall)
        assertNull(other.a.direct())
        other.close()
        val again = a.reconnect(b)
        checkPulse(again.a, again.b, a.wall - 1000)
        assertNull(again.b.direct())
        advance(5000)
        assertTrue(a.replica.capture(1, a.wall, 1, 2, 30, 1))
        advance(15000)
        checkPulse(again.a, again.b, a.wall)
        assertEquals(123, again.b.direct()!!.point.latE7)
        assertTrue(a.replica.capture(1, a.wall, 3, 4, 30, 2))
        again.queue(again.b, again.a.pump()); again.drive()
        assertEquals(listOf(1, 2, 3), b.replica.visible(a.key.id).map { it.id }.toList())
        assertEquals(123, again.b.direct()!!.point.latE7)
        b.replica.withdraw()
        assertNull(again.b.direct())
        assertNull(again.b.liveSample(1, b.wall, 1, 2, 30))
        a.replica.finish()
        assertNull(again.a.liveSample(1, a.wall, 1, 2, 30))
    }

    @Test fun liveUsesTheOriginAgeEvenWithBacklogDuplicateAndClockJumps() {
        val a = Phone().apply { replica.create(flags) }
        val b = Phone().apply { wall += 60_000 }
        val c = Phone().apply { wall -= 60_000 }
        a.invite(b); a.invite(c)
        repeat(67) { a.point(it) }
        assertTrue(a.replica.capture(1, a.wall, 0, 1, 40))
        val first = Contact(a, b, false)
        first.begin { first.b.direct() == null }
        assertNotNull(first.b.direct())
        assertTrue(b.count(a) < 68)
        first.close()
        a.reconnect(b).close()
        val known = a.reconnect(b)
        assertEquals(0, known.a.dataSent)
        assertEquals(0L, known.b.direct()!!.ageAt(b.elapsed))
        val ahead = a.reconnect(c)
        assertNotNull(ahead.b.direct())
        ahead.close()

        b.wall -= 240_000
        b.elapsed += 4_000
        assertEquals(4000L, known.b.direct()!!.ageAt(b.elapsed))
        val delayed = known.a.receive(known.b.presence().single()).single()
        b.elapsed += 5_001
        known.b.receive(delayed)
        assertNull(known.b.direct())

        // An author's clock change cannot refresh their earlier fix.
        a.wall -= 120_000
        a.elapsed += 31_000
        known.queue(known.a, known.b.presence()); known.drive()
        assertNull(known.b.direct())
        assertTrue(a.replica.capture(1, a.wall - 100, 0, 2, 40))
        known.queue(known.a, known.b.presence()); known.drive()
        assertNull(known.b.direct())
        a.elapsed += 1_000
        a.wall += 1_000
        assertTrue(a.replica.capture(1, a.wall, 0, 3, 40))
        known.queue(known.a, known.b.presence()); known.drive()
        assertEquals(3, known.b.direct()!!.point.lonE7)
        a.reboot()
        assertNull(a.reconnect(b).b.direct())
    }

    @Test fun aPagePerEncounterAdvancesAllAuthorsWhileCaptureContinues() {
        val (b, a) = List(2) { Phone() }.sortedBy { it.key.id }
        a.replica.create(a.flags)
        val c = Phone()
        a.invite(b); a.invite(c)
        b.reconnect(c).close()
        repeat(90) { a.point(it); b.point(it) }
        a.reconnect(b).close()
        repeat(8) { encounter ->
            b.point(100 + encounter)
            val short = Contact(b, c, false)
            short.begin { short.a.durableReceipts == 0 }
            short.close()
        }
        assertEquals(90, c.count(a))
        assertTrue(c.count(b) >= 90)
    }

    @Test fun lateRowsReopenOnlyTheRelevantCursorAndDisputedPointsStayHidden() {
        val a = Phone().apply { replica.create(flags) }
        val b = Phone()
        val c = Phone()
        a.invite(b); a.invite(c); b.reconnect(c).close()
        a.point(1); a.point(2)
        val rows = a.replica.visible(a.key.id).toList()
        b.replica.receive(a.key.id, listOf(rows.last()), a.key.id)
        val contact = b.reconnect(c)
        assertEquals(listOf(2), c.replica.visible(a.key.id).map { it.id }.toList())
        b.replica.receive(a.key.id, listOf(rows.first()), a.key.id)
        contact.queue(contact.b, contact.a.pump()); contact.drive()
        assertEquals(listOf(1, 2), c.replica.visible(a.key.id).map { it.id }.toList())
        val revision = rows.first().copy(latE7 = rows.first().latE7 + 1)
        val variant = revision.copy(signature = SharedOutingWire.sign(a.key.signer, revision.body(a.replica.scope!!)))
        b.replica.receive(a.key.id, listOf(variant), a.key.id)
        contact.queue(contact.b, contact.a.pump()); contact.drive()
        assertEquals(listOf(2), c.replica.visible(a.key.id).map { it.id }.toList())
    }

    @Test fun aNewReceiverProcessRestartsInventoryForFormerlyVolatileRows() {
        val a = Phone().apply { replica.create(flags); repeat(36) { point(it) } }
        val b = Phone(flags = SharedOutingAuthority.relay or SharedOutingAuthority.history)
        a.invite(b).close()
        assertEquals(36, b.count(a))
        assertTrue(b.journal.disk.isEmpty())
        val steady = a.reconnect(b)
        assertEquals(0, steady.a.dataSent)
        steady.close()
        b.reboot()
        assertEquals(0, b.count(a))
        assertEquals(36, a.reconnect(b).a.dataSent)
        assertEquals(36, b.count(a))
    }

    @Test fun isolatedWithdrawalAfterRebootSendsOnlyItsSignedEventAndSurvivesLostReceipt() {
        val a = Phone().apply { replica.create(flags) }
        val b = Phone()
        val c = Phone()
        val d = Phone()
        a.invite(b); a.invite(c); b.reconnect(c).close()
        b.invite(d)
        b.point()
        b.reconnect(c).close()
        assertEquals(1, c.count(b))
        b.replica.withdraw()
        b.replica.finish()
        b.reboot()
        assertNotNull(b.replica.discoveryHint())
        assertFalse(b.replica.isMember())
        assertFalse(b.replica.capture(1, b.wall, 0, 0, 0))

        val first = Contact(b, c, false)
        first.begin { c.replica.isMember(b.key.id) }
        assertEquals(0, c.count(b))
        assertNotNull(b.replica.pendingWithdrawal())
        assertEquals(0, first.a.dataSent + first.b.dataSent)
        first.close()
        c.reboot()
        b.reboot()
        val again = Contact(c, b, false)
        again.begin()
        assertFalse(again.a.authenticated || again.b.authenticated)
        assertNull(again.a.direct()); assertNull(again.b.direct())
        assertEquals(0, again.a.dataSent + again.b.dataSent)
        b.reboot()
        assertNull(b.replica.pendingWithdrawal())
        assertNull(b.replica.discoveryHint())
        assertFalse(b.replica.isMember())
        assertTrue(c.replica.isMember(d.key.id))
    }

    @Test fun allTwentyAuthorsHaveIndependentPointAndAuthorityBudgets() {
        val first = Phone().apply { replica.create(flags) }
        val peers = listOf(first) + List(19) { Phone() }
        for (phone in peers.drop(1)) {
            first.invite(phone)
            phone.point()
            phone.reconnect(first)
        }
        first.point()
        assertEquals(20, first.authors().size)
        assertEquals(20, first.journal.disk.size)
        assertEquals(5760, 8 * 60 * 60 / 5)
        assertTrue(SharedOutingReplica.maxPointsPerAuthor >= 8 * 60 * 60 / 5)
        val record = first.replica.visible().first()
        val bytes = SharedOutingWire.pack { record.writeTo(this) }.size
        assertTrue(bytes <= SharedOutingPoint.maxEncoded)
        assertEquals(19, first.replica.verified)
        println("P8 synthetic capacity: authors=${first.authors().size}, DATA record=$bytes B, origin checks=${first.replica.verified}")
    }
}
