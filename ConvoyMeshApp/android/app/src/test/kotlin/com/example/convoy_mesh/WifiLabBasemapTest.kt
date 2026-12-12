package com.example.convoy_mesh

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WifiLabBasemapTest {
    @Test fun buildsOnlyAnIdentifiedGetForTheFixedTileOrigin() {
        val request = checkNotNull(WifiLabBasemap.tileRequest(4, 3, 5))
        assertEquals("GET", request.method)
        assertEquals("https://tile.openstreetmap.org/4/3/5.png", request.url.toString())
        assertEquals(setOf("User-Agent"), request.headers.names())
        assertTrue(request.header("User-Agent")!!.startsWith("ConvoyMesh-Outdoor "))
        assertNull(request.body)
    }

    @Test fun rejectsMissingOrOutOfRangeTileIndices() {
        assertNull(WifiLabBasemap.tileRequest(null, 0, 0))
        assertNull(WifiLabBasemap.tileRequest(20, 0, 0))
        assertNull(WifiLabBasemap.tileRequest(0, -1, 0))
        assertNull(WifiLabBasemap.tileRequest(3, 0, 8))
        assertTrue(WifiLabBasemap.tileRequest(0, 0, 0) != null)
    }
}
