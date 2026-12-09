package com.example.convoy_mesh

import com.example.convoy_mesh.SharedOutingWire.blob
import com.example.convoy_mesh.SharedOutingWire.fixed
import java.io.DataInputStream
import java.io.DataOutputStream
import java.security.MessageDigest

/** One bounded duplex contact. A socket callback is serialized by the caller.
 * Authority is exchanged before inventory. No link owns the replica or GPS. */
internal class SharedOutingLink(
    private val replica: SharedOutingReplica,
    private val host: Boolean,
    private val admission: Boolean,
    private val flags: Int,
) {
    private val handshake = SharedOutingHandshake(host, replica.member.publicKey, replica.member.signer,
        replica.scope, admission)
    private var cipher: SharedOutingCipher? = null
    private var peerProof = false
    private var known = false
    private var localDigest: ByteArray? = null
    private var localApproved = false
    private var peerApproved = false
    private var offerSent = false
    private var bundleReceived = false
    private var incomingBundle: java.io.ByteArrayOutputStream? = null
    private var joinBundle: ByteArray? = null
    private var pendingOffer: Page? = null
    private var pendingWant: Page? = null
    private var pendingDigest: Pair<String, ByteArray>? = null
    private val cursor = mutableMapOf<String, Int>()
    private var sentBatch = 0
    private var lastDirect: SharedOutingPoint? = null
    var sas: String? = null
        private set
    var authenticated = false
        private set
    var closed = false
        private set
    var sentBytes = 0L
        private set
    var receivedBytes = 0L
        private set
    var durableReceipts = 0
        private set
    var volatileReceipts = 0
        private set
    var dataSent = 0
        private set
    val direct: SharedOutingPoint? get() = lastDirect?.takeIf {
        maySync() && checkNotNull(replica.authority).permits(it.author, replica.member.id, it.id) &&
            System.currentTimeMillis() - it.timeMs in -5000..30000
    }
    val idle: Boolean get() = authenticated && pendingOffer == null && pendingWant == null &&
        pendingDigest == null && incomingBundle == null
    private val peerId get() = PeerOutingAuthority.keyId(checkNotNull(cipher).peer)

    private data class Page(val author: String, val refs: List<SharedPointRef>)

    fun start() = raw(commit, handshake.commitment)

    fun receive(frame: ByteArray): List<ByteArray> {
        check(!closed)
        require(frame.size in 2..SharedOutingWire.maxFrame + 17)
        receivedBytes += frame.size
        return try {
            when (frame[0].toInt()) {
                commit -> listOf(raw(reveal, handshake.reveal(frame.copyOfRange(1, frame.size))))
                reveal -> acceptReveal(frame.copyOfRange(1, frame.size))
                encrypted -> SharedOutingWire.read(checkNotNull(cipher).open(frame.copyOfRange(1, frame.size))) {
                    handle(readUnsignedByte(), this)
                }
                else -> error("Invalid outing frame")
            }
        } catch (failure: Exception) {
            close()
            throw failure
        }
    }

    private fun acceptReveal(bytes: ByteArray): List<ByteArray> {
        check(cipher == null)
        val link = handshake.finish(bytes)
        cipher = link
        known = replica.scope != null && replica.scope == link.peerScope
        require(known || admission && link.peerAdmission &&
            if (host) replica.mayInvite() && link.peerScope == null
            else replica.scope == null && link.peerScope != null)
        return listOf(secure(proof) {
            blob(link.proof)
            if (known) {
                val digest = checkNotNull(replica.authority).digest
                localDigest = digest
                write(replica.proof(link, true)); write(digest)
            }
        })
    }

    fun approve(): List<ByteArray> {
        check(!closed && sas != null && !localApproved)
        localApproved = true
        return listOf(secure(approved)) + makeOfferIfReady()
    }

    private fun makeOfferIfReady(): List<ByteArray> {
        if (known || !host || offerSent || !localApproved || !peerApproved) return emptyList()
        val (offer, secret) = replica.makeOffer(checkNotNull(cipher).peer)
        offerSent = true
        sas = null
        return try {
            bundleFrames(replica.bundle()) + secure(invitation) {
                write(secret); blob(offer)
            }
        } finally { secret.fill(0) }
    }

    /** Push queued work only upon a useful change, receipt or link event. */
    fun pump(): List<ByteArray> {
        if (closed || !authenticated || !replica.isMember() || !replica.isMember(peerId) ||
            pendingOffer != null) return emptyList()
        for (author in replica.authors()) {
            val after = cursor[author] ?: 0
            val refs = replica.offers(author, after, peerId, SharedOutingReplica.batchSize)
            if (refs.isEmpty()) continue
            val page = Page(author, refs)
            pendingOffer = page
            val digest = SharedOutingWire.hash(packRefs(refs))
            return listOf(secure(summary) {
                writeAuthor(author); writeInt(after); writeInt(refs.last().id)
                writeByte(refs.size); write(digest)
            })
        }
        return emptyList()
    }

    fun presence(): List<ByteArray> = if (!closed && authenticated &&
        replica.isMember() && replica.isMember(peerId)) listOf(secure(pulse)) else emptyList()

    fun authorityChanged(): List<ByteArray> {
        if (closed || !bundleReceived) return emptyList()
        authenticated = replica.isMember() && replica.isMember(peerId)
        return bundleFrames(replica.bundle())
    }

    /** Checks whether a changed authority invalidated an in-flight batch. */
    private fun maySync() = authenticated && replica.isMember() && replica.isMember(peerId)

    private fun handle(type: Int, input: DataInputStream): List<ByteArray> = input.run {
        val link = checkNotNull(cipher)
        when (type) {
            proof -> {
                require(!peerProof && link.verifiesPeer(blob(72)))
                val digest = if (known) {
                    require(MessageDigest.isEqual(replica.proof(link, false), fixed(32)))
                    fixed(32)
                } else null
                require(available() == 0)
                peerProof = true
                if (!known) {
                    sas = link.sas
                    emptyList()
                } else if (MessageDigest.isEqual(localDigest, digest)) {
                    bundleReceived = true
                    authenticated = replica.isMember() && replica.isMember(peerId)
                    val changed = !MessageDigest.isEqual(checkNotNull(replica.authority).digest, digest)
                    (if (changed) bundleFrames(replica.bundle()) else emptyList()) + pump()
                } else bundleFrames(replica.bundle())
            }
            approved -> {
                require(peerProof && !known && !peerApproved && available() == 0)
                peerApproved = true
                makeOfferIfReady()
            }
            bundle -> {
                require(peerProof && (known || localApproved && peerApproved))
                val last = readBoolean()
                val remaining = fixed(available())
                require(remaining.isNotEmpty())
                val collector = incomingBundle ?: java.io.ByteArrayOutputStream().also { incomingBundle = it }
                require(collector.size() + remaining.size <= SharedOutingAuthority.maxBundle)
                collector.write(remaining)
                if (!last) return emptyList()
                incomingBundle = null
                val authority = collector.toByteArray()
                if (replica.scope == null) {
                    require(joinBundle == null)
                    joinBundle = authority
                    emptyList()
                } else {
                    val previousRevision = replica.revision
                    replica.merge(authority)
                    bundleReceived = true
                    authenticated = replica.isMember() && replica.isMember(peerId)
                    if (!authenticated) {
                        pendingWant = null; pendingOffer = null; pendingDigest = null
                        return emptyList()
                    }
                    val changes = if (previousRevision != replica.revision) bundleFrames(replica.bundle())
                        else emptyList()
                    changes + pump()
                }
            }
            invitation -> {
                require(!host && !known && localApproved && peerApproved && replica.scope == null)
                val secret = fixed(32); val offer = blob(1500)
                require(available() == 0)
                try {
                    replica.join(checkNotNull(link.peerScope), checkNotNull(joinBundle), link.peer, offer, secret, flags)
                } finally { secret.fill(0) }
                joinBundle = null; sas = null
                bundleReceived = true
                authenticated = replica.isMember() && replica.isMember(peerId)
                bundleFrames(replica.bundle()) + pump()
            }
            summary -> {
                val author = readAuthor()
                val after = readInt(); val through = readInt(); val count = readUnsignedByte(); val digest = fixed(32)
                require(count in 1..SharedOutingReplica.batchSize && after >= 0 && through > after &&
                    through <= SharedOutingReplica.maxPointId && available() == 0)
                if (!maySync()) return emptyList()
                require(pendingWant == null && pendingDigest == null)
                val local = replica.offers(author, after, replica.member.id, count + 1).takeWhile { it.id <= through }
                if (local.size == count && MessageDigest.isEqual(digest, SharedOutingWire.hash(packRefs(local)))) {
                    listOf(secure(unchanged))
                } else {
                    pendingDigest = author to digest
                    listOf(secure(listRequest))
                }
            }
            unchanged -> {
                require(available() == 0)
                if (!maySync()) return emptyList()
                val page = checkNotNull(pendingOffer)
                cursor[page.author] = page.refs.last().id
                pendingOffer = null
                pump()
            }
            listRequest -> {
                require(available() == 0)
                if (!maySync()) return emptyList()
                val page = checkNotNull(pendingOffer)
                require(page.refs.all { checkNotNull(replica.authority).canForward(page.author, replica.member.id, peerId, it.id) })
                listOf(secure(inventory) { writeAuthor(page.author); write(packRefs(page.refs)) })
            }
            inventory -> {
                val author = readAuthor()
                val refs = readRefs()
                require(available() == 0)
                if (!maySync()) return emptyList()
                val expected = checkNotNull(pendingDigest)
                require(author == expected.first && MessageDigest.isEqual(expected.second, SharedOutingWire.hash(packRefs(refs))))
                pendingDigest = null
                val missing = replica.missing(author, refs, peerId)
                if (missing.isEmpty()) return listOf(secure(unchanged))
                pendingWant = Page(author, missing)
                listOf(secure(want) { writeAuthor(author); write(packRefs(missing)) })
            }
            want -> {
                val author = readAuthor()
                val refs = readRefs()
                require(available() == 0)
                if (!maySync()) return emptyList()
                val page = checkNotNull(pendingOffer)
                require(author == page.author && page.refs.containsAll(refs) && sentBatch == 0)
                val points = replica.requested(author, refs, peerId)
                dataSent += points.size
                sentBatch = points.size
                listOf(secure(data) {
                    writeAuthor(author); writeByte(points.size)
                    val recent = replica.lastLocal
                    val live = recent?.takeIf { author == replica.member.id &&
                        System.currentTimeMillis() - it.timeMs in 0..30000 &&
                        points.any { point -> point.id == it.id && point.digest == it.digest } }
                    writeInt(live?.id ?: 0)
                    points.forEach { it.writeTo(this) }
                })
            }
            data -> {
                val author = readAuthor(); val count = readUnsignedByte(); val directId = readInt()
                require(count in 1..SharedOutingReplica.batchSize)
                if (!maySync()) {
                    fixed(available())
                    return emptyList()
                }
                val requested = checkNotNull(pendingWant)
                require(requested.author == author && requested.refs.size == count)
                val points = List(count) { SharedOutingPoint.readFrom(this, author) }
                require(points.map { SharedPointRef(it.id, it.digest) } == requested.refs && available() == 0)
                val (ram, durable) = replica.receive(author, points, peerId)
                if (author == peerId && directId > 0) {
                    val point = points.singleOrNull { it.id == directId }
                    if (point != null && (lastDirect?.id ?: 0) < directId) lastDirect = point
                }
                pendingWant = null
                listOf(secure(ack) { writeByte(ram); writeByte(durable) })
            }
            ack -> {
                val ram = readUnsignedByte(); val disk = readUnsignedByte()
                require(available() == 0)
                if (!maySync()) return emptyList()
                require(sentBatch in 1..SharedOutingReplica.batchSize && ram + disk <= sentBatch)
                val page = checkNotNull(pendingOffer)
                volatileReceipts += ram; durableReceipts += disk
                cursor[page.author] = page.refs.last().id
                pendingOffer = null; sentBatch = 0
                pump()
            }
            pulse -> {
                require(available() == 0)
                emptyList()
            }
            else -> error("Unknown outing frame")
        }
    }

    private fun bundleFrames(bytes: ByteArray) = buildList {
        var offset = 0
        while (offset < bytes.size) {
            val end = minOf(offset + 12000, bytes.size)
            add(secure(bundle) { writeBoolean(end == bytes.size); write(bytes, offset, end - offset) })
            offset = end
        }
    }

    private fun packRefs(refs: List<SharedPointRef>) = SharedOutingWire.pack {
        writeByte(refs.size)
        refs.forEach { writeInt(it.id); write(SharedOutingWire.bytes(it.digest, 32)) }
    }

    private fun DataInputStream.readRefs(): List<SharedPointRef> {
        val count = readUnsignedByte()
        require(count in 1..SharedOutingReplica.batchSize)
        return List(count) { SharedPointRef(readInt(), SharedOutingWire.hex(fixed(32))) }.also {
            require(it.all { ref -> ref.id in 1..SharedOutingReplica.maxPointId } && it.toSet().size == count)
        }
    }

    private fun DataOutputStream.writeAuthor(author: String) = write(SharedOutingWire.bytes(author, 32))
    private fun DataInputStream.readAuthor() = SharedOutingWire.hex(fixed(32))
    private fun secure(type: Int, payload: DataOutputStream.() -> Unit = {}) =
        raw(encrypted, checkNotNull(cipher).seal(SharedOutingWire.pack { writeByte(type); payload() }))
    private fun raw(type: Int, payload: ByteArray) = (byteArrayOf(type.toByte()) + payload).also { sentBytes += it.size }

    fun close() {
        closed = true; authenticated = false; sas = null
        cipher?.close()
        pendingOffer = null; pendingWant = null; pendingDigest = null; incomingBundle = null; joinBundle = null
    }

    companion object {
        private const val commit = 1
        private const val reveal = 2
        private const val encrypted = 3
        private const val proof = 1
        private const val approved = 2
        private const val bundle = 3
        private const val invitation = 4
        private const val summary = 5
        private const val unchanged = 6
        private const val listRequest = 7
        private const val inventory = 8
        private const val want = 9
        private const val data = 10
        private const val ack = 11
        private const val pulse = 12
    }
}
