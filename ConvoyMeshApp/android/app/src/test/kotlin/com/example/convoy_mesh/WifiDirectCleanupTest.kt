package com.example.convoy_mesh

import org.junit.Assert.*
import org.junit.Test

class WifiDirectCleanupTest {
    @Test
    fun coalescesStopAndRequiresRetryAfterUnconfirmedRelease() {
        val attempts = mutableListOf<(Boolean) -> Unit>()
        val replies = mutableListOf<Boolean>()
        var released = false
        val stop = WifiDirectCleanup("s1", { attempts.add(it) }, { released = true })

        stop.run { replies.add(it) }
        stop.run { replies.add(it) }
        assertEquals(1, attempts.size)
        assertFalse(released)
        assertTrue(replies.isEmpty())
        attempts.single()(false)
        assertEquals(listOf(false, false), replies)
        assertFalse(released)

        stop.run { replies.add(it) }
        assertEquals(2, attempts.size)
        attempts.first()(true)
        assertFalse(released)
        assertEquals(listOf(false, false), replies)
        attempts.last()(true)
        assertTrue(released)
        assertEquals(listOf(false, false, true), replies)
    }
}
