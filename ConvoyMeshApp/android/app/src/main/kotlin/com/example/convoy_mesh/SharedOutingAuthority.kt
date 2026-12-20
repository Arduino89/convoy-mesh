package com.example.convoy_mesh

import com.example.convoy_mesh.SharedOutingWire.blob
import com.example.convoy_mesh.SharedOutingWire.fixed
import java.security.PrivateKey
import java.security.PublicKey

/** Replicated, append-only authority. The genesis pins an outing identity. On a
 * join that identity is accepted only through the co-verified SAS transcript. */
internal class SharedOutingAuthority private constructor(
    val genesis: ByteArray,
    val scope: String,
    private val first: PublicKey,
) {
    private val root = PeerOutingAuthority.keyId(first)
    private val genesisId = SharedOutingWire.hex(SharedOutingWire.hash(genesisBody(genesis)))
    private val events = linkedMapOf<String, Event>()
    private var keys = mapOf(root to first)
    private var admissions = emptyMap<String, Admission>()
    private var policies = emptyMap<String, Int>()
    private var withdrawn = emptyMap<String, Set<String>>()
    private var revoked = emptySet<Pair<String, String>>()
    private var floors = emptyMap<Triple<String, String, String>, Int>()
    private var memberships = mapOf(root to Membership(genesisId, true))

    data class MemberKeys(val publicKey: PublicKey, val signer: PrivateKey) {
        val id = PeerOutingAuthority.keyId(publicKey)
    }
    data class Membership(val ticket: String, val sponsor: Boolean)
    private data class Admission(val id: String, val issuer: String, val parent: String, val subject: PublicKey, val sponsor: Boolean)
    private data class Event(val unsigned: ByteArray, val proof: ByteArray, val acceptance: ByteArray) {
        val id = SharedOutingWire.hex(SharedOutingWire.hash(unsigned))
        fun encode() = SharedOutingWire.pack { blob(unsigned); blob(proof); blob(acceptance) }
    }

    fun membership(id: String): Membership? = memberships[id]
    fun memberIds(): Set<String> = memberships.keys
    fun observerKey(id: String): PublicKey? = keys[id]?.takeIf { id in memberships }
    fun rights(id: String): Int = policies[id] ?: 0
    fun permits(author: String, recipient: String, id: Int, durable: Boolean = false): Boolean {
        if (recipient !in memberships || author !in memberships || id < 1) return false
        if (author == recipient) return !durable || rights(author) and archive != 0
        val policy = rights(author)
        if (policy and relay == 0 || durable && policy and archive == 0) return false
        if (policy and history != 0) return true
        val target = memberships.getValue(recipient).ticket
        return id >= (floors[Triple(author, recipient, target)] ?: return false)
    }
    fun canForward(author: String, carrier: String, recipient: String, id: Int) =
        permits(author, carrier, id) && permits(author, recipient, id)

    private val canonicalBundle by lazy {
        SharedOutingWire.pack {
            blob(genesis)
            writeShort(events.size)
            events.toSortedMap().values.forEach { blob(it.encode()) }
        }
    }
    fun bundle(): ByteArray = canonicalBundle.copyOf()
    val digest: ByteArray get() = SharedOutingWire.hash(canonicalBundle)

    fun merge(bundle: ByteArray): SharedOutingAuthority {
        val decoded = decodeBundle(bundle)
        require(decoded.first.contentEquals(genesis))
        if (decoded.second.all { it.id in events }) return this
        val draft = SharedOutingAuthority(genesis, scope, first)
        draft.events.putAll(events)
        for (event in decoded.second) {
            if (event.id !in draft.events) {
                require(draft.events.size < maxEvents)
                draft.events[event.id] = event
            }
        }
        draft.rebuild(events.keys)
        return draft
    }

    fun with(encoded: ByteArray): SharedOutingAuthority = merge(SharedOutingWire.pack {
        blob(genesis); writeShort(1); blob(encoded)
    })

    fun hasRoom() = keys.size < maxMembers

    // Only local, previously committed offers for this exact sponsorship path.
    fun reusableSubject(encoded: ByteArray, sponsor: String): String? {
        val event = decodeEvent(encoded)
        if (event.id in events || event.acceptance.isNotEmpty()) return null
        val grant = decodeAdmission(event)
        val subject = PeerOutingAuthority.keyId(grant.subject)
        if (grant.issuer != sponsor || membership(sponsor)?.ticket != grant.parent ||
            !grant.sponsor || subject in memberships || subject in withdrawn) return null
        return subject
    }

    fun offer(sponsor: MemberKeys, subject: PublicKey, delegate: Boolean): ByteArray {
        val parent = membership(sponsor.id) ?: error("Outing sponsor absent")
        require(parent.sponsor && PeerOutingAuthority.keyId(subject) !in memberships)
        require(keys.size < maxMembers || PeerOutingAuthority.keyId(subject) in keys)
        require(PeerOutingAuthority.keyId(subject) !in withdrawn)
        return make(sponsor, grant) {
            write(SharedOutingWire.bytes(parent.ticket, 32))
            write(subject.encoded); writeBoolean(delegate)
            write(SharedOutingWire.random(8))
        }.encode()
    }

    /** The caller first checks the SAS and binds the sponsor key to that link. */
    fun acceptOffer(offer: ByteArray, sponsor: PublicKey, local: MemberKeys): ByteArray {
        val event = decodeEvent(offer)
        require(event.acceptance.isEmpty())
        val item = decodeAdmission(event)
        require(item.issuer == PeerOutingAuthority.keyId(sponsor) &&
            PeerOutingAuthority.keyId(item.subject) == local.id && membership(local.id) == null)
        val origin = membership(item.issuer)
        require(origin?.sponsor == true && origin.ticket == item.parent &&
            SharedOutingWire.verifies(sponsor, event.unsigned, event.proof))
        return event.copy(acceptance = SharedOutingWire.sign(local.signer, acceptance(event))).encode()
    }

    fun consent(member: MemberKeys, flags: Int): ByteArray {
        require(member.id in memberships && flags and allRights == flags)
        // A single signed policy per outing and author. Change by explicit
        // withdrawal, or a fresh outing. Conflicting consents deny access.
        return make(member, consent) { writeByte(flags) }.encode()
    }

    fun historyGrants(member: MemberKeys, firstUnrecorded: Int): List<ByteArray> {
        if (rights(member.id) and (relay or history) != relay || member.id !in memberships) return emptyList()
        require(firstUnrecorded > 0)
        return memberships.entries.mapNotNull { (recipient, target) ->
            if (recipient == member.id || Triple(member.id, recipient, target.ticket) in floors) null
            else make(member, floor) {
                write(SharedOutingWire.bytes(recipient, 32)); write(SharedOutingWire.bytes(target.ticket, 32))
                writeInt(firstUnrecorded)
            }.encode()
        }
    }

    fun withdraw(member: MemberKeys, issued: Set<String>): ByteArray {
        require(member.id in memberships && issued.size <= 32)
        return make(member, withdrawal) {
            writeByte(issued.size)
            issued.sorted().forEach { write(SharedOutingWire.bytes(it, 32)) }
        }.encode()
    }

    fun withdrawalFor(author: String): ByteArray? = events.values.firstOrNull {
        withdrawalIssuer(it) == author
    }?.encode()

    fun withWithdrawal(encoded: ByteArray, author: String): SharedOutingAuthority {
        require(withdrawalIssuer(decodeEvent(encoded)) == author && author in keys)
        return with(encoded)
    }

    private fun withdrawalIssuer(event: Event): String? =
        if (event.unsigned[17].toInt() != withdrawal) null else fields(event) { _, issuer ->
            fixed(available())
            issuer
        }

    fun revocableBy(issuer: String): Map<String, String> = admissions.values.asSequence()
        .filter { it.issuer == issuer && (issuer to it.id) !in revoked }
        .associate { it.id to PeerOutingAuthority.keyId(it.subject).take(8) }

    fun revoke(member: MemberKeys, ticket: String): ByteArray {
        require(admissions[ticket]?.issuer == member.id)
        return make(member, revocation) { write(SharedOutingWire.bytes(ticket, 32)) }.encode()
    }

    private fun make(member: MemberKeys, kind: Int, content: java.io.DataOutputStream.() -> Unit): Event {
        val unsigned = SharedOutingWire.pack {
            writeByte(8); write(SharedOutingWire.bytes(scope, 16)); writeByte(kind)
            write(SharedOutingWire.bytes(member.id, 32)); content()
        }
        return Event(unsigned, SharedOutingWire.sign(member.signer, unsigned), byteArrayOf())
    }

    private fun decodeAdmission(event: Event): Admission = fields(event) { type, issuer ->
        require(type == grant)
        val parent = SharedOutingWire.hex(fixed(32))
        val subject = SharedOutingWire.key(fixed(SharedOutingWire.keyBytes))
        val delegate = readBoolean()
        fixed(8)
        Admission(event.id, issuer, parent, subject, delegate)
    }

    private fun <T> fields(event: Event, decode: java.io.DataInputStream.(Int, String) -> T): T =
        SharedOutingWire.read(event.unsigned, 1200) {
            require(readUnsignedByte() == 8 && SharedOutingWire.hex(fixed(16)) == scope)
            val type = readUnsignedByte()
            val issuer = SharedOutingWire.hex(fixed(32))
            decode(type, issuer)
        }

    private fun rebuild(alreadyVerified: Set<String>) {
        val candidates = events.values.filter { it.unsigned[17].toInt() == grant }
            .associateByTo(linkedMapOf()) { it.id }
        val issuers = mutableMapOf(root to first)
        val valid = mutableMapOf<String, Admission>()
        var progress = true
        // Structural membership first, independent of delivery order and
        // withdrawals received later. The parent digest pins the exact path.
        while (candidates.isNotEmpty() && progress) {
            progress = false
            val iterator = candidates.iterator()
            while (iterator.hasNext()) {
                val (_, event) = iterator.next()
                val item = decodeAdmission(event)
                val parent = valid[item.parent]
                if (parent == null && item.parent != genesisId) continue
                if (parent == null) require(item.issuer == root)
                else require(parent.sponsor && PeerOutingAuthority.keyId(parent.subject) == item.issuer)
                val subject = PeerOutingAuthority.keyId(item.subject)
                require(subject != root && subject != item.issuer)
                if (event.id !in alreadyVerified) {
                    require(SharedOutingWire.verifies(issuers.getValue(item.issuer), event.unsigned, event.proof))
                    require(SharedOutingWire.verifies(item.subject, acceptance(event), event.acceptance))
                }
                require(issuers.size < maxMembers || subject in issuers)
                issuers[subject] = item.subject
                valid[item.id] = item
                iterator.remove()
                progress = true
            }
        }
        require(candidates.isEmpty())
        val deny = mutableMapOf<String, Set<String>>()
        val blocks = mutableSetOf<Pair<String, String>>()
        val choices = mutableMapOf<String, Int>()
        val lower = mutableMapOf<Triple<String, String, String>, Int>()
        for (event in events.values) {
            if (event.id in valid) continue
            fields(event) { type, issuer ->
                require(event.acceptance.isEmpty())
                val key = issuers[issuer] ?: error("Unknown outing signer")
                if (event.id !in alreadyVerified) require(SharedOutingWire.verifies(key, event.unsigned, event.proof))
                when (type) {
                    consent -> {
                        val selected = readUnsignedByte()
                        require(selected and allRights == selected)
                        // Equivocation cannot expand an author's rights.
                        choices[issuer] = choices[issuer]?.and(selected) ?: selected
                    }
                    revocation -> {
                        val ticket = SharedOutingWire.hex(fixed(32))
                        require(valid[ticket]?.issuer == issuer)
                        blocks.add(issuer to ticket)
                    }
                    withdrawal -> {
                        val count = readUnsignedByte()
                        require(count <= 32)
                        val retain = List(count) { SharedOutingWire.hex(fixed(32)) }.toSet()
                        require(retain.size == count)
                        deny[issuer] = deny[issuer]?.intersect(retain) ?: retain
                    }
                    floor -> {
                        val recipient = SharedOutingWire.hex(fixed(32))
                        val target = SharedOutingWire.hex(fixed(32))
                        require(if (target == genesisId) recipient == root
                            else valid[target]?.let { PeerOutingAuthority.keyId(it.subject) } == recipient)
                        val value = readInt()
                        require(value >= 1)
                        val index = Triple(issuer, recipient, target)
                        lower[index] = maxOf(lower[index] ?: 1, value)
                    }
                    else -> error("Unknown outing authority event")
                }
            }
        }
        val reachable = mutableSetOf(genesisId)
        var changed = true
        while (changed) {
            changed = false
            for ((id, item) in valid) {
                if (item.parent in reachable && (item.issuer to id) !in blocks &&
                    deny[item.issuer]?.contains(id) != false && reachable.add(id)) changed = true
            }
        }
        val live = mutableMapOf<String, Membership>()
        if (root !in deny) live[root] = Membership(genesisId, true)
        for (ticket in reachable.sorted()) {
            val item = valid[ticket] ?: continue
            val subject = PeerOutingAuthority.keyId(item.subject)
            if (subject in deny) continue
            // Same deterministic admission choice on every replica. A
            // separately valid delegated path retains sponsorship rights.
            if (subject !in live || item.sponsor && live[subject]?.sponsor == false) {
                live[subject] = Membership(ticket, item.sponsor)
            }
        }
        keys = issuers; admissions = valid; policies = choices
        withdrawn = deny; revoked = blocks; floors = lower; memberships = live
    }

    companion object {
        const val relay = 1
        const val archive = 2
        const val history = 4
        const val allRights = relay or archive or history
        const val maxMembers = 20
        private const val maxEvents = 512
        const val maxBundle = 192 * 1024
        private const val grant = 1
        private const val consent = 2
        private const val withdrawal = 3
        private const val revocation = 4
        private const val floor = 5

        fun create(member: MemberKeys): SharedOutingAuthority {
            val body = SharedOutingWire.pack {
                writeByte(8); write(SharedOutingWire.random(16)); write(member.publicKey.encoded)
            }
            return fromGenesis(SharedOutingWire.pack {
                blob(body); blob(SharedOutingWire.sign(member.signer, body))
            })
        }
        fun restore(bundle: ByteArray, expectedScope: String): SharedOutingAuthority {
            val (genesis, _) = decodeBundle(bundle)
            val root = fromGenesis(genesis)
            require(root.scope == expectedScope)
            return root.merge(bundle)
        }
        fun ticket(encoded: ByteArray): String = decodeEvent(encoded).id
        private fun acceptance(event: Event) = SharedOutingWire.pack {
            writeUTF("Convoy shared outing admission acceptance v1"); blob(event.unsigned)
        }
        private fun genesisBody(genesis: ByteArray): ByteArray = SharedOutingWire.read(genesis, 220) {
            val body = blob(108); blob(72); body
        }
        private fun fromGenesis(genesis: ByteArray): SharedOutingAuthority = SharedOutingWire.read(genesis, 220) {
            val body = blob(108)
            val signature = blob(72)
            val root = SharedOutingWire.read(body, 108) {
                require(readUnsignedByte() == 8); fixed(16)
                SharedOutingWire.key(fixed(SharedOutingWire.keyBytes))
            }
            require(SharedOutingWire.verifies(root, body, signature))
            val scope = SharedOutingWire.hex(SharedOutingWire.hash(body).copyOf(16))
            SharedOutingAuthority(genesis, scope, root)
        }
        private fun decodeEvent(encoded: ByteArray): Event = SharedOutingWire.read(encoded, 1500) {
            val unsigned = blob(1200)
            require(unsigned.size >= 50)
            Event(unsigned, blob(72), blob(72))
        }
        private fun decodeBundle(bytes: ByteArray): Pair<ByteArray, List<Event>> = SharedOutingWire.read(bytes, maxBundle) {
            val genesis = blob(220)
            val size = readUnsignedShort()
            require(size <= maxEvents)
            genesis to List(size) { decodeEvent(blob(1500)) }
        }
    }
}
