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
    private val expectedPeer: String? = null,
    private val route: ((Int, ByteArray) -> Unit)? = null,
) {
    private val handshake = SharedOutingHandshake(host, replica.member.publicKey, replica.member.signer,
        replica.scope, admission)
    private var cipher: SharedOutingCipher? = null
    private var peerProof = false
    private var known = false
    private var localDigest: ByteArray? = null
    private var terminal = replica.pendingWithdrawal() != null
    private var remoteTerminal = false
    private var withdrawalSent = false
    // Marks only the response to the current, successfully committed notice.
    var acknowledgingWithdrawal = false
        private set
    private var localApproved = false
    private var peerApproved = false
    private var offerSent = false
    private var bundleReceived = false
    private var incomingBundle: java.io.ByteArrayOutputStream? = null
    private var joinBundle: ByteArray? = null
    private var pendingOffer: Page? = null
    private var pendingWant: Page? = null
    private var pendingDigest: Pair<String, ByteArray>? = null
    private var peerEpoch: String? = null
    private var progress: SharedOutingProgress? = null
    private var lastOfferAuthor: String? = null
    private var sentBatch = 0
    private var lastDirect: SharedOutingFix? = null
    private var liveAvailable = false
    private var liveSequence = 0
    private var firstPeerPulse = true
    private var profileReceived = false
    private var liveSentAt: Long? = null
    var sas: String? = null
        private set
    private var authenticatedAt = 0L
    private var clockOffset = 0L
    private var sampled: SharedOutingFix? = null
    private var volatileIds = false
    var authenticated = false
        private set(value) {
            if (value && !field) {
                authenticatedAt = replica.clock.elapsedMillis()
                clockOffset = replica.clock.wallMillis() - authenticatedAt
            }
            if (!value) sampled = null
            field = value
        }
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
    // Contact-local diagnostics only. Never encoded on the wire.
    var offeredPages = 0
        private set
    var requestedPoints = 0
        private set
    var receivedPoints = 0
        private set
    var dataSent = 0
        private set
    fun direct(now: Long = replica.clock.elapsedMillis()): SharedOutingFix? = lastDirect?.takeIf {
        liveAvailable && maySync() && checkNotNull(replica.authority).canForward(peerId, peerId, replica.member.id, it.point.id) &&
            it.ageAt(now) in 0..SharedOutingFix.maxAgeMs
    }
    val idle: Boolean get() = authenticated && pendingOffer == null && pendingWant == null &&
        pendingDigest == null && incomingBundle == null
    val connectedPeer get() = if (authenticated) peerId else null
    private val peerId get() = PeerOutingAuthority.keyId(checkNotNull(cipher).peer)

    private data class Page(val author: String, val refs: List<SharedPointRef>)

    fun start() = raw(commit, handshake.commitment)

    // Evaluated only on an authenticated pulse. Never enter the journal,
    // offer pages, or retain a sample across contact changes.
    fun liveSample(segment: Int, time: Long, lat: Int, lon: Int, accuracy: Int): SharedOutingFix? {
        if (!maySync()) return null
        val now = replica.clock.elapsedMillis()
        val wall = replica.clock.wallMillis()
        val offset = wall - now
        val jump = kotlin.math.abs(offset - clockOffset) > 2_000
        clockOffset = offset
        val age = wall - time
        if (jump) {
            authenticatedAt = now
            sampled = null
            return null
        }
        if (age !in 0..SharedOutingFix.maxAgeMs || now - age <= authenticatedAt) return null
        val old = sampled
        if (old != null && time < old.point.timeMs) return null
        if (old != null && time == old.point.timeMs) {
            if (replica.maySendLive(peerId, old.historyId) &&
                old.ageAt(now) in 0..SharedOutingFix.maxAgeMs) return old
            sampled = null
            authenticatedAt = now // Require new support even if nextId advances.
            return null
        }
        sampled = replica.resolveLive(peerId, segment, time, lat, lon, accuracy, now - age, now, volatileIds)
        val fix = sampled
        if (fix == null) authenticatedAt = now
        else if (fix.point.id > SharedOutingReplica.maxPointId) volatileIds = true
        return sampled
    }

    fun receive(frame: ByteArray, sample: (() -> SharedOutingFix?)? = null): List<ByteArray> {
        check(!closed)
        acknowledgingWithdrawal = false
        require(frame.size in 2..SharedOutingWire.maxFrame + 17)
        receivedBytes += frame.size
        return try {
            when (frame[0].toInt()) {
                commit -> listOf(raw(reveal, handshake.reveal(frame.copyOfRange(1, frame.size))))
                reveal -> acceptReveal(frame.copyOfRange(1, frame.size))
                encrypted -> SharedOutingWire.read(checkNotNull(cipher).open(frame.copyOfRange(1, frame.size))) {
                    handle(readUnsignedByte(), this, sample)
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
        require(expectedPeer == null || peerId == expectedPeer)
        known = replica.scope != null && replica.scope == link.peerScope
        require(known || admission && link.peerAdmission &&
            if (host) replica.mayInvite() && link.peerScope == null
            else replica.scope == null && link.peerScope != null)
        return listOf(secure(proof) {
            blob(link.proof)
            write(SharedOutingWire.bytes(replica.incarnation, 16))
            if (known) {
                write(replica.proof(link, true))
                writeBoolean(terminal)
                if (!terminal) {
                    val digest = checkNotNull(replica.authority).digest
                    localDigest = digest
                    write(digest)
                }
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
        val contact = replica.progress(peerId, checkNotNull(peerEpoch))
        progress = contact
        val authors = replica.authors()
        if (authors.isEmpty()) return emptyList()
        val start = authors.indexOf(lastOfferAuthor ?: contact.lastFirstAuthor) + 1
        for (offset in authors.indices) {
            val author = authors[(start + offset) % authors.size]
            val after = contact.cursor[author] ?: 0
            val refs = replica.offers(author, after, peerId, SharedOutingReplica.batchSize)
            if (refs.isEmpty()) continue
            val page = Page(author, refs)
            pendingOffer = page
            offeredPages++
            if (lastOfferAuthor == null) contact.lastFirstAuthor = author
            lastOfferAuthor = author
            contact.offer(author, refs.last().id)
            val digest = SharedOutingWire.hash(packRefs(refs))
            return listOf(secure(summary) {
                writeAuthor(author); writeInt(after); writeInt(refs.last().id)
                writeByte(refs.size); write(digest)
            })
        }
        return emptyList()
    }

    // Only the two authenticated outer channels may carry an inner contact.
    fun wrap(epoch: Int, frame: ByteArray): ByteArray {
        check(route != null && maySync() && epoch > 0)
        return secure(tunnel) { writeInt(epoch); write(frame) }
    }

    // The foreground tick services the request and a single
    // pending sequence. Its full local round trip bounds transit uncertainty.
    fun presence(): List<ByteArray> {
        if (closed || !maySync()) return emptyList()
        liveSentAt = replica.clock.elapsedMillis()
        liveSequence = if (liveSequence == 0) profileRequest else liveSequence + 1
        return listOf(secure(pulse) { writeInt(liveSequence) })
    }

    private fun startSync() = (if (liveSequence == 0) presence() else emptyList()) + pump()

    private fun confirmPage() {
        val page = checkNotNull(pendingOffer)
        progress?.confirm(page.author)
        pendingOffer = null
        sentBatch = 0
    }

    fun authorityChanged(): List<ByteArray> {
        if (closed || !bundleReceived) return emptyList()
        if (replica.pendingWithdrawal() != null) {
            terminal = true
            authenticated = false
            return withdrawalFrame()
        }
        authenticated = replica.isMember() && replica.isMember(peerId)
        return bundleFrames(replica.bundle())
    }

    private fun withdrawalFrame(): List<ByteArray> {
        if (remoteTerminal || withdrawalSent || replica.authority?.membership(peerId) == null)
            return emptyList()
        val event = replica.pendingWithdrawal() ?: return emptyList()
        withdrawalSent = true
        return listOf(secure(withdrawal) { blob(event) })
    }

    /** Checks whether a changed authority invalidated an in-flight batch. */
    private fun maySync() = authenticated && replica.isMember() && replica.isMember(peerId)

    private fun handle(type: Int, input: DataInputStream, sample: (() -> SharedOutingFix?)?): List<ByteArray> = input.run {
        val link = checkNotNull(cipher)
        when (type) {
            proof -> {
                require(!peerProof && link.verifiesPeer(blob(72)))
                peerEpoch = SharedOutingWire.hex(fixed(16))
                val digest = if (known) {
                    require(MessageDigest.isEqual(replica.proof(link, false), fixed(32)))
                    remoteTerminal = readBoolean()
                    if (remoteTerminal) null else fixed(32)
                } else null
                require(available() == 0)
                peerProof = true
                if (!known) {
                    sas = link.sas
                    emptyList()
                } else if (terminal || remoteTerminal) {
                    if (terminal) withdrawalFrame() else emptyList()
                } else if (MessageDigest.isEqual(localDigest, digest)) {
                    bundleReceived = true
                    authenticated = replica.isMember() && replica.isMember(peerId)
                    val changed = !MessageDigest.isEqual(checkNotNull(replica.authority).digest, digest)
                    (if (changed) bundleFrames(replica.bundle()) else emptyList()) + startSync()
                } else bundleFrames(replica.bundle())
            }
            approved -> {
                require(peerProof && !known && !peerApproved && available() == 0)
                peerApproved = true
                makeOfferIfReady()
            }
            bundle -> {
                require(peerProof && (known || localApproved && peerApproved))
                if (terminal || remoteTerminal) {
                    fixed(available())
                    return emptyList()
                }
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
                    changes + startSync()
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
                bundleFrames(replica.bundle()) + startSync()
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
                confirmPage()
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
                requestedPoints += missing.size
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
                    points.forEach { it.writeTo(this) }
                })
            }
            data -> {
                val author = readAuthor(); val count = readUnsignedByte()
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
                receivedPoints += count
                pendingWant = null
                listOf(secure(ack) { writeByte(ram); writeByte(durable) })
            }
            ack -> {
                val ram = readUnsignedByte(); val disk = readUnsignedByte()
                require(available() == 0)
                if (!maySync()) return emptyList()
                require(sentBatch in 1..SharedOutingReplica.batchSize && ram + disk <= sentBatch)
                volatileReceipts += ram; durableReceipts += disk
                confirmPage()
                pump()
            }
            tunnel -> {
                val epoch = readInt()
                val inner = fixed(available())
                require(epoch > 0 && route != null)
                if (maySync()) route.invoke(epoch, inner)
                emptyList()
            }
            pulse -> {
                val sequence = readInt()
                require(sequence > 0 && available() == 0)
                if (!maySync()) return emptyList()
                val wantsName = firstPeerPulse && sequence == profileRequest
                firstPeerPulse = false
                val fix = if (sample == null) replica.directFix(peerId, replica.clock.elapsedMillis()) else sample()
                val now = replica.clock.elapsedMillis()
                val fresh = fix?.takeIf { it.ageAt(now) in 0..SharedOutingFix.maxAgeMs }
                listOf(secure(live) {
                    writeInt(sequence)
                    writeInt(fresh?.ageAt(now)?.toInt() ?: -1)
                    fresh?.point?.writeTo(this)
                    if (wantsName) replica.displayName?.let { blob(it.toByteArray()) }
                })
            }
            live -> {
                val sequence = readInt()
                val sourceAge = readInt().toLong()
                require(sequence in profileRequest..liveSequence && sourceAge in -1..SharedOutingFix.maxAgeMs)
                val point = if (sourceAge < 0) null else SharedOutingPoint.readFrom(this, peerId)
                val profile = sequence == profileRequest && !profileReceived
                val name = if (profile && available() != 0) blob(40) else null
                require(available() == 0)
                if (!maySync()) return emptyList()
                if (profile) {
                    // This authenticated channel determines the only author.
                    // A late first reply can identify them but never revive a fix.
                    profileReceived = true
                    replica.receivedName(peerId, name)
                }
                if (sequence != liveSequence) return emptyList()
                val requestedAt = liveSentAt ?: return emptyList()
                liveSentAt = null
                val now = replica.clock.elapsedMillis()
                val transit = now - requestedAt
                liveAvailable = point != null && transit in 0..maxLiveRoundTripMs &&
                    sourceAge + transit <= SharedOutingFix.maxAgeMs
                if (point == null || !liveAvailable) return emptyList()
                val authority = checkNotNull(replica.authority)
                val previous = lastDirect
                val samePoint = previous?.let { it.point.id == point.id && it.point.digest == point.digest } == true
                require(authority.canForward(peerId, peerId, replica.member.id, point.id) &&
                    (samePoint || SharedOutingWire.verifies(link.peer, point.body(authority.scope), point.signature)))
                val measured = now - sourceAge - transit
                if (previous == null || previous.point.id < point.id) lastDirect = SharedOutingFix(point, measured)
                else if (samePoint)
                    lastDirect = SharedOutingFix(point, minOf(measured, previous.measuredOnClock))
                emptyList()
            }
            withdrawal -> {
                val event = blob(1500)
                require(available() == 0 && !terminal && peerProof &&
                    (remoteTerminal || maySync()) && replica.acceptsWithdrawal(peerId))
                replica.receiveWithdrawal(peerId, event)
                remoteTerminal = true
                authenticated = false
                acknowledgingWithdrawal = true
                listOf(secure(withdrawalReceipt) {
                    write(SharedOutingWire.bytes(SharedOutingAuthority.ticket(event), 32))
                })
            }
            withdrawalReceipt -> {
                val event = SharedOutingWire.hex(fixed(32))
                require(available() == 0 && terminal && withdrawalSent &&
                    replica.authority?.membership(peerId) != null)
                replica.confirmWithdrawal(event)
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
        private const val live = 13
        private const val withdrawal = 14
        private const val withdrawalReceipt = 15
        private const val tunnel = 16
        // The positive sequence is an application echo, independent of AEAD
        // counters. Only this first PULSE requests an optional UTF-8 suffix on
        // its LIVE reply. +49 starts at 1 and echoes any positive value as-is.
        private const val profileRequest = 0x50010001
        private const val maxLiveRoundTripMs = 5_000L
    }
}
