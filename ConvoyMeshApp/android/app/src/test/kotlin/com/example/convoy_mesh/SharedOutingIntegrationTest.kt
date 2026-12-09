package com.example.convoy_mesh

import org.junit.Assert.*
import org.junit.Test
import java.security.KeyPairGenerator
import java.security.spec.ECGenParameterSpec
import java.util.ArrayDeque

class SharedOutingIntegrationTest {
    private class Journal : SharedOutingStore {
        var state: SharedOutingState? = null
        val disk = linkedMapOf<Pair<String, Int>, SharedOutingPoint>()
        var failNextData = false
        val batches = mutableListOf<Int>()
        override fun commit(state: SharedOutingState?, points: List<SharedOutingPoint>, scope: String) {
            check(state == null || state.scope == scope)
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
        var replica = SharedOutingReplica(key, flags and SharedOutingAuthority.archive != 0, journal)
        fun reboot() {
            replica = SharedOutingReplica(key, replica.archive, journal, journal.state, journal.disk.values)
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
        fun begin() {
            queue(b, listOf(a.start())); queue(a, listOf(b.start())); drive()
        }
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
        a.invite(b); a.invite(c); b.reconnect(c); b.invite(d)
        d.point()
        c.reconnect(d)
        assertEquals(1, c.count(d))
        val ticket = b.replica.authority!!.membership(d.key.id)!!.ticket
        b.replica.revoke(ticket)
        b.reconnect(c)
        val revoked = Contact(c, d, false)
        revoked.begin()
        assertFalse(revoked.b.authenticated)
        assertEquals(0, c.count(d))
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
        assertTrue(live.b.receive(frame).isEmpty())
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
        b.replica = SharedOutingReplica(b.key, false, b.journal)
        val c = Phone()
        a.invite(b); a.invite(c)
        assertTrue(a.replica.capture(1, System.currentTimeMillis(), 0, 0, 40))
        val direct = a.reconnect(b)
        assertEquals(1, direct.a.volatileReceipts)
        assertEquals(0, b.journal.disk.size)
        assertEquals(a.key.id, direct.b.direct?.author)
        val forwarded = b.reconnect(c)
        assertEquals(1, c.count(a))
        assertEquals(1, c.journal.disk.size)
        assertNull(forwarded.b.direct)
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
