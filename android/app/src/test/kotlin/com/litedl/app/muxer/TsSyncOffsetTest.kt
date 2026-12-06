package com.litedl.app.muxer

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream

class TsSyncOffsetTest {

    private val tsPacket = ByteArray(188) { 0x00 }.also { it[0] = 0x47 }

    private fun streamWithHits(count: Int): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        repeat(count) { out.write(tsPacket) }
        return out.toByteArray()
    }

    @Test
    fun `findsSyncOffsetAtZeroForCleanTs`() {
        val data = streamWithHits(3)
        assertEquals(0, TsSyncOffset.findSyncOffset(data))
    }

    @Test
    fun `skipsFakePngHeaderBeforeTs`() {
        // 伪装 PNG 头（{137,80,78,71} + 随机垃圾），其后是 3 个对齐 0x47 包
        val pngHeader = byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A)
        val garbageLen = 135 // + 8 = 143 字节垃圾，使首个包起始于 143
        val garbage = ByteArray(garbageLen) { (it * 7 + 3).toByte() }
        val out = java.io.ByteArrayOutputStream()
        out.write(pngHeader)
        out.write(garbage)
        out.write(streamWithHits(3))
        val data = out.toByteArray()

        val offset = TsSyncOffset.findSyncOffset(data)
        assertEquals(pngHeader.size + garbageLen, offset)
        assertEquals(0x47, data[offset].toInt() and 0xFF)

        val stripped = TsSyncOffset.stripFakePrefix(data)
        assertEquals(0x47, stripped[0].toInt() and 0xFF)
        assertEquals(3 * 188, stripped.size)
    }

    @Test
    fun `requiresConsecutiveHitCount`() {
        // 只有 2 个命中（小于 requiredHits=3）→ 返回 -1
        val data = streamWithHits(2)
        assertEquals(-1, TsSyncOffset.findSyncOffset(data, requiredHits = 3))
        // requiredHits=2 时命中第一包
        assertEquals(0, TsSyncOffset.findSyncOffset(data, requiredHits = 2))
    }

    @Test
    fun `doesNotMatchRandomGarbageAtLatticePositions`() {
        // 随机字节中 0x47 恰好在 0/188/376 都出现的概率极低；此处用确定构造反例验证不误判
        val data = ByteArray(3 * 188) { 0x55 }
        data[0] = 0x47 // 仅一个命中
        assertEquals(-1, TsSyncOffset.findSyncOffset(data, requiredHits = 3))
    }

    @Test
    fun `streamSkipsFakePrefixAndDeliversWholePackets`() {
        val payload = streamWithHits(4)
        val fake = ByteArray(77) { 0xAB.toByte() }
        val source = ByteArrayInputStream(fake + ByteArray(0) + payload)
        val input = TsSyncOffsetInputStream(ByteArrayInputStream(fake + payload))
        val buffered = input.readNBytes(4 * 188)
        assertEquals(0x47, buffered[0].toInt() and 0xFF)
        // 每 188 字节一个完整包
        for (i in 0 until 4) {
            assertEquals(0x47, buffered[i * 188].toInt() and 0xFF)
        }
        assertEquals(77, input.syncOffset)
        assertEquals(-1, input.read())
    }

    @Test
    fun `emptyInputStreamYieldsNegativeOffset`() {
        val input = TsSyncOffsetInputStream(ByteArrayInputStream(ByteArray(0)))
        assertEquals(-1, input.syncOffset)
        assertEquals(-1, input.read())
    }

    @Test
    fun `consecutiveReadsPreserveContent`() {
        val payload = streamWithHits(5)
        val fake = ByteArray(19) { 0x11.toByte() }
        val input = TsSyncOffsetInputStream(ByteArrayInputStream(fake + payload))
        val buf = ByteArray(131)
        val out = java.io.ByteArrayOutputStream()
        var read: Int
        while (input.read(buf).also { read = it } > 0) {
            out.write(buf, 0, read)
        }
        val got = out.toByteArray()
        assertEquals(5 * 188, got.size)
        assertArrayEquals(payload, got)
        assertTrue(got[0].toInt() == 0x47)
    }
}