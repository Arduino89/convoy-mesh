package com.example.convoy_mesh

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.spec.ECGenParameterSpec
import java.security.spec.X509EncodedKeySpec
import javax.crypto.KeyAgreement

/** Ephemeral Android/JCA P-256 exchange. The private key never crosses the Flutter bridge. */
internal class WifiDirectGroupKey {
    private val keys = KeyPairGenerator.getInstance("EC").apply {
        initialize(ECGenParameterSpec("secp256r1"))
    }.generateKeyPair()
    val publicKey: ByteArray get() = keys.public.encoded

    fun derive(remoteKey: ByteArray): ByteArray {
        require(remoteKey.size in 60..160)
        val remote = KeyFactory.getInstance("EC").generatePublic(X509EncodedKeySpec(remoteKey))
        val secret = KeyAgreement.getInstance("ECDH").apply {
            init(keys.private)
            doPhase(remote, true)
        }.generateSecret()
        require(secret.size == 32)
        return secret
    }
}

/** One key exchange per native LAB socket attempt. */
internal class WifiDirectInviteKeys {
    private var pending: Pair<String, WifiDirectGroupKey>? = null

    fun clear() { pending = null }

    fun reply(call: MethodCall, result: MethodChannel.Result, activeSessionId: String?) {
        val id = call.argument<String>("sessionId")
        val attempt = call.argument<String>("attempt")
        check(id != null && id == activeSessionId && !attempt.isNullOrBlank()) { "Invito LAB inattivo" }
        if (call.method == "createInviteKey") {
            val key = WifiDirectGroupKey()
            pending = attempt to key
            result.success(key.publicKey)
        } else {
            val entry = pending
            check(entry != null && entry.first == attempt) { "Invito LAB inattivo" }
            clear()
            val remote = call.argument<ByteArray>("remoteKey")
            check(remote != null) { "Chiave LAB mancante" }
            result.success(entry.second.derive(remote))
        }
    }
}
