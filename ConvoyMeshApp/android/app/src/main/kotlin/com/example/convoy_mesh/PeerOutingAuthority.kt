package com.example.convoy_mesh

import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.security.AlgorithmParameters
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.PublicKey
import java.security.SecureRandom
import java.security.Signature
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec
import java.security.spec.ECParameterSpec

/** Verifier for beta consent and provenance. All trust anchors are supplied
 * after explicit local verification. This class has no radio or disk access. */
internal class PeerOutingAuthority(
    val outing: String,
    private val local: PublicKey,
    verifiedPeers: Map<PublicKey, Boolean>,
) {
    private val anchors = verifiedPeers.mapKeys { keyId(it.key) }
    private val localId = keyId(local)
    private val admissions = mutableMapOf<String, Admission>()
    private val withdrawals = mutableSetOf<String>()
    private val revocations = mutableSetOf<Pair<String, String>>()
    private val pending = mutableMapOf<String, String>()
    private val active = mutableMapOf<String, Link>()

    init {
        require(token.matches(outing) && anchors.size in 1..20 && localId in anchors)
    }

    data class Admission(
        val issuer: PublicKey, val subject: PublicKey, val canDelegate: Boolean,
        val sponsorSignature: ByteArray, val acceptanceSignature: ByteArray,
    )

    data class TraceGrant(
        val issuer: PublicKey, val subject: PublicKey, val author: PublicKey,
        val incarnation: String, val first: Int, val last: Int,
        val rights: Int, val signature: ByteArray,
    )

    data class Point(
        val author: PublicKey, val incarnation: String, val id: Int,
        val segment: Int, val offsetMs: Long, val latitudeE7: Int,
        val longitudeE7: Int, val accuracyDm: Int,
    )

    class Link internal constructor(
        internal val authority: PeerOutingAuthority, internal val peer: String,
    ) {
        private var closed = false
        fun close() { closed = true }
        internal fun belongsTo(owner: PeerOutingAuthority) = !closed && authority === owner
    }

    private fun membership(id: String, depth: Int = 0): Boolean? {
        if (depth >= 20 || id in withdrawals) return null
        anchors[id]?.let { return it }
        val admission = admissions[id] ?: return null
        val issuer = keyId(admission.issuer)
        if ((issuer to admissionId(admission)) in revocations ||
            membership(issuer, depth + 1) != true) return null
        return admission.canDelegate
    }

    fun admit(admission: Admission): Boolean {
        val issuer = keyId(admission.issuer)
        val subject = keyId(admission.subject)
        if (subject in anchors || subject in admissions || subject in withdrawals ||
            anchors.size + admissions.size >= 20 || membership(issuer) != true ||
            (issuer to admissionId(admission)) in revocations) return false
        val body = admissionBody(admission.issuer, admission.subject, admission.canDelegate)
        if (!verify(admission.issuer, body, admission.sponsorSignature) ||
            !verify(admission.subject, acceptanceBody(body), admission.acceptanceSignature)) return false
        admissions[subject] = admission
        return true
    }

    fun challenge(peer: PublicKey): String? {
        val id = keyId(peer)
        if (id == localId || membership(localId) == null || membership(id) == null) return null
        return ByteArray(16).also(random::nextBytes).hex().also { pending[id] = it }
    }

    /** Caller binds the exchange to the authenticated transport transcript. */
    fun open(peer: PublicKey, channelBinding: String, proof: ByteArray): Link? {
        val id = keyId(peer)
        val nonce = pending.remove(id) ?: return null
        if (membership(localId) == null || membership(id) == null ||
            !binding.matches(channelBinding) ||
            !verify(peer, challengeBody(local, peer, nonce, channelBinding), proof)) return null
        return Link(this, id).also { active[id] = it }
    }

    fun withdraw(member: PublicKey, signature: ByteArray): Boolean {
        val id = keyId(member)
        if (id !in anchors && id !in admissions ||
            !verify(member, withdrawalBody(member), signature)) return false
        withdrawals.add(id)
        pending.remove(id)
        return true
    }

    /** An issuer can retire exactly its own grant. Known tombstones are sticky. */
    fun revoke(issuer: PublicKey, grantId: String, signature: ByteArray): Boolean {
        val id = keyId(issuer)
        if (!binding.matches(grantId) || id !in anchors && id !in admissions ||
            !verify(issuer, revocationBody(issuer, grantId), signature)) return false
        if ((id to grantId) in revocations) return true
        if (revocations.count { it.first == id } >= 32) {
            // Contain overflow to this issuer and the branches it authorized.
            withdrawals.add(id)
            return false
        }
        revocations.add(id to grantId)
        return true
    }

    /** For inventory as well as DATA, require current access on both ends. */
    fun allows(
        link: Link, author: PublicKey, incarnation: String, id: Int,
        carrier: List<TraceGrant>, recipient: List<TraceGrant>, archive: Boolean,
        outgoing: Boolean = false,
    ): Boolean {
        if (active[link.peer] !== link || !link.belongsTo(this) ||
            id < 1 || !token.matches(incarnation)) return false
        val writer = keyId(author)
        if (membership(writer) == null || membership(link.peer) == null || membership(localId) == null) return false
        val sender = if (outgoing) localId else link.peer
        val receiver = if (outgoing) link.peer else localId
        return permits(writer, sender, incarnation, id, carrier, if (sender == writer) READ else READ or RELAY) &&
            permits(writer, receiver, incarnation, id, recipient, if (archive) READ or ARCHIVE else READ)
    }

    fun accepts(
        link: Link, point: Point, proof: ByteArray,
        carrier: List<TraceGrant>, recipient: List<TraceGrant>, archive: Boolean,
    ): Boolean = point.segment >= 0 && point.offsetMs >= 0 &&
        point.latitudeE7 in -900000000..900000000 &&
        point.longitudeE7 in -1800000000..1800000000 && point.accuracyDm in 0..5000 &&
        allows(link, point.author, point.incarnation, point.id, carrier, recipient, archive) &&
        verify(point.author, pointBody(point), proof)

    private fun permits(
        author: String, receiver: String, incarnation: String, pointId: Int,
        chain: List<TraceGrant>, required: Int,
    ): Boolean {
        if (chain.size > 19) return false
        var issuer = author
        var low = 1
        var high = Int.MAX_VALUE
        var rights = READ or RELAY or DELEGATE or ARCHIVE
        val visited = mutableSetOf(author)
        for (grant in chain) {
            val subject = keyId(grant.subject)
            if (keyId(grant.issuer) != issuer || keyId(grant.author) != author ||
                grant.incarnation != incarnation || !visited.add(subject) ||
                membership(subject) == null ||
                issuer != author && membership(issuer) != true ||
                rights and DELEGATE == 0 || grant.rights and READ == 0 ||
                grant.rights and rights != grant.rights ||
                grant.first < low || grant.last > high || grant.first > grant.last) return false
            val proof = traceBody(grant)
            if ((issuer to digest(proof)) in revocations ||
                !verify(grant.issuer, proof, grant.signature)) return false
            issuer = subject
            low = grant.first
            high = grant.last
            rights = grant.rights
        }
        return issuer == receiver && pointId in low..high && rights and required == required
    }

    fun admissionBody(issuer: PublicKey, subject: PublicKey, delegate: Boolean) = body("admission") {
        writeUTF(keyId(issuer)); writeUTF(keyId(subject)); writeBoolean(delegate)
    }
    fun acceptanceBody(admission: ByteArray) = body("consent-relay-delegation-history-beta") {
        writeUTF(digest(admission))
    }
    fun challengeBody(receiver: PublicKey, peer: PublicKey, challenge: String, link: String) = body("encounter") {
        writeUTF(keyId(receiver)); writeUTF(keyId(peer)); writeUTF(challenge); writeUTF(link)
    }
    fun withdrawalBody(member: PublicKey) = body("withdrawal") { writeUTF(keyId(member)) }
    fun revocationBody(issuer: PublicKey, grant: String) = body("revocation") {
        writeUTF(keyId(issuer)); writeUTF(grant)
    }
    fun traceBody(g: TraceGrant) = body("trace-grant") {
        writeUTF(keyId(g.author)); writeUTF(g.incarnation)
        writeUTF(keyId(g.issuer)); writeUTF(keyId(g.subject))
        writeInt(g.first); writeInt(g.last); writeInt(g.rights)
    }
    fun pointBody(p: Point) = body("point") {
        writeUTF(keyId(p.author)); writeUTF(p.incarnation)
        writeInt(p.id); writeInt(p.segment); writeLong(p.offsetMs)
        writeInt(p.latitudeE7); writeInt(p.longitudeE7); writeInt(p.accuracyDm)
    }
    private fun admissionId(a: Admission) = digest(admissionBody(a.issuer, a.subject, a.canDelegate))

    private fun body(type: String, fields: DataOutputStream.() -> Unit): ByteArray =
        ByteArrayOutputStream().also { bytes ->
            DataOutputStream(bytes).use {
                it.writeUTF("Convoy Shared Outing v1")
                it.writeUTF(type)
                it.writeUTF(outing)
                it.fields()
            }
        }.toByteArray()

    companion object {
        const val READ = 1
        const val RELAY = 2
        const val DELEGATE = 4
        const val ARCHIVE = 8
        private val token = Regex("[0-9a-f]{32}")
        private val binding = Regex("[0-9a-f]{64}")
        private val random = SecureRandom()
        private val curve = AlgorithmParameters.getInstance("EC").apply {
            init(ECGenParameterSpec("secp256r1"))
        }.getParameterSpec(ECParameterSpec::class.java)

        fun keyId(key: PublicKey): String {
            require(key is ECPublicKey)
            val p = key.params
            require(p.curve == curve.curve && p.generator == curve.generator &&
                p.order == curve.order && p.cofactor == curve.cofactor)
            return digest(key.encoded)
        }

        fun digest(bytes: ByteArray): String = MessageDigest.getInstance("SHA-256").digest(bytes).hex()
        private fun ByteArray.hex() = joinToString("") { "%02x".format(it.toInt() and 255) }

        fun sign(key: PrivateKey, body: ByteArray): ByteArray =
            Signature.getInstance("SHA256withECDSA").run {
                initSign(key)
                update(body)
                sign()
            }

        private fun verify(key: PublicKey, body: ByteArray, signature: ByteArray): Boolean {
            if (signature.size !in 8..72) return false
            return try {
                Signature.getInstance("SHA256withECDSA").run {
                    initVerify(key)
                    update(body)
                    verify(signature)
                }
            } catch (_: java.security.GeneralSecurityException) {
                false
            }
        }
    }
}
