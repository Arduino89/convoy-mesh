package com.example.convoy_mesh

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

internal object WifiDirectLabAead {
    private const val nonceBytes = 12
    private const val tagBytes = 16
    private const val maxPayloadBytes = 128
    private val context = "Convoy LAB34 AES-GCM".encodeToByteArray()

    fun seal(key: ByteArray, plaintext: ByteArray): ByteArray {
        require(key.size == 32 && plaintext.size in 1..maxPayloadBytes)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES"))
        val nonce = cipher.iv
        check(nonce.size == nonceBytes)
        cipher.updateAAD(context)
        return nonce + cipher.doFinal(plaintext)
    }

    fun open(key: ByteArray, message: ByteArray): ByteArray {
        require(key.size == 32 && message.size in (nonceBytes + tagBytes + 1)..(nonceBytes + tagBytes + maxPayloadBytes))
        val nonce = message.copyOfRange(0, nonceBytes)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(tagBytes * 8, nonce))
        cipher.updateAAD(context)
        return cipher.doFinal(message, nonceBytes, message.size - nonceBytes)
    }

    fun reply(call: MethodCall, result: MethodChannel.Result, activeSession: String?) {
        val key = call.argument<ByteArray>("key")
        try {
            require(activeSession != null && call.argument<String>("sessionId") == activeSession)
            val payload = requireNotNull(call.argument<ByteArray>("payload"))
            val secret = requireNotNull(key)
            result.success(if (call.method == "sealLabAead") seal(secret, payload) else open(secret, payload))
        } catch (_: Exception) {
            result.error("LAB_AEAD_REJECTED", null, null)
        } finally {
            key?.fill(0)
        }
    }
}
