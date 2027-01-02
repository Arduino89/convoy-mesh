package com.example.convoy_mesh

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.nio.ByteBuffer
import java.security.KeyFactory
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.PublicKey
import java.security.SecureRandom
import java.security.interfaces.ECPublicKey
import java.security.spec.X509EncodedKeySpec
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

internal object SharedOutingWire {
    const val maxFrame = 16 * 1024
    const val keyBytes = 91 // SPKI for named P-256 on Android and the test JVM.
    val random = SecureRandom()
    private const val alphabet = "0123456789abcdef"

    fun random(size: Int) = ByteArray(size).also(random::nextBytes)
    fun hash(bytes: ByteArray): ByteArray = MessageDigest.getInstance("SHA-256").digest(bytes)
    fun hex(bytes: ByteArray): String = buildString(bytes.size * 2) {
        for (byte in bytes) {
            val n = byte.toInt() and 255
            append(alphabet[n ushr 4]); append(alphabet[n and 15])
        }
    }
    fun bytes(hex: String, size: Int): ByteArray {
        require(hex.length == size * 2)
        return ByteArray(size) { i ->
            val hi = alphabet.indexOf(hex[i * 2]); val lo = alphabet.indexOf(hex[i * 2 + 1])
            require(hi >= 0 && lo >= 0)
            ((hi shl 4) + lo).toByte()
        }
    }
    fun key(data: ByteArray): PublicKey {
        require(data.size == keyBytes)
        val key = KeyFactory.getInstance("EC").generatePublic(X509EncodedKeySpec(data))
        require(key is ECPublicKey && key.encoded.contentEquals(data))
        PeerOutingAuthority.keyId(key) // Reuse the P7 curve check.
        return key
    }
    fun sign(key: PrivateKey, bytes: ByteArray) = PeerOutingAuthority.sign(key, bytes)
    fun verifies(key: PublicKey, bytes: ByteArray, signature: ByteArray): Boolean {
        if (signature.size !in 8..72) return false
        return try {
            java.security.Signature.getInstance("SHA256withECDSA").run {
                initVerify(key); update(bytes); verify(signature)
            }
        } catch (_: java.security.GeneralSecurityException) { false }
    }
    fun hmac(key: ByteArray, bytes: ByteArray) = Mac.getInstance("HmacSHA256").run {
        init(SecretKeySpec(key, "HmacSHA256")); doFinal(bytes)
    }
    fun pack(write: DataOutputStream.() -> Unit): ByteArray = ByteArrayOutputStream().let { buffer ->
        DataOutputStream(buffer).use(write)
        buffer.toByteArray()
    }
    fun <T> read(bytes: ByteArray, max: Int = maxFrame, parse: DataInputStream.() -> T): T {
        require(bytes.size in 1..max)
        return DataInputStream(ByteArrayInputStream(bytes)).use {
            val result = it.parse()
            require(it.available() == 0)
            result
        }
    }
    fun DataInputStream.fixed(size: Int): ByteArray {
        require(size in 0..available())
        return ByteArray(size).also(::readFully)
    }
    fun DataInputStream.blob(max: Int): ByteArray {
        val size = readUnsignedShort()
        require(size in 0..max)
        return fixed(size)
    }
    fun DataOutputStream.blob(bytes: ByteArray) {
        require(bytes.size <= 65535)
        writeShort(bytes.size); write(bytes)
    }
}

/** ECDH commit/reveal, transcript signatures and ordered AEAD for one socket.
 * Raw handshake bytes carry public per-outing keys only. No history, admission
 * journal or group secret is allowed before explicit SAS or known-outing proof. */
internal class SharedOutingHandshake(
    private val host: Boolean,
    private val identity: PublicKey,
    private val signer: PrivateKey,
    val scope: String?,
    private val admission: Boolean,
) {
    private val exchange = WifiDirectGroupKey()
    private val local = SharedOutingWire.pack {
        writeByte(9); writeBoolean(host); writeBoolean(admission)
        write(SharedOutingWire.random(16))
        write(identity.encoded); write(exchange.publicKey)
        writeBoolean(scope != null)
        if (scope != null) write(SharedOutingWire.bytes(scope, 16))
        writeByte(1) // Required routing capability, bound to commitment and transcript.
    }
    val commitment = SharedOutingWire.hash(local)
    private var expected: ByteArray? = null
    private var completed = false

    fun reveal(remoteCommit: ByteArray): ByteArray {
        require(remoteCommit.size == 32 && !remoteCommit.contentEquals(commitment) && expected == null)
        expected = remoteCommit.copyOf()
        return local.copyOf()
    }

    fun finish(remote: ByteArray): SharedOutingCipher {
        check(!completed)
        require(expected?.contentEquals(SharedOutingWire.hash(remote)) == true)
        completed = true
        val offer = SharedOutingWire.read(remote, 220) {
            require(readUnsignedByte() == 9 && readBoolean() != host)
            val asking = readBoolean()
            SharedOutingWire.run {
                fixed(16)
                val member = key(fixed(keyBytes))
                val ephemeral = fixed(keyBytes)
                val outing = if (readBoolean()) hex(fixed(16)) else null
                require(readUnsignedByte() == 1)
                Offer(member, ephemeral, outing, asking)
            }
        }
        require(PeerOutingAuthority.keyId(offer.member) != PeerOutingAuthority.keyId(identity))
        require(scope == null || offer.scope == null || scope == offer.scope)
        val transcript = SharedOutingWire.hash(SharedOutingWire.pack {
            writeUTF("Convoy shared outing handshake v1")
            SharedOutingWire.run {
                blob(if (host) local else remote)
                blob(if (host) remote else local)
            }
        })
        val secret = exchange.derive(offer.ephemeral)
        val prk = SharedOutingWire.hmac(transcript, secret)
        secret.fill(0)
        fun key(label: String) = SharedOutingWire.hmac(prk, label.encodeToByteArray() + byteArrayOf(1))
        val server = key("p8 server frame")
        val client = key("p8 client frame")
        val sas = ByteBuffer.wrap(key("p8 SAS")).int.toLong() and 0xffffffffL
        prk.fill(0)
        return SharedOutingCipher(host, transcript, offer.member, offer.scope, offer.admission,
            (sas % 1000000).toString().padStart(6, '0'),
            if (host) server else client, if (host) client else server,
            SharedOutingWire.sign(signer, proofBody(transcript, host)))
    }

    private data class Offer(val member: PublicKey, val ephemeral: ByteArray, val scope: String?, val admission: Boolean)

    companion object {
        fun proofBody(transcript: ByteArray, host: Boolean) = SharedOutingWire.pack {
            writeUTF("Convoy shared outing link proof v1"); write(transcript); writeBoolean(host)
        }
    }
}

internal class SharedOutingCipher(
    private val host: Boolean,
    private val binding: ByteArray,
    val peer: PublicKey,
    val peerScope: String?,
    val peerAdmission: Boolean,
    val sas: String,
    private val txKey: ByteArray,
    private val rxKey: ByteArray,
    val proof: ByteArray,
) {
    private var sent = 0L
    private var received = 0L
    fun verifiesPeer(signature: ByteArray) = SharedOutingWire.verifies(peer,
        SharedOutingHandshake.proofBody(binding, !host), signature)
    fun groupProof(secret: ByteArray, outgoing: Boolean) = SharedOutingWire.hmac(secret,
        binding + byteArrayOf(if (host == outgoing) 1 else 0))

    fun seal(clear: ByteArray): ByteArray {
        require(clear.size in 1..SharedOutingWire.maxFrame)
        check(sent < Long.MAX_VALUE)
        return cipher(txKey, host, ++sent, Cipher.ENCRYPT_MODE).doFinal(clear)
    }
    fun open(sealed: ByteArray): ByteArray {
        require(sealed.size in 17..(SharedOutingWire.maxFrame + 16))
        check(received < Long.MAX_VALUE)
        val next = received + 1
        return cipher(rxKey, !host, next, Cipher.DECRYPT_MODE).doFinal(sealed).also { received = next }
    }
    private fun cipher(key: ByteArray, direction: Boolean, seq: Long, mode: Int): Cipher =
        Cipher.getInstance("AES/GCM/NoPadding").apply {
            val nonce = ByteBuffer.allocate(12).putInt(if (direction) 1 else 0).putLong(seq).array()
            init(mode, SecretKeySpec(key, "AES"), GCMParameterSpec(128, nonce))
            updateAAD(binding); updateAAD(nonce)
        }
    fun close() { txKey.fill(0); rxKey.fill(0) }
}
