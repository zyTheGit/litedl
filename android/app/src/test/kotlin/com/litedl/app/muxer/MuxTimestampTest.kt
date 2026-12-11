package com.litedl.app.muxer

import org.junit.Assert.assertEquals
import org.junit.Test

class MuxTimestampTest {
    @Test
    fun `first timestamp is preserved and duplicate or regressing timestamps advance`() {
        assertEquals(0L, MuxTimestamp.next(Long.MIN_VALUE, 0L))
        assertEquals(1L, MuxTimestamp.next(0L, 0L))
        assertEquals(2L, MuxTimestamp.next(1L, 0L))
        assertEquals(10L, MuxTimestamp.next(2L, 10L))
    }
}
