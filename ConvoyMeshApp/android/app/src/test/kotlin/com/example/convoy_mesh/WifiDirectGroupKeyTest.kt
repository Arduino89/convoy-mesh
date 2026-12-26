package com.example.convoy_mesh

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Test

class WifiDirectGroupKeyTest {
    @Test
    fun ephemeralKeysAgreeAndInvalidMaterialIsRejected() {
        val organizer = WifiDirectGroupKey()
        val joiner = WifiDirectGroupKey()
        val stranger = WifiDirectGroupKey()
        val expected = organizer.derive(joiner.publicKey)
        assertArrayEquals(expected, joiner.derive(organizer.publicKey))
        assertFalse(expected.contentEquals(organizer.derive(stranger.publicKey)))
        assertThrows(IllegalArgumentException::class.java) {
            organizer.derive(ByteArray(3))
        }
    }
}
