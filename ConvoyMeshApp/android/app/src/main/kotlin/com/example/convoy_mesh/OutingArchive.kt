package com.example.convoy_mesh

import android.content.ContentValues
import android.content.Context
import android.database.DatabaseUtils
import android.database.sqlite.SQLiteDatabase
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Encrypted local-only journal. The SQLite rows commit before reporting success. */
internal class OutingArchive(context: Context) {
    private val file = File(context.noBackupFilesDir, "outing-v1.db")
    private val keyStore by lazy { KeyStore.getInstance("AndroidKeyStore").apply { load(null) } }
    private val key by lazy {
        val alias = "convoy-outing-archive-v1"
        val existing = keyStore.getKey(alias, null) as? SecretKey
        existing ?: run {
            check(!file.exists()) // Key loss must not silently overwrite an archive.
            KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
                init(KeyGenParameterSpec.Builder(
                    alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
                ).setKeySize(256)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .build())
                generateKey()
            }
        }
    }

    private val db by lazy {
        SQLiteDatabase.openOrCreateDatabase(file, null).apply {
            execSQL("PRAGMA synchronous=FULL")
            execSQL("CREATE TABLE IF NOT EXISTS outings (id INTEGER PRIMARY KEY, entry BLOB NOT NULL)")
            execSQL("""CREATE TABLE IF NOT EXISTS entries (
                scope INTEGER NOT NULL, seq INTEGER NOT NULL, entry BLOB NOT NULL,
                UNIQUE(scope, seq))""")
        }
    }

    private inline fun <T> transaction(action: () -> T): T {
        db.beginTransaction()
        try {
            val result = action()
            db.setTransactionSuccessful()
            return result
        } finally {
            db.endTransaction()
        }
    }

    private fun begin(payload: ByteArray): Long {
        require(payload.size in 1..256)
        val secret = key
        return transaction {
            val scope = 1 + DatabaseUtils.longForQuery(db, "SELECT coalesce(max(id), 0) FROM outings", null)
            check(scope <= 20)
            db.insertOrThrow("outings", null, ContentValues().apply {
                put("id", scope)
                put("entry", OutingArchiveEnvelope.seal(secret, scope, 0, payload))
            })
        }
    }

    private fun append(scope: Long, sequence: Long, payload: ByteArray): Long {
        require(scope in 1..20 && sequence in 1..6000 && payload.size in 1..256)
        val secret = key
        return transaction {
            // A previously consented outing can still have a committed tail
            // in flight when the next outing begins. Write to its own scope.
            check(DatabaseUtils.longForQuery(
                db, "SELECT count(*) FROM outings WHERE id=?", arrayOf(scope.toString())
            ) == 1L)
            db.rawQuery(
                "SELECT entry FROM entries WHERE scope=? AND seq=?",
                arrayOf(scope.toString(), sequence.toString())
            ).use { receipt ->
                if (receipt.moveToFirst()) {
                    check(OutingArchiveEnvelope.open(secret, scope, sequence, receipt.getBlob(0))
                        .contentEquals(payload))
                    return@transaction sequence
                }
            }
            val next = 1 + DatabaseUtils.longForQuery(
                db, "SELECT coalesce(max(seq), 0) FROM entries WHERE scope=?", arrayOf(scope.toString())
            )
            // Room for points and explicit clear markers. No automatic eviction.
            check(next == sequence)
            db.insertOrThrow("entries", null, ContentValues().apply {
                put("scope", scope)
                put("seq", next)
                put("entry", OutingArchiveEnvelope.seal(secret, scope, next, payload))
            })
            sequence
        }
    }

    private fun latest(): Map<String, Any>? {
        if (!file.exists()) return null
        val secret = key
        return db.rawQuery("SELECT id,entry FROM outings ORDER BY id DESC LIMIT 1", null).use { outing ->
            if (!outing.moveToFirst()) return null
            val scope = outing.getLong(0)
            require(scope in 1..20)
            val entries = buildList {
                add(OutingArchiveEnvelope.open(secret, scope, 0, outing.getBlob(1)))
                db.rawQuery(
                    "SELECT seq,entry FROM entries WHERE scope=? ORDER BY seq LIMIT 6001",
                    arrayOf(scope.toString())
                ).use { rows ->
                    while (rows.moveToNext()) {
                        val seq = rows.getLong(0)
                        check(seq == size.toLong() && seq <= 6000)
                        add(OutingArchiveEnvelope.open(secret, scope, seq, rows.getBlob(1)))
                    }
                }
            }
            mapOf("scope" to scope, "entries" to entries)
        }
    }

    fun register(messenger: BinaryMessenger) {
        MethodChannel(
            messenger, "convoy_mesh/outing_archive", io.flutter.plugin.common.StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "begin" -> result.success(begin(requireNotNull(call.argument("data"))))
                    "append" -> {
                        result.success(append(
                            requireNotNull(call.argument<Number>("scope")).toLong(),
                            requireNotNull(call.argument<Number>("sequence")).toLong(),
                            requireNotNull(call.argument("data"))
                        ))
                    }
                    "latest" -> result.success(latest())
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("OUTING_ARCHIVE_UNAVAILABLE", null, null)
            }
        }
    }
}

internal object OutingArchiveEnvelope {
    private fun binding(scope: Long, sequence: Long): ByteArray =
        ByteBuffer.allocate(20).putInt(1).putLong(scope).putLong(sequence).array()

    fun seal(key: SecretKey, scope: Long, sequence: Long, payload: ByteArray): ByteArray =
        seal(key, binding(scope, sequence), payload)

    fun seal(key: SecretKey, binding: ByteArray, payload: ByteArray): ByteArray {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key)
        check(cipher.iv.size == 12)
        cipher.updateAAD(binding)
        return cipher.iv + cipher.doFinal(payload)
    }

    fun open(key: SecretKey, scope: Long, sequence: Long, envelope: ByteArray): ByteArray {
        require(envelope.size in 29..284)
        return open(key, binding(scope, sequence), envelope)
    }

    fun open(key: SecretKey, binding: ByteArray, envelope: ByteArray): ByteArray {
        require(envelope.size >= 29)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, envelope, 0, 12))
        cipher.updateAAD(binding)
        return cipher.doFinal(envelope, 12, envelope.size - 12)
    }
}
