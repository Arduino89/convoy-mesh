package com.example.convoy_mesh

import android.content.ContentValues
import android.content.Context
import android.database.DatabaseUtils
import android.database.sqlite.SQLiteDatabase
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import com.example.convoy_mesh.SharedOutingWire.blob
import com.example.convoy_mesh.SharedOutingWire.fixed
import java.io.File
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.spec.ECGenParameterSpec
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey

internal class SharedOutingArchive(context: Context, private val clock: SharedOutingClock) : SharedOutingStore {
    private val file = File(context.noBackupFilesDir, "shared-outing-v1.db")
    private val keyStore by lazy { KeyStore.getInstance("AndroidKeyStore").apply { load(null) } }
    private val encryptionKey by lazy {
        val alias = "convoy-shared-outing-archive-v1"
        keyStore.getKey(alias, null) as? SecretKey ?: run {
            check(!file.exists())
            KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
                init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setKeySize(256).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
                generateKey()
            }
        }
    }
    private val db by lazy {
        SQLiteDatabase.openOrCreateDatabase(file, null).apply {
            execSQL("PRAGMA synchronous=FULL")
            execSQL("CREATE TABLE IF NOT EXISTS outings (scope TEXT PRIMARY KEY, entry BLOB NOT NULL)")
            execSQL("""CREATE TABLE IF NOT EXISTS points (
                scope TEXT NOT NULL, author TEXT NOT NULL, point INTEGER NOT NULL, digest TEXT NOT NULL,
                entry BLOB NOT NULL, PRIMARY KEY(scope, author, point, digest)) WITHOUT ROWID""")
        }
    }

    fun newMember(): SharedOutingAuthority.MemberKeys {
        val alias = "convoy-shared-member-" + SharedOutingWire.hex(SharedOutingWire.random(16))
        val pair = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore").run {
            initialize(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN)
                .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                .setDigests(KeyProperties.DIGEST_SHA256).build())
            generateKeyPair()
        }
        // Keystore aliases are local metadata, never exported via the channel.
        currentAlias = alias
        return SharedOutingAuthority.MemberKeys(pair.public, pair.private)
    }

    private var currentAlias: String? = null

    override fun commit(state: SharedOutingState?, points: List<SharedOutingPoint>, scope: String) {
        val key = encryptionKey
        require(points.size <= SharedOutingReplica.batchSize)
        db.beginTransaction()
        try {
            if (state != null) {
                val entry = encodeState(state, checkNotNull(currentAlias))
                val row = DatabaseUtils.longForQuery(db,
                    "SELECT COALESCE(MAX(rowid), 0) FROM outings WHERE scope=?", arrayOf(scope))
                val values = ContentValues().apply {
                    put("entry", OutingArchiveEnvelope.seal(key, context(scope), entry))
                }
                if (row == 0L) {
                    check(DatabaseUtils.longForQuery(db, "SELECT count(*) FROM outings", null) < 20)
                    values.put("scope", scope)
                    db.insertOrThrow("outings", null, values)
                } else {
                    // latest() orders by rowid. Re-entering an older group updates
                    // its existing row, so advance it with the admitted state.
                    if (state.active) {
                        val last = DatabaseUtils.longForQuery(db, "SELECT MAX(rowid) FROM outings", null)
                        if (row < last) values.put("rowid", last + 1)
                    }
                    check(db.update("outings", values, "scope=?", arrayOf(scope)) == 1)
                }
            }
            for (point in points) {
                val rowBinding = context(scope, point.author, point.id, point.digest)
                val entry = OutingArchiveEnvelope.seal(key, rowBinding,
                    SharedOutingWire.pack { point.writeTo(this) })
                val inserted = db.insertWithOnConflict("points", null, ContentValues().apply {
                    put("scope", scope); put("author", point.author); put("point", point.id)
                    put("digest", point.digest); put("entry", entry)
                }, SQLiteDatabase.CONFLICT_IGNORE)
                if (inserted == -1L) {
                    db.rawQuery("SELECT entry FROM points WHERE scope=? AND author=? AND point=? AND digest=?",
                        arrayOf(scope, point.author, point.id.toString(), point.digest)).use { existing ->
                        check(existing.moveToFirst())
                        val prior = SharedOutingWire.read(
                            OutingArchiveEnvelope.open(key, rowBinding, existing.getBlob(0)), SharedOutingPoint.maxEncoded
                        ) { SharedOutingPoint.readFrom(this, point.author) }
                        check(prior.digest == point.digest && prior.id == point.id)
                    }
                }
            }
            db.setTransactionSuccessful()
        } finally { db.endTransaction() }
    }

    fun latest(): SharedOutingReplica? {
        if (!file.exists()) return null
        val key = encryptionKey
        return db.rawQuery("SELECT scope, entry FROM outings ORDER BY rowid DESC LIMIT 1", null).use { row ->
            if (!row.moveToFirst()) return null
            val scope = row.getString(0)
            val (state, alias) = decodeState(scope, OutingArchiveEnvelope.open(key, context(scope), row.getBlob(1)))
            val signer = checkNotNull(keyStore.getKey(alias, null) as? PrivateKey)
            val identity = checkNotNull(keyStore.getCertificate(alias)?.publicKey)
            currentAlias = alias
            val member = SharedOutingAuthority.MemberKeys(identity, signer)
            db.rawQuery("SELECT author,point,digest,entry FROM points WHERE scope=? ORDER BY author,point", arrayOf(scope)).use { rows ->
                val entries = sequence {
                    var count = 0
                    while (rows.moveToNext()) {
                        check(++count <= SharedOutingReplica.maxPointsPerAuthor * SharedOutingAuthority.maxMembers * 2)
                        val author = rows.getString(0); val id = rows.getInt(1); val digest = rows.getString(2)
                        val clear = OutingArchiveEnvelope.open(key, context(scope, author, id, digest), rows.getBlob(3))
                        val point = SharedOutingWire.read(clear, SharedOutingPoint.maxEncoded) {
                            SharedOutingPoint.readFrom(this, author)
                        }
                        check(point.id == id && point.digest == digest)
                        yield(point)
                    }
                }
                SharedOutingReplica(member, state.archive, this, state, entries.asIterable(), clock)
            }
        }
    }

    private fun context(scope: String, author: String? = null, id: Int = 0, digest: String? = null) =
        SharedOutingWire.pack {
            writeUTF("Convoy shared outing archive v1")
            write(SharedOutingWire.bytes(scope, 16))
            writeBoolean(author != null)
            if (author != null) {
                write(SharedOutingWire.bytes(author, 32)); writeInt(id)
                write(SharedOutingWire.bytes(checkNotNull(digest), 32))
            }
        }

    private fun encodeState(state: SharedOutingState, alias: String) = SharedOutingWire.pack {
        writeUTF(alias); write(state.secret); writeBoolean(state.archive); writeBoolean(state.active)
        writeInt(state.reserved); writeByte(state.issued.size)
        state.issued.sorted().forEach { write(SharedOutingWire.bytes(it, 32)) }
        writeInt(state.authority.size); write(state.authority); writeBoolean(state.withdrawalDelivered)
        if (state.pendingOffers.isNotEmpty()) {
            require(state.pendingOffers.size <= 32)
            writeByte(state.pendingOffers.size)
            state.pendingOffers.forEach { require(it.size in 1..512); writeShort(it.size); write(it) }
        }
    }

    private fun decodeState(scope: String, data: ByteArray): Pair<SharedOutingState, String> =
        SharedOutingWire.read(data, SharedOutingAuthority.maxBundle + 2048 + 32 * 514) {
            val alias = readUTF()
            require(alias.matches(Regex("convoy-shared-member-[0-9a-f]{32}")))
            val secret = fixed(32)
            val archive = readBoolean(); val active = readBoolean(); val reserved = readInt()
            val count = readUnsignedByte(); require(count <= 32)
            val issued = List(count) { SharedOutingWire.hex(fixed(32)) }.toSet()
            val size = readInt(); require(size in 1..SharedOutingAuthority.maxBundle)
            val authority = fixed(size)
            val delivered = if (available() == 0) false else readBoolean()
            val pending = if (available() == 0) emptyList() else {
                val n = readUnsignedByte()
                require(n in 1..issued.size)
                List(n) {
                    val length = readUnsignedShort()
                    require(length in 1..512)
                    fixed(length).also { require(SharedOutingAuthority.ticket(it) in issued) }
                }
            }
            SharedOutingState(scope, secret, authority, issued, reserved, archive, active, delivered, pending) to alias
        }
}
