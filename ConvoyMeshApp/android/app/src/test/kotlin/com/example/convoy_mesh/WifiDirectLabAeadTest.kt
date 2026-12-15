package com.example.convoy_mesh

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Test
import java.security.GeneralSecurityException

class WifiDirectLabAeadTest {
    private val key = ByteArray(32) { it.toByte() }
    private val message = byteArrayOf(0x34, 1)

    @Test
    fun roundtripUsesFreshNoncesAndAuthenticatesEveryPart() {
        val first = WifiDirectLabAead.seal(key, message)
        val second = WifiDirectLabAead.seal(key, message)
        assertFalse(first.copyOfRange(0, 12).contentEquals(second.copyOfRange(0, 12)))
        assertArrayEquals(message, WifiDirectLabAead.open(key, first))
        for (index in first.indices) {
            val changed = first.copyOf()
            changed[index] = (changed[index].toInt() xor 1).toByte()
            assertThrows(GeneralSecurityException::class.java) {
                WifiDirectLabAead.open(key, changed)
            }
        }
        assertThrows(GeneralSecurityException::class.java) {
            WifiDirectLabAead.open(ByteArray(32), first)
        }
    }

    @Test
    fun invalidBoundsAreRejected() {
        assertThrows(IllegalArgumentException::class.java) { WifiDirectLabAead.seal(key, ByteArray(129)) }
        assertThrows(IllegalArgumentException::class.java) { WifiDirectLabAead.open(key, ByteArray(28)) }
        assertThrows(IllegalArgumentException::class.java) { WifiDirectLabAead.seal(ByteArray(31), message) }
    }
}
