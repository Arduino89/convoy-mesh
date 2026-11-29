package com.example.convoy_mesh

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
