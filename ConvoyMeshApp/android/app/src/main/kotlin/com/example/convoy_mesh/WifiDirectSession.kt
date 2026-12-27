package com.example.convoy_mesh

/** Main-looper scope shared by Android callbacks and deferred Flutter events. */
internal class WifiDirectSession(val id: String, val shared: Boolean = false) {
    var isActive = true
        private set

    private val addressToPeer = linkedMapOf<String, String>()
    private val peerToAddress = linkedMapOf<String, String>()
    private val declaredNames = mutableMapOf<String, String>()
    private val groupCodes = linkedMapOf<String, String>()
    private val pendingNames = linkedMapOf<String, String>()
    private var txtReceived = 0
    private var domainMatched = 0
    private var mapped = 0
    private var sharedOwner: Boolean? = null
    private var recheckedHint = false
    var wasGroupFormed = false
    var nameDiscoveryAllowed = false
    var nameRequestRegistered = false
    var peerSnapshotRevision = 0
    var connectionInfoRevision = 0
    var transportRevision = 0
        private set
    var nameDiscoveryRevision = 0
        private set
    var requestedName: String? = null
    var expectedCode: String? = null
    var hostCode: String? = null
    var advertisedCode: String? = null

    // A cached group broadcast can predate our advertisement or consented dial.
    fun expectSharedGroup(owner: Boolean) {
        if (!shared || !isActive) return
        connectionInfoRevision++
        sharedOwner = owner
    }

    fun acceptsGroup(owner: Boolean) = isActive && (!shared || sharedOwner == owner)

    fun beginNameDiscovery(clearNames: Boolean = true) {
        recheckedHint = false
        nameDiscoveryRevision++
        peerSnapshotRevision++
        nameDiscoveryAllowed = true
        txtReceived = 0
        domainMatched = 0
        mapped = 0
        pendingNames.clear()
        if (clearNames) {
            declaredNames.clear()
            groupCodes.clear()
        }
    }

    enum class NameMapping(val wireName: String) {
        MAPPED("mapped"),
        UNCHANGED("unchanged"),
        WAITING_PEER("waiting_peer"),
        LABEL_ABSENT("label_absent"),
        INVALID_LABEL("invalid_label"),
    }

    fun receiveDeclaredName(address: String, name: String?): Boolean =
        mapDeclaredName(address, name) == NameMapping.MAPPED

    fun mapDeclaredName(address: String, name: String?): NameMapping {
        if (!isActive || !nameDiscoveryAllowed || address.isBlank()) return NameMapping.INVALID_LABEL
        if (name == null) return NameMapping.LABEL_ABSENT
        val clean = cleanDeclaredName(name) ?: return NameMapping.INVALID_LABEL
        if (address !in addressToPeer) {
            if (pendingNames.size < 32 || address in pendingNames) pendingNames[address] = clean
            return NameMapping.WAITING_PEER
        }
        return if (declaredNames.put(address, clean) != clean) NameMapping.MAPPED else NameMapping.UNCHANGED
    }

    fun countTxt(domainMatches: Boolean, mapping: NameMapping?): Map<String, Any?>? {
        txtReceived++
        if (domainMatches) domainMatched++
        if (mapping == NameMapping.MAPPED || mapping == NameMapping.UNCHANGED) mapped++
        // Bound exported diagnostics even if a nearby device floods TXT responses.
        if (txtReceived > 32) return null
        return mapOf(
            "txt_received" to txtReceived,
            "domain_matched" to domainMatched,
            "peer_mapped" to mapped,
            "mapping" to (mapping?.wireName ?: "other_domain"),
        )
    }

    fun declaredNameForAddress(address: String): String? = declaredNames[address]

    fun groupCodeForAddress(address: String): String? = groupCodes[address]

    fun receiveGroupCode(address: String, rawCode: String?): Boolean {
        if (!isActive || !nameDiscoveryAllowed || address.isBlank()) return false
        val code = cleanCode(rawCode) ?: return groupCodes.remove(address) != null
        if (address !in groupCodes && groupCodes.size >= 32) return false
        return groupCodes.put(address, code) != code
    }

    // A TXT record may arrive before Android includes the device in requestPeers.
    // Allow one extra snapshot on a repeated match, never a generic scan or dial.
    fun recheckMissingPeer(address: String): Boolean {
        if (!shared || !isActive || !nameDiscoveryAllowed || recheckedHint ||
            expectedCode == null || groupCodes[address] != expectedCode || address in addressToPeer
        ) return false
        recheckedHint = true
        return true
    }

    fun cleanCode(code: String?): String? = if (shared) cleanSharedCode(code) else cleanGroupCode(code)

    companion object {
        private val sharedCode = Regex("(?:[0-9a-f]{16}|inv-[0-9]{2})")

        fun cleanSharedCode(code: String?): String? = code?.takeIf(sharedCode::matches)

        fun cleanGroupCode(code: String?): String? =
            code?.takeIf { it.length == 2 && it.all { digit -> digit in '0'..'9' } }

        fun cleanDeclaredName(value: String?): String? {
            // Keep the Convoy limit of ten code points, with a narrower radio
            // alphabet that excludes control characters and address syntax.
            if (value == null || value.length > 64) return null
            val trimmed = value.trim()
            if (trimmed.startsWith("DIRECT-", ignoreCase = true) ||
                Regex("(?i)^(?:[0-9a-f]{2}-){5}[0-9a-f]{2}$").matches(trimmed)
            ) return null
            val clean = StringBuilder()
            val codePoints = trimmed.codePoints().iterator()
            var length = 0
            while (codePoints.hasNext()) {
                val cp = codePoints.nextInt()
                if (!Character.isLetterOrDigit(cp) && cp != 32 && cp != 45 && cp != 39) return null
                if (++length <= 10) clean.appendCodePoint(cp)
            }
            return clean.toString().trim().takeIf { it.isNotEmpty() }
        }
    }

    fun peerForAddress(address: String): String? {
        if (!isActive || address.isBlank()) return null
        return addressToPeer.getOrPut(address) {
            val id = "peer-${(addressToPeer.size + 1).toString().padStart(2, '0')}"
            peerToAddress[id] = address
            if (nameDiscoveryAllowed) pendingNames.remove(address)?.let { declaredNames[address] = it }
            id
        }
    }

    fun addressForPeer(peerId: String): String? = peerToAddress[peerId]

    fun resetTransport() {
        transportRevision++
        connectionInfoRevision++
        beginNameDiscovery()
        sharedOwner = null
        wasGroupFormed = false
        nameDiscoveryAllowed = false
        nameRequestRegistered = false
        requestedName = null
        expectedCode = null
        hostCode = null
        advertisedCode = null
    }

    fun invalidate() {
        isActive = false
        resetTransport()
        addressToPeer.clear()
        peerToAddress.clear()
    }

    fun post(enqueue: (Runnable) -> Boolean, action: () -> Unit) {
        if (!isActive) return
        enqueue(Runnable {
            if (isActive) action()
        })
    }
}

/** Exactly one completion from Android, including when a callback misses its deadline. */
internal class WifiDirectActionReply(private val complete: (String, Int?) -> Unit) {
    private var finished = false

    fun finish(outcome: String, code: Int? = null) {
        if (finished) return
        finished = true
        complete(outcome, code)
    }
}

/** Passive per-radio observation on the main looper. No references to peers. */
internal class P9RadioObserver(
    private val now: () -> Long,
    private val emit: (Map<String, Any>) -> Unit,
) {
    private var serial = 0
    private val origin = now()
    private var budgetAt = origin
    private var remaining = 128

    fun start(stage: String) = Call(stage, ++serial, now()).also { it.note("call") }
    fun note(stage: String, outcome: String) = Call(stage, 0, now()).note(outcome)

    inner class Call(private val stage: String, private val id: Int, private val at: Long) {
        private var done = false
        private var expired = false

        fun timeout() {
            if (done || expired) return
            expired = true
            note("timed_out")
        }

        fun finish(result: String, value: Int = -1) {
            if (done) return
            done = true
            if (expired) note("late")
            note(result, value)
        }

        fun note(result: String, value: Int = -1) {
            val t = now()
            if (t - budgetAt >= 15000L) {
                budgetAt = t
                remaining = 128
            }
            if (remaining == 0) return
            remaining--
            try {
                emit(mapOf("type" to "p9_observation", "stage" to stage,
                    "outcome" to if (remaining == 0) "truncated" else result,
                    "value" to value.coerceIn(-1, 255), "call" to id,
                    "native_ms" to t - origin, "duration_ms" to t - at))
            } catch (_: RuntimeException) {
                // A missing event sink must never block radio or cleanup.
            }
        }
    }
}
