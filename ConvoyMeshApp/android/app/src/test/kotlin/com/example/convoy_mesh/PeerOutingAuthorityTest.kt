package com.example.convoy_mesh

import com.example.convoy_mesh.PeerOutingAuthority.Companion.ARCHIVE
import com.example.convoy_mesh.PeerOutingAuthority.Companion.DELEGATE
import com.example.convoy_mesh.PeerOutingAuthority.Companion.READ
import com.example.convoy_mesh.PeerOutingAuthority.Companion.RELAY
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.spec.ECGenParameterSpec
import org.junit.Assert.*
import org.junit.Test

class PeerOutingAuthorityTest {
    private val a = key()
    private val b = key()
    private val c = key()
    private val d = key()
    private val outing = "1".repeat(32)
    private val incarnation = "2".repeat(32)
    private val channel = "3".repeat(64)
    private val roots = mapOf(a.public to true, b.public to true, c.public to true)
    private val rights = READ or RELAY or DELEGATE or ARCHIVE

    @Test fun delegateInTheAuthorsAbsenceWithIndependentCarrierAndRecipientGrants() {
        val receiver = PeerOutingAuthority(outing, d.public, roots + (d.public to false))
        // D's local trust in its own key does not make it an admitted member
        // for the B/C view, and A's author signature must survive the relay.
        val bView = PeerOutingAuthority(outing, b.public, roots)
        assertNull(bView.challenge(d.public))
        val admission = admission(bView, b, d, false)
        assertFalse(bView.admit(admission.copy(acceptanceSignature = ByteArray(64))))
        assertTrue(bView.admit(admission))
        assertFalse(bView.admit(admission))
        assertNotNull(bView.challenge(d.public))

        val carrier = grant(receiver, a, b, rights)
        val toD = grant(receiver, b, d, READ or ARCHIVE)
        val link = link(receiver, d, b)
        val dLink = link(bView, b, d)
        assertTrue(bView.allows(dLink, a.public, incarnation, 1,
            listOf(carrier), listOf(carrier, toD), true, outgoing = true))
        val dPoint = point().copy(author = d.public)
        val dConsent = grant(bView, d, b, READ, author = d)
        assertTrue(bView.accepts(dLink, dPoint, sign(d, bView.pointBody(dPoint)),
            emptyList(), listOf(dConsent), false))
        assertFalse(bView.admit(admission(bView, d, key(), false)))
        val point = point()
        val proof = sign(a, receiver.pointBody(point))
        assertFalse(receiver.accepts(link, point, proof, listOf(carrier), emptyList(), true))
        assertTrue(receiver.accepts(link, point, proof, listOf(carrier), listOf(carrier, toD), true))
        assertFalse(receiver.accepts(link, point.copy(segment = 2), proof,
            listOf(carrier), listOf(carrier, toD), true))
        assertFalse(receiver.accepts(link, point, sign(b, receiver.pointBody(point)),
            listOf(carrier), listOf(carrier, toD), true))
        assertFalse(receiver.accepts(link, point, proof,
            listOf(grant(receiver, a, b, READ)), listOf(carrier, toD), true))
        val otherCarrier = grant(receiver, a, c, READ or RELAY)
        assertTrue(receiver.accepts(link(receiver, d, c), point, proof,
            listOf(otherCarrier), listOf(carrier, toD), true))
    }

    @Test fun delegationCannotWidenTheHistoricalRangeOrArchiveRight() {
        val owner = PeerOutingAuthority(outing, c.public, roots)
        val link = link(owner, c, b)
        val parent = grant(owner, a, b, rights and ARCHIVE.inv(), first = 2)
        val archive = grant(owner, b, c, READ or ARCHIVE, first = 2)
        val broadened = grant(owner, b, c, READ, first = 1)
        val limited = grant(owner, b, c, READ, first = 2)
        for (val invalid in listOf(archive, broadened)) {
            assertFalse(owner.allows(link, a.public, incarnation, 2,
                listOf(parent), listOf(parent, invalid), false))
        }
        assertFalse(owner.allows(link, a.public, incarnation, 1, listOf(parent), listOf(parent, limited), false))
        assertFalse(owner.allows(link, a.public, incarnation, 2, listOf(parent), listOf(parent, limited), true))
        assertTrue(owner.allows(link, a.public, incarnation, 2, listOf(parent), listOf(parent, limited), false))
    }

    @Test fun freshEncounterAndAuthorWithdrawalAreRequiredOnEveryUse() {
        val owner = PeerOutingAuthority(outing, c.public, roots)
        val firstNonce = owner.challenge(b.public)!!
        val proof = sign(b, owner.challengeBody(c.public, b.public, firstNonce, channel))
        val first = owner.open(b.public, channel, proof)!!
        assertNull(owner.open(b.public, channel, proof))
        assertNotNull(owner.challenge(b.public))
        assertNull(owner.open(b.public, channel, proof))
        val current = link(owner, c, b)
        val from = grant(owner, a, b, READ or RELAY)
        val to = grant(owner, a, c, READ)
        val point = point()
        val signed = sign(a, owner.pointBody(point))
        assertFalse(owner.accepts(first, point, signed, listOf(from), listOf(to), false))
        assertTrue(owner.accepts(current, point, signed, listOf(from), listOf(to), false))
        val foreign = PeerOutingAuthority("f".repeat(32), c.public, roots)
        assertFalse(foreign.accepts(link(foreign, c, b), point, signed, listOf(from), listOf(to), false))

        val id = PeerOutingAuthority.digest(owner.traceBody(to))
        assertTrue(owner.revoke(b.public, id, sign(b, owner.revocationBody(b.public, id))))
        assertTrue(owner.accepts(current, point, signed, listOf(from), listOf(to), false))
        assertTrue(owner.revoke(a.public, id, sign(a, owner.revocationBody(a.public, id))))
        assertFalse(owner.accepts(current, point, signed, listOf(from), listOf(to), false))
        assertFalse(owner.withdraw(a.public, sign(b, owner.withdrawalBody(a.public))))
        assertTrue(owner.withdraw(a.public, sign(a, owner.withdrawalBody(a.public))))
        assertNull(owner.challenge(a.public))
    }

    private fun point() = PeerOutingAuthority.Point(a.public, incarnation, 1, 1, 5000, 0, 200, 30)

    private fun link(owner: PeerOutingAuthority, self: KeyPair, peer: KeyPair): PeerOutingAuthority.Link {
        val nonce = owner.challenge(peer.public)!!
        return owner.open(peer.public, channel, sign(peer,
            owner.challengeBody(self.public, peer.public, nonce, channel)))!!
    }

    private fun admission(owner: PeerOutingAuthority, from: KeyPair, to: KeyPair, delegate: Boolean)
        : PeerOutingAuthority.Admission {
        val body = owner.admissionBody(from.public, to.public, delegate)
        return PeerOutingAuthority.Admission(from.public, to.public, delegate, sign(from, body),
            sign(to, owner.acceptanceBody(body)))
    }

    private fun grant(owner: PeerOutingAuthority, from: KeyPair, to: KeyPair, rights: Int, first: Int = 1, author: KeyPair = a)
        : PeerOutingAuthority.TraceGrant {
        val g = PeerOutingAuthority.TraceGrant(
            from.public, to.public, author.public, incarnation, first, 20, rights, byteArrayOf())
        return g.copy(signature = sign(from, owner.traceBody(g)))
    }

    private fun key() = KeyPairGenerator.getInstance("EC").apply {
        initialize(ECGenParameterSpec("secp256r1"))
    }.generateKeyPair()

    private fun sign(pair: KeyPair, bytes: ByteArray) = PeerOutingAuthority.sign(pair.private, bytes)
}
