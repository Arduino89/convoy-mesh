package com.example.convoy_mesh

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.assertNull
import org.junit.Test

class WifiDirectSessionTest {
    @Test
    fun sharedGroupRequiresTheCurrentRoleAndInvalidatesEarlierInfoRequests() {
        val session = WifiDirectSession("shared", shared = true)
        val before = session.connectionInfoRevision
        assertFalse(session.acceptsGroup(true))
        assertFalse(session.acceptsGroup(false))
        session.expectSharedGroup(owner = false)
        assertTrue(session.connectionInfoRevision > before)
        assertTrue(session.acceptsGroup(false))
        assertFalse(session.acceptsGroup(true))
        session.resetTransport()
        assertFalse(session.acceptsGroup(false))
        session.expectSharedGroup(owner = true)
        assertTrue(session.acceptsGroup(true))
        assertFalse(session.acceptsGroup(false))
        session.invalidate()
        assertFalse(session.acceptsGroup(true))
        val lab = WifiDirectSession("lab")
        assertTrue(lab.acceptsGroup(true))
        assertTrue(lab.acceptsGroup(false))
    }

    @Test
    fun repeatedMatchingTxtCanRecheckAnEmptyPeerListOncePerDiscovery() {
        val session = WifiDirectSession("shared", shared = true)
        session.beginNameDiscovery()
        session.expectedCode = "inv-31"
        assertTrue(session.receiveGroupCode("other", "inv-30"))
        assertFalse(session.recheckMissingPeer("other"))
        assertTrue(session.receiveGroupCode("first", "inv-31"))
        assertFalse(session.receiveGroupCode("first", "inv-31"))
        assertTrue(session.recheckMissingPeer("first"))
        assertFalse(session.recheckMissingPeer("first"))
        assertNull(session.addressForPeer("peer-01"))
        session.beginNameDiscovery()
        assertFalse(session.recheckMissingPeer("first"))
        assertTrue(session.receiveGroupCode("first", "inv-31"))
        assertEquals("peer-01", session.peerForAddress("first"))
        assertFalse(session.recheckMissingPeer("first"))
        session.invalidate()
        assertFalse(session.recheckMissingPeer("first"))
    }

    @Test
    fun transportResetKeepsAliasForSameAddressUntilSessionEnds() {
        val session = WifiDirectSession("authorized")
        session.beginNameDiscovery()
        session.nameRequestRegistered = true
        session.wasGroupFormed = true
        val connectionRevision = session.connectionInfoRevision
        val peerRevision = session.peerSnapshotRevision
        assertEquals("peer-01", session.peerForAddress("known"))
        assertTrue(session.receiveGroupCode("known", "07"))
        session.resetTransport()
        assertTrue(session.isActive)
        assertTrue(session.connectionInfoRevision > connectionRevision)
        assertTrue(session.peerSnapshotRevision > peerRevision)
        assertFalse(session.wasGroupFormed)
        assertFalse(session.nameRequestRegistered)
        assertNull(session.groupCodeForAddress("known"))
        assertEquals("peer-02", session.peerForAddress("new"))
        assertEquals("peer-01", session.peerForAddress("known"))
        session.invalidate()
        assertNull(session.addressForPeer("peer-01"))
    }

    @Test
    fun shortGroupHintsKeepCollisionsSeparateAndExpireWithDiscovery() {
        val session = WifiDirectSession("room")
        session.beginNameDiscovery()
        assertTrue(session.receiveGroupCode("first", "07"))
        assertTrue(session.receiveGroupCode("second", "07"))
        assertEquals(WifiDirectSession.NameMapping.LABEL_ABSENT, session.mapDeclaredName("second", null))
        assertEquals(WifiDirectSession.NameMapping.INVALID_LABEL, session.mapDeclaredName("second", "bad\u202ename"))
        assertEquals("07", session.groupCodeForAddress("first"))
        assertEquals("07", session.groupCodeForAddress("second"))
        assertTrue(session.receiveGroupCode("first", "07\n"))
        assertNull(session.groupCodeForAddress("first"))
        assertEquals("07", session.groupCodeForAddress("second"))
        for (index in 0..30) assertTrue(session.receiveGroupCode("peer$index", "00"))
        assertFalse(session.receiveGroupCode("overflow", "00"))
        session.beginNameDiscovery()
        assertNull(session.groupCodeForAddress("second"))
        session.invalidate()
        assertFalse(session.receiveGroupCode("late", "07"))
    }

    @Test
    fun invalidatedSessionDropsQueuedEventsAndCannotRecreateAliases() {
        val old = WifiDirectSession("old")
        val queue = mutableListOf<Runnable>()
        val delivered = mutableListOf<String>()

        assertEquals("peer-01", old.peerForAddress("first"))
        old.post(queue::add) { delivered.add("old ready") }
        queue.removeAt(0).run()
        old.post(queue::add) { delivered.add("old queued group") }

        old.invalidate()
        assertNull(old.peerForAddress("late"))
        assertNull(old.addressForPeer("peer-01"))
        old.post(queue::add) { delivered.add("old late disconnect") }

        val current = WifiDirectSession("new")
        assertEquals("peer-01", current.peerForAddress("second"))
        assertNull(old.peerForAddress("later"))
        assertEquals("second", current.addressForPeer("peer-01"))
        current.post(queue::add) { delivered.add("new group") }
        queue.forEach(Runnable::run)

        assertEquals(listOf("old ready", "new group"), delivered)
    }
    @Test
    fun declaredNamesOnlyDecorateKnownPeersInTheDiscoverySession() {
        val session = WifiDirectSession("old")
        session.beginNameDiscovery()
        assertFalse(session.receiveDeclaredName("unknown", "Convoy"))
        assertEquals("peer-01", session.peerForAddress("first"))
        assertEquals("peer-02", session.peerForAddress("second"))
        assertTrue(session.receiveDeclaredName("first", "Nome Finto"))
        assertTrue(session.receiveDeclaredName("second", "Nome Finto"))
        assertEquals("Nome Finto", session.declaredNameForAddress("first"))
        assertEquals("first", session.addressForPeer("peer-01"))
        assertEquals("second", session.addressForPeer("peer-02"))
        assertFalse(session.receiveDeclaredName("first", "bad\u202ename"))
        assertNull(WifiDirectSession.cleanDeclaredName("192.168.1.1"))
        assertEquals("Nome Origi", WifiDirectSession.cleanDeclaredName("Nome Origine Lungo"))
        session.beginNameDiscovery()
        assertNull(session.declaredNameForAddress("first"))
        session.nameDiscoveryAllowed = false
        assertFalse(session.receiveDeclaredName("first", "Convoy"))
        session.invalidate()
        assertFalse(session.receiveDeclaredName("first", "Convoy"))
        val next = WifiDirectSession("new")
        next.beginNameDiscovery()
        assertEquals("peer-01", next.peerForAddress("first"))
        assertNull(next.declaredNameForAddress("first"))
    }
    @Test
    fun txtBeforePeerListingIsMappedOnlyAfterDiscoveryAndCountersAreAnonymous() {
        val session = WifiDirectSession("lab")
        session.beginNameDiscovery()
        val waiting = session.mapDeclaredName("radio", "Convoy")
        assertEquals(WifiDirectSession.NameMapping.WAITING_PEER, waiting)
        assertNull(session.declaredNameForAddress("radio"))
        assertEquals(mapOf(
            "txt_received" to 1, "domain_matched" to 1, "peer_mapped" to 0,
            "mapping" to "waiting_peer",
        ), session.countTxt(true, waiting))
        assertEquals("peer-01", session.peerForAddress("radio"))
        assertEquals("Convoy", session.declaredNameForAddress("radio"))
        session.mapDeclaredName("late", "Convoy")
        session.beginNameDiscovery(clearNames = false)
        assertEquals("Convoy", session.declaredNameForAddress("radio"))
        session.peerForAddress("late")
        assertNull(session.declaredNameForAddress("late"))
        session.invalidate()
        assertNull(session.declaredNameForAddress("radio"))
    }
    @Test
    fun actionDeadlineIgnoresLateAndroidReply() {
        val outcomes = mutableListOf<Pair<String, Int?>>()
        val timeout = WifiDirectActionReply { outcome, code -> outcomes.add(outcome to code) }
        timeout.finish("unavailable")
        timeout.finish("accepted")
        val rejected = WifiDirectActionReply { outcome, code -> outcomes.add(outcome to code) }
        rejected.finish("rejected", 2)
        rejected.finish("unavailable")
        assertEquals(listOf("unavailable" to null, "rejected" to 2), outcomes)
    }
}
