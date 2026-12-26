package com.example.convoy_mesh

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

/** Serial Android worker: Keystore, SQLite and session authentication never
 * run on the UI looper. The foreground service remains the lifecycle owner. */
internal class SharedOutingBridge(context: Context, private val ownerRunning: () -> Boolean) {
    private val clock = SharedOutingClock(elapsedMillis = android.os.SystemClock::elapsedRealtime)
    private val store = SharedOutingArchive(context, clock)
    private var replica: SharedOutingReplica? = null
    private var room: SharedOutingRoom? = null
    private var flags = 0
    private var generation: String? = null
    private var contact: String? = null
    // Both operations use the same serial worker. Reserve an attempt before
    // wrapping any frame. A cancellation can only win before that point.
    private var lastInviteAttempt = 0

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "convoy_mesh/shared_outing", StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()).setMethodCallHandler { call, result ->
            try {
                result.success(handle(call))
            } catch (_: Exception) {
                // No coordinates, credential material or transport contents
                // are logged or sent back on an error path.
                result.error("SHARED_OUTING_${call.method.uppercase()}_FAILED", null, null)
            }
        }
    }

    private fun handle(call: MethodCall): Any? {
        val token = call.argument<String>("generation")
        val runContact = call.argument<String>("contact")
        when (call.method) {
            "latest" -> {
                check(generation == null)
                replica = store.latest()
                return reply()
            }
            "view" -> return view(call.text("author"))
            "start" -> {
                check(ownerRunning())
                closeLink()
                when (call.text("mode")) {
                    "resume" -> {
                        replica = store.latest()
                        check(replica?.isMember() == true || replica?.pendingWithdrawal() != null)
                    }
                    "create", "join" -> {
                        val options = call.number("flags")
                        require(options in 0..15)
                        flags = options and SharedOutingAuthority.allRights
                        replica = SharedOutingReplica(store.newMember(), options and 8 != 0, store, clock = clock)
                        if (call.text("mode") == "create") checkNotNull(replica).create(flags)
                    }
                    else -> error("Invalid outing start")
                }
                if (replica?.pendingWithdrawal() == null) {
                    replica?.displayName = call.argument<String>("displayName")
                }
                generation = checkNotNull(token)
                return reply() + ("pairOwner" to replica?.pairOwner())
            }
            "finish" -> {
                if (token != null && token == generation) {
                    generation = null
                    closeLink()
                    replica?.finish()
                }
                return reply()
            }
        }
        check(token != null && token == generation)
        val current = checkNotNull(replica)
        if (call.method == "closeLink") {
            if (runContact == contact) closeLink()
            return reply()
        }
        check(ownerRunning())
        val frames = when (call.method) {
            "open" -> {
                if (room == null) {
                    contact = checkNotNull(runContact)
                    room = SharedOutingRoom(current, call.argument<Boolean>("host") == true, flags)
                }
                check(runContact == contact)
                checkNotNull(room).open(call.number("slot"), call.argument<Boolean>("admission") == true)
            }
            "receive", "approve", "pulse", "drop", "inviteControl", "cancelInviteControl" -> {
                check(runContact == contact)
                val group = checkNotNull(room)
                if (call.method == "inviteControl" || call.method == "cancelInviteControl") {
                    val attempt = call.number("attempt")
                    check(attempt > lastInviteAttempt)
                    lastInviteAttempt = attempt
                    if (call.method == "cancelInviteControl") {
                        val peers = group.connected
                        check(current.mayInvite() && current.pendingWithdrawal() == null &&
                            group.verifiedSlots.isNotEmpty() && peers.isNotEmpty() &&
                            peers.all { it.connectedPeer?.let(current::isMember) == true })
                        return mapOf("unsent" to true)
                    }
                }
                when (call.method) {
                    "receive" -> group.receive(call.number("slot"), checkNotNull(call.argument<ByteArray>("frame"))) { session ->
                        call.argument<Number>("time")?.let {
                            session.liveSample(call.number("segment"), it.toLong(), call.number("latitude"),
                                call.number("longitude"), call.number("accuracy"))
                        }
                    }
                    "approve" -> group.approve()
                    "inviteControl" -> group.inviteControl(call.argument<String>("code"))
                    "drop" -> group.drop(call.number("slot"))
                    else -> group.pulse()
                }
            }
            "capture" -> {
                val previous = current.authorityRevision
                current.capture(call.number("segment"), checkNotNull(call.argument<Number>("time")).toLong(),
                    call.number("latitude"), call.number("longitude"), call.number("accuracy"),
                    call.argument<Number>("sourceId")?.toInt())
                room?.capture(previous != current.authorityRevision).orEmpty()
            }
            "withdraw" -> {
                current.withdraw()
                room?.changed().orEmpty()
            }
            "revoke" -> {
                current.revoke(call.text("ticket"))
                room?.changed().orEmpty()
            }
            else -> error("Unknown shared outing command")
        }
        // A Stop arriving while SQLite was working invalidates any queued
        // reply. Once committed, eligible rows remain available offline.
        check(ownerRunning())
        return reply(frames)
    }

    private fun closeLink() {
        room?.close()
        room = null
        contact = null
        lastInviteAttempt = 0
    }

    private fun reply(frames: List<SharedOutingRoom.Write> = emptyList()): Map<String, Any?> {
        val links = room?.links.orEmpty()
        val active = links.filter { it.authenticated }
        val now = clock.elapsedMillis()
        return mapOf(
            "frames" to frames.map { it.frame },
            "slots" to frames.map { it.slot },
            "scope" to replica?.scope,
            "own" to replica?.member?.id,
            "names" to replica?.participantNames,
            "displayName" to replica?.displayName,
            "hint" to replica?.discoveryHint(),
            "member" to replica?.isMember(),
            "withdrawalPending" to (replica?.pendingWithdrawal() != null),
            "withdrawalReceipt" to (frames.singleOrNull()?.receipt == true),
            "invite" to replica?.mayInvite(),
            "inviteSignal" to room?.takeInviteSignal(),
            "sas" to room?.sas,
            "connected" to active.isNotEmpty(),
            "idle" to active.all { it.idle },
            "peer" to active.firstOrNull()?.connectedPeer,
            "peers" to active.mapNotNull { it.connectedPeer },
            "verifiedSlots" to room?.verifiedSlots.orEmpty(),
            "relayOwnerNext" to room?.relayOwnerNext,
            "innerAgeMs" to room?.innerAgeMs(now),
            "directs" to active.mapNotNull { it.direct(now) }.map { fix ->
                val point = fix.point
                mapOf("author" to point.author, "id" to point.id,
                    "latitude" to point.latE7, "longitude" to point.lonE7,
                    "accuracy" to point.accuracyDm, "ageMs" to fix.ageAt(now))
            },
            "authors" to replica?.viewRevisions(),
            "authorityRevision" to replica?.authorityRevision,
            "members" to replica?.authority?.memberIds()?.size,
            "revocable" to replica?.issuedForRevocation(),
            "stored" to replica?.stored,
            "verified" to replica?.verified,
            "offers" to links.sumOf { it.offeredPages },
            "requested" to links.sumOf { it.requestedPoints },
            "received" to links.sumOf { it.receivedPoints },
            "sent" to links.sumOf { it.dataSent },
            "volatileAck" to links.sumOf { it.volatileReceipts },
            "durableAck" to links.sumOf { it.durableReceipts },
        )
    }

    private fun view(author: String): LongArray {
        var previous: SharedOutingPoint? = null
        val points = replica?.visible(author)?.toList().orEmpty()
        return LongArray(points.size * 3).also { wire ->
            points.forEachIndexed { index, point ->
                val before = previous
                val adjacent = before != null && before.incarnation == point.incarnation &&
                    before.segment == point.segment && before.id + 1 == point.id &&
                    point.timeMs - before.timeMs in 1..30000 &&
                    kotlin.math.abs(point.lonE7.toLong() - before.lonE7) <= 1800000000
                wire[index * 3] = point.latE7.toLong()
                wire[index * 3 + 1] = point.lonE7.toLong()
                wire[index * 3 + 2] = if (adjacent) 1 else 0
                previous = point
            }
        }
    }

    private fun MethodCall.text(name: String) = checkNotNull(argument<String>(name))
    private fun MethodCall.number(name: String) = checkNotNull(argument<Number>(name)).toInt()
}
