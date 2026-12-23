package com.example.convoy_mesh

import com.example.convoy_mesh.SharedOutingWire.blob
import com.example.convoy_mesh.SharedOutingWire.fixed
import java.io.DataInputStream
import java.io.DataOutputStream
import java.util.TreeMap

internal data class SharedOutingPoint(
    val author: String,
    val incarnation: String,
    val id: Int,
    val segment: Int,
    val timeMs: Long,
    val latE7: Int,
    val lonE7: Int,
    val accuracyDm: Int,
    val signature: ByteArray = byteArrayOf(),
) {
    init {
        require(id > 0 && segment > 0 && timeMs > 0)
        require(latE7 in -900_000_000..900_000_000 && lonE7 in -1_800_000_000..1_800_000_000)
        require(accuracyDm in 0..65535)
    }
    val digest by lazy { SharedOutingWire.hex(SharedOutingWire.hash(SharedOutingWire.pack { writeFields() })) }
    private fun DataOutputStream.writeFields() {
        write(SharedOutingWire.bytes(incarnation, 16))
        writeInt(id); writeInt(segment); writeLong(timeMs)
        writeInt(latE7); writeInt(lonE7); writeShort(accuracyDm)
    }
    fun body(scope: String) = SharedOutingWire.pack {
        writeUTF("Convoy shared outing point v1"); write(SharedOutingWire.bytes(scope, 16))
        write(SharedOutingWire.bytes(author, 32)); writeFields()
    }
    fun writeTo(output: DataOutputStream) = output.run { writeFields(); blob(signature) }

    companion object {
        const val maxEncoded = 116
        fun readFrom(input: DataInputStream, author: String) = input.run {
            SharedOutingPoint(author, SharedOutingWire.hex(fixed(16)), readInt(), readInt(), readLong(),
                readInt(), readInt(), readUnsignedShort(), blob(72))
        }
    }
}

/** Storage saves an optional authority update and all durable points atomically.
 * The encrypted Android implementation and the test store share this commit boundary. */
internal interface SharedOutingStore {
    fun commit(state: SharedOutingState?, points: List<SharedOutingPoint>, scope: String)
}

internal data class SharedOutingState(
    val scope: String,
    val secret: ByteArray,
    val authority: ByteArray,
    val issued: Set<String>,
    val reserved: Int,
    val archive: Boolean,
    val active: Boolean = true,
    val withdrawalDelivered: Boolean = false,
    val pendingOffers: List<ByteArray> = emptyList(),
)

internal data class SharedPointRef(val id: Int, val digest: String)

internal class SharedOutingClock(
    val wallMillis: () -> Long = System::currentTimeMillis,
    val elapsedMillis: () -> Long = { System.nanoTime() / 1_000_000 },
)

internal data class SharedOutingFix(val point: SharedOutingPoint, val measuredOnClock: Long,
    // Sender-local only. A volatile wire ID must never satisfy a history floor.
    val historyId: Int = point.id,
) {
    fun ageAt(now: Long) = now - measuredOnClock
    companion object { const val maxAgeMs = 30_000L }
}

/** Confirmed progress belongs to the receiver's current process, not its identity alone. */
internal class SharedOutingProgress(val epoch: String, val authorityRevision: Long) {
    val cursor = mutableMapOf<String, Int>()
    var lastFirstAuthor: String? = null
    private var offeredAuthor: String? = null
    private var offeredThrough = 0

    fun offer(author: String, through: Int) {
        offeredAuthor = author
        offeredThrough = through
    }
    fun confirm(author: String) {
        check(author == offeredAuthor)
        cursor[author] = offeredThrough
        offeredAuthor = null
    }
    fun invalidate(author: String, id: Int) {
        val after = id - 1
        cursor[author]?.let { if (it > after) cursor[author] = after }
        if (offeredAuthor == author) offeredThrough = minOf(offeredThrough, after)
    }
}

internal class SharedOutingReplica(
    val member: SharedOutingAuthority.MemberKeys,
    val archive: Boolean,
    private val store: SharedOutingStore,
    restored: SharedOutingState? = null,
    restoredPoints: Iterable<SharedOutingPoint> = emptyList(),
    val clock: SharedOutingClock = SharedOutingClock(),
) {
    var authority = restored?.let { SharedOutingAuthority.restore(it.authority, it.scope) }
        private set
    var scope: String? = restored?.scope
        private set
    private var secret: ByteArray? = restored?.secret?.copyOf()
    private var issued = restored?.issued ?: emptySet()
    private var pendingOffers = restored?.pendingOffers.orEmpty()
    private var reserved = restored?.reserved ?: 0
    private var nextId = reserved + 1
    private var lastSourceId: Int? = null
    val incarnation = SharedOutingWire.hex(SharedOutingWire.random(16))
    private var active = restored?.active ?: true
    private var withdrawalDelivered = restored?.withdrawalDelivered ?: false
    // Display labels belong to this outing in RAM. They are never authority,
    // a point attribute, an archive field or input to radio discovery.
    private val labels = mutableMapOf<String, String>()
    val participantNames: Map<String, String> get() = labels.toMap()
    var displayName: String? = null
        set(value) { field = value?.trim()?.takeIf(::validLabel) }

    private fun validLabel(value: String) = value.length in 1..20 &&
        value.codePointCount(0, value.length) <= 10 && value.trim() == value &&
        value.none { it.isISOControl() || it in '\u2028'..'\u202e' ||
            it in '\u2066'..'\u2069' || it in "\u061c\u200e\u200f\ufffd" }

    fun receivedName(peer: String, raw: ByteArray?) {
        require(peer != member.id && isMember() && isMember(peer))
        val name = raw?.toString(Charsets.UTF_8)
        if (name != null && validLabel(name) && name.toByteArray().contentEquals(raw)) {
            labels[peer] = name
        } else labels.remove(peer)
    }

    private fun forgetNames() {
        displayName = null
        labels.clear()
    }
    // Separate signed identities outside the DATA/WANT range. Neither
    // history adjacency nor the durable id reservation advances for live.
    private var liveId = maxPointId
    fun maySendLive(recipient: String, historyId: Int) =
        isMember() && isMember(recipient) &&
            checkNotNull(authority).canForward(member.id, member.id, recipient, historyId)

    fun resolveLive(recipient: String, segment: Int, timeMs: Long, lat: Int, lon: Int,
                    accuracy: Int, measured: Long, now: Long, volatileIds: Boolean): SharedOutingFix? {
        val current = authority ?: return null
        if (accuracy !in 0..500) return null
        // Identify the observation BEFORE filtering by authority. A missing
        // or denied historical fix must never fall through to nextId.
        val vertex = if (timeMs <= lastCapturedTime) {
            val fix = directFix(recipient, now) ?: return null
            val p = fix.point
            if (p.timeMs != timeMs || p.latE7 != lat || p.lonE7 != lon || p.accuracyDm != accuracy) return null
            if (!volatileIds) return fix
            fix
        } else null
        val historyId = vertex?.historyId ?: nextId
        if (!maySendLive(recipient, historyId)) return null
        val point = SharedOutingPoint(member.id, incarnation, ++liveId, segment, timeMs, lat, lon, accuracy)
        return SharedOutingFix(point.copy(signature = SharedOutingWire.sign(member.signer,
            point.body(current.scope))), minOf(measured, vertex?.measuredOnClock ?: measured), historyId)
    }
    private var lastCapturedTime = 0L
    private var lastLocalFix: SharedOutingFix? = null
    private var lastClockOffset: Long? = null
    private val contacts = linkedMapOf<String, SharedOutingProgress>()

    fun progress(peer: String, epoch: String): SharedOutingProgress {
        require(isMember() && isMember(peer))
        contacts[peer]?.takeIf { it.epoch == epoch && it.authorityRevision == authorityRevision }?.let { return it }
        val fresh = SharedOutingProgress(epoch, authorityRevision)
        contacts.keys.retainAll(checkNotNull(authority).memberIds())
        contacts[peer] = fresh
        return fresh
    }

    fun directFix(recipient: String, now: Long): SharedOutingFix? = lastLocalFix?.takeIf {
        it.ageAt(now) in 0..SharedOutingFix.maxAgeMs && maySendLive(recipient, it.point.id)
    }
    private data class Slot(val variants: MutableMap<String, SharedOutingPoint>, val durable: MutableSet<String>)
    private val records = sortedMapOf<String, TreeMap<Int, Slot>>()
    var revision = 0L
        private set
    var authorityRevision = 0L
        private set
    private val authorRevisions = mutableMapOf<String, Long>()
    var stored = 0
        private set
    var verified = 0
        private set

    init {
        // Rows were authenticated before insertion and authenticated at rest.
        // Visibility is always evaluated against the current signed authority.
        for (point in restoredPoints) insert(point, true)
    }

    private fun save(
        authority: SharedOutingAuthority,
        secret: ByteArray = checkNotNull(this.secret),
        issued: Set<String> = this.issued,
        reserved: Int = this.reserved,
        active: Boolean = this.active,
        withdrawalDelivered: Boolean = this.withdrawalDelivered,
        offers: List<ByteArray> = pendingOffers,
    ) {
        // Drop the retry copy when accepted or invalidated. Never drop issued tickets.
        val pending = if (authority === this.authority) offers else offers.filter {
            authority.reusableSubject(it, member.id) != null
        }
        val state = SharedOutingState(authority.scope, secret.copyOf(), authority.bundle(), issued, reserved,
            archive, active, withdrawalDelivered, pending)
        store.commit(state, emptyList(), state.scope)
        val changed = this.authority == null || !state.authority.contentEquals(this.authority?.bundle())
        pendingOffers = pending
        this.authority = authority
        this.scope = state.scope
        this.secret?.fill(0)
        this.secret = state.secret.copyOf()
        this.issued = issued; this.reserved = reserved; this.active = active
        this.withdrawalDelivered = withdrawalDelivered
        if (!isMember()) forgetNames()
        else labels.keys.retainAll(authority.memberIds())
        if (changed) {
            visibilityEpoch = ++revision
            authorityRevision++
        }
    }

    fun create(flags: Int) {
        check(authority == null)
        val initial = SharedOutingAuthority.create(member)
        save(initial.with(initial.consent(member, flags)), SharedOutingWire.random(32))
    }
    fun isMember(id: String = member.id) = active && authority?.membership(id) != null
    // Both restored replicas can pick complementary initial roles offline.
    // Never use an incomplete, withdrawn or larger roster to elect an owner.
    fun pairOwner(): Boolean? {
        if (!isMember()) return null
        val peer = authority?.memberIds()?.singleOrNull { it != member.id } ?: return null
        return member.id < peer
    }
    fun mayInvite() = isMember() && authority?.membership(member.id)?.sponsor == true &&
        authority?.hasRoom() == true && issued.size < 32
    fun discoveryHint(): String? = secret?.takeIf { isMember() || pendingWithdrawal() != null }?.let {
        SharedOutingWire.hex(SharedOutingWire.hmac(it, "Convoy shared outing discovery v1".encodeToByteArray()).copyOf(8))
    }
    fun proof(cipher: SharedOutingCipher, outgoing: Boolean) = cipher.groupProof(checkNotNull(secret), outgoing)
    fun bundle() = checkNotNull(authority).bundle()

    fun makeOffer(subject: java.security.PublicKey): Pair<ByteArray, ByteArray> {
        val current = checkNotNull(authority)
        check(isMember() && current.membership(member.id)?.sponsor == true)
        val target = PeerOutingAuthority.keyId(subject)
        pendingOffers.firstOrNull { current.reusableSubject(it, member.id) == target }?.let {
            check(SharedOutingAuthority.ticket(it) in issued)
            return it.copyOf() to checkNotNull(secret).copyOf()
        }
        require(mayInvite())
        val offer = current.offer(member, subject, delegate = true)
        val retained = issued + SharedOutingAuthority.ticket(offer)
        require(retained.size <= 32)
        // Retain the sponsorship before any bytes cross the socket, even if
        // the connection drops before we learn the subject's acceptance.
        save(current, issued = retained, offers = pendingOffers + listOf(offer.copyOf()))
        return offer to checkNotNull(secret).copyOf()
    }

    fun join(expected: String, bundle: ByteArray, sponsor: java.security.PublicKey, offer: ByteArray,
             secret: ByteArray, flags: Int) {
        check(scope == null)
        require(secret.size == 32)
        val base = SharedOutingAuthority.restore(bundle, expected)
        val admitted = base.with(base.acceptOffer(offer, sponsor, member))
        require(admitted.membership(member.id) != null)
        save(admitted.with(admitted.consent(member, flags)), secret)
    }

    fun merge(bundle: ByteArray) {
        val current = checkNotNull(authority)
        val merged = current.merge(bundle)
        val expanded = withFloors(merged)
        if (!expanded.bundle().contentEquals(current.bundle())) save(expanded)
    }

    fun withdraw() {
        check(isMember())
        val current = checkNotNull(authority)
        save(current.with(current.withdraw(member, issued)))
    }
    fun pendingWithdrawal(): ByteArray? =
        if (withdrawalDelivered || isMember()) null else authority?.withdrawalFor(member.id)

    fun acceptsWithdrawal(author: String): Boolean {
        val current = authority ?: return false
        return isMember() && (current.membership(author) != null || current.withdrawalFor(author) != null)
    }

    fun receiveWithdrawal(author: String, encoded: ByteArray) {
        require(acceptsWithdrawal(author))
        val current = checkNotNull(authority)
        val updated = current.withWithdrawal(encoded, author)
        if (updated !== current) save(updated)
    }

    fun confirmWithdrawal(eventId: String) {
        val event = checkNotNull(pendingWithdrawal())
        require(SharedOutingAuthority.ticket(event) == eventId)
        save(checkNotNull(authority), withdrawalDelivered = true)
    }

    fun revoke(ticket: String) {
        check(isMember())
        val current = checkNotNull(authority)
        save(current.with(current.revoke(member, ticket)))
    }
    fun finish() {
        forgetNames()
        val current = authority ?: return
        if (active) save(current, active = false)
        val iterator = records.values.iterator()
        while (iterator.hasNext()) {
            val author = iterator.next()
            author.values.forEach { slot -> slot.variants.keys.retainAll(slot.durable) }
            author.values.removeAll { it.variants.isEmpty() }
            if (author.isEmpty()) iterator.remove()
        }
        lastLocalFix = null
        contacts.clear()
        visibilityEpoch = ++revision
    }

    private fun withFloors(current: SharedOutingAuthority): SharedOutingAuthority =
        current.historyGrants(member, nextId).fold(current) { value, event -> value.with(event) }

    fun capture(segment: Int, timeMs: Long, latE7: Int, lonE7: Int, accuracyDm: Int,
                sourceId: Int? = null): Boolean {
        if (!isMember()) return false
        val elapsed = clock.elapsedMillis()
        val wall = clock.wallMillis()
        val offset = wall - elapsed
        val sourceAge = wall - timeMs
        val continuous = lastClockOffset?.let { kotlin.math.abs(offset - it) <= 2_000 } ?: true
        lastClockOffset = offset
        val previous = lastSourceId
        val sourceGap = if (previous != null && sourceId != null) {
            require(sourceId > previous && sourceId <= maxPointId)
            sourceId - previous - 1
        } else 0
        val id = nextId + sourceGap
        if ((records[member.id]?.size ?: 0) >= maxPointsPerAuthor || id > maxPointId) return false
        val current = checkNotNull(authority)
        val expanded = withFloors(current)
        // Allocate ids in blocks. A process restart leaves an honest gap and
        // never reuses ids from volatile points or unacknowledged sends.
        if (id > reserved || expanded !== current) {
            save(expanded, reserved = maxOf(reserved, id + 31))
        }
        val point = SharedOutingPoint(member.id, incarnation, id, segment, timeMs, latE7, lonE7, accuracyDm)
        val signed = point.copy(signature = SharedOutingWire.sign(member.signer, point.body(current.scope)))
        val durable = current.permits(member.id, member.id, id, durable = true)
        if (durable) store.commit(null, listOf(signed), current.scope)
        insert(signed, durable)
        lastCapturedTime = timeMs
        lastLocalFix = if (continuous && sourceAge in 0..SharedOutingFix.maxAgeMs)
            SharedOutingFix(signed, elapsed - sourceAge) else null
        lastSourceId = sourceId
        nextId = id + 1
        authorRevisions[member.id] = ++revision
        return true
    }

    fun visible(): Sequence<SharedOutingPoint> = records.keys.asSequence().flatMap(::visible)

    fun visible(author: String): Sequence<SharedOutingPoint> {
        val current = authority ?: return emptySequence()
        val rows = records[author] ?: return emptySequence()
        return rows.values.asSequence().mapNotNull { slot ->
            slot.variants.values.singleOrNull()?.takeIf {
                current.permits(it.author, member.id, it.id, durable = !active)
            }
        }
    }

    fun viewRevisions(): Map<String, Long> =
        records.keys.associateWith { maxOf(visibilityEpoch, authorRevisions[it] ?: 0) }

    private var visibilityEpoch = 0L

    fun issuedForRevocation(): Map<String, String> = authority?.revocableBy(member.id).orEmpty()

    /** Sorted, exact inventories avoid re-verifying or sending unchanged data. */
    fun authors() = records.keys.toList()
    fun offers(author: String, after: Int, recipient: String, limit: Int): List<SharedPointRef> {
        val current = authority ?: return emptyList()
        if (!isMember() || !isMember(recipient)) return emptyList()
        val entries = records[author]?.tailMap(after, false)?.entries ?: return emptyList()
        return entries.asSequence().filter { current.canForward(author, member.id, recipient, it.key) }
            .flatMap { (id, slot) -> slot.variants.keys.sorted().asSequence().map { SharedPointRef(id, it) } }
            .take(limit).toList().let { refs ->
                // Keep both variants of a disputed id on one page.
                if (refs.size == limit && refs[limit - 2].id != refs.last().id &&
                    records[author]?.get(refs.last().id)?.variants?.size == 2) refs.dropLast(1) else refs
            }
    }

    fun missing(author: String, refs: List<SharedPointRef>, carrier: String): List<SharedPointRef> {
        val current = checkNotNull(authority)
        if (!isMember() || !isMember(carrier)) return emptyList()
        return refs.filter { ref ->
            val slot = records[author]?.get(ref.id)
            current.canForward(author, carrier, member.id, ref.id) &&
                (slot == null || slot.variants.size < 2 && ref.digest !in slot.variants)
        }
    }

    fun requested(author: String, refs: List<SharedPointRef>, recipient: String): List<SharedOutingPoint> {
        val current = checkNotNull(authority)
        require(isMember() && isMember(recipient))
        return refs.map { ref ->
            require(current.canForward(author, member.id, recipient, ref.id))
            checkNotNull(records[author]?.get(ref.id)?.variants?.get(ref.digest))
        }
    }

    /** The caller matches DATA against its pending WANT before calling this.
     * Bad input, saturation and database rollback never produce a receipt. */
    fun receive(author: String, batch: List<SharedOutingPoint>, carrier: String): Pair<Int, Int> {
        val current = checkNotNull(authority)
        require(isMember() && isMember(carrier) && batch.size in 1..batchSize)
        // Missing historical self points may be repaired by an admitted carrier.
        val key = checkNotNull(current.observerKey(author))
        val authorRows = records[author]
        val new = mutableListOf<SharedOutingPoint>()
        val pending = mutableMapOf<Int, MutableSet<String>>()
        var existingVolatile = 0
        var existingDurable = 0
        for (point in batch) {
            require(point.author == author && point.id <= maxPointId &&
                current.canForward(author, carrier, member.id, point.id))
            val currentSlot = authorRows?.get(point.id)
            val added = pending.getOrPut(point.id) { currentSlot?.variants?.keys?.toMutableSet() ?: mutableSetOf() }
            if (point.digest in added) {
                if (point.digest in currentSlot?.durable.orEmpty()) existingDurable++ else existingVolatile++
                continue
            }
            if (added.size >= 2) continue
            require(SharedOutingWire.verifies(key, point.body(current.scope), point.signature))
            verified++
            added.add(point.digest)
            new.add(point)
        }
        require((authorRows?.size ?: 0) + pending.keys.count { authorRows?.containsKey(it) != true } <= maxPointsPerAuthor)
        val durable = new.filter {
            (archive || author == member.id) && current.permits(author, member.id, it.id, durable = true)
        }
        if (durable.isNotEmpty()) store.commit(null, durable, current.scope)
        val durableRefs = durable.mapTo(hashSetOf()) { it.id to it.digest }
        new.forEach { insert(it, (it.id to it.digest) in durableRefs) }
        if (new.isNotEmpty()) authorRevisions[author] = ++revision
        return (existingVolatile + new.size - durable.size) to (existingDurable + durable.size)
    }

    private fun insert(point: SharedOutingPoint, durable: Boolean) {
        val slot = records.getOrPut(point.author) { TreeMap() }.getOrPut(point.id) { Slot(linkedMapOf(), mutableSetOf()) }
        slot.variants[point.digest] = point
        contacts.values.forEach { it.invalidate(point.author, point.id) }
        if (durable && slot.durable.add(point.digest)) stored++
    }

    companion object {
        const val maxPointsPerAuthor = 6000
        const val maxPointId = 1_000_000
        const val batchSize = 32
    }
}
