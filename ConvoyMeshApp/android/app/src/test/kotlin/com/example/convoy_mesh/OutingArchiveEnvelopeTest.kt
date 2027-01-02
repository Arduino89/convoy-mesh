package com.example.convoy_mesh

import javax.crypto.spec.SecretKeySpec
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Test

class OutingArchiveEnvelopeTest {
    private val key = SecretKeySpec(ByteArray(32) { 17 }, "AES")
    private val payload = "synthetic archive entry".encodeToByteArray()

    @Test fun opaqueEntriesAreBoundToOutingAndSequence() {
        val one = OutingArchiveEnvelope.seal(key, 1, 2, payload)
        val two = OutingArchiveEnvelope.seal(key, 1, 2, payload)
        assertFalse(one.contentEquals(two))
        assertArrayEquals(payload, OutingArchiveEnvelope.open(key, 1, 2, one))
        for ((scope, seq) in listOf(2L to 2L, 1L to 1L)) {
            assertThrows(java.security.GeneralSecurityException::class.java) {
                OutingArchiveEnvelope.open(key, scope, seq, one)
            }
        }
        one[one.lastIndex] = (one.last().toInt() xor 1).toByte()
        assertThrows(java.security.GeneralSecurityException::class.java) {
            OutingArchiveEnvelope.open(key, 1, 2, one)
        }
    }
}
