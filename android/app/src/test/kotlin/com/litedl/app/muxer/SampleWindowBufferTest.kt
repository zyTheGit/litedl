package com.litedl.app.muxer

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * [SampleWindowBuffer] 的契约回归测试。
 *
 * 复现场景来自真机缺陷：Media3 的 `ts/H264Reader` 以「输入块」为粒度调用
 * `TrackOutput.sampleData()`，一个块里可能同时含上一个访问单元的尾部与下一个访问单元的
 * 开头（AUD 起始码）；随后 `sampleMetadata(size, offset)` 的 `offset` 正是
 * 「样本结束位置到块末尾」的字节数。若每发一个样本就清空缓冲，这块尾部会丢失，
 * 后续窗口整体前移，样本首字节不再是起始码 → 播放器把首 4 字节读成 NAL 长度而越界。
 */
class SampleWindowBufferTest {

    private val aud = byteArrayOf(0, 0, 1, 0x09, 0xF0.toByte())

    private fun slice(index: Int, size: Int): ByteArray =
        byteArrayOf(0, 0, 1, 0x41) + ByteArray(size) { ((it + index) and 0xFF).toByte() }

    /** 与 `ts/H264Reader` 一致的驱动方式：整块写入后按 (size, offset) 结算样本。 */
    private class ChunkedDriver(private val chunkSize: Int) {
        val buffer = SampleWindowBuffer()
        val samples = ArrayList<ByteArray>()
        private var written = 0
        private var sampleStart = -1

        fun feed(es: ByteArray, audPositions: List<Int>) {
            var pos = 0
            while (pos < es.size) {
                val len = minOf(chunkSize, es.size - pos)
                buffer.append(es, pos, len)
                written += len
                // 块内出现 AUD 起始码 → 上一个样本在 AUD 处结束，offset = 块末到 AUD 的字节数。
                audPositions.filter { it in pos until pos + len }.forEach { audPos ->
                    if (sampleStart >= 0) {
                        val sample = buffer.takeSample(
                            size = audPos - sampleStart,
                            offset = written - audPos
                        )
                        requireNotNull(sample) { "样本窗口越界：start=$audPos" }
                        samples.add(sample)
                    }
                    sampleStart = audPos
                }
                pos += len
            }
            if (sampleStart >= 0) {
                val sample = buffer.takeSample(size = es.size - sampleStart, offset = 0)
                requireNotNull(sample) { "末样本窗口越界" }
                samples.add(sample)
            }
        }
    }

    private fun buildEs(count: Int): Pair<ByteArray, List<Int>> {
        val chunks = ArrayList<ByteArray>()
        val audPositions = ArrayList<Int>()
        var cursor = 0
        repeat(count) { i ->
            audPositions.add(cursor)
            val au = aud + slice(i, 60 + i * 45)
            chunks.add(au)
            cursor += au.size
        }
        return chunks.reduce { acc, bytes -> acc + bytes } to audPositions
    }

    @Test
    fun `chunksSpanningNextAccessUnitKeepEverySampleAligned`() {
        val (es, audPositions) = buildEs(6)
        // 块大小故意小于 AU 且除不尽，保证每个块都横跨访问单元边界。
        for (chunkSize in intArrayOf(23, 47, 184, 4096)) {
            val driver = ChunkedDriver(chunkSize)
            driver.feed(es, audPositions)
            assertEquals("chunkSize=$chunkSize 样本数", 6, driver.samples.size)
            audPositions.forEachIndexed { index, start ->
                val end = if (index + 1 < audPositions.size) audPositions[index + 1] else es.size
                val expected = es.copyOfRange(start, end)
                assertArrayEquals(
                    "chunkSize=$chunkSize 第 $index 个样本应与原访问单元逐字节一致",
                    expected,
                    driver.samples[index]
                )
            }
        }
    }

    @Test
    fun `tailBytesAfterSampleEndAreRetainedForNextSample`() {
        val buffer = SampleWindowBuffer()
        val frame = byteArrayOf(1, 2, 3, 4, 5, 6, 7, 8)
        buffer.append(frame, 0, 5)
        buffer.append(frame, 5, 3)
        // 样本 [0,5)，其后的 3 字节属于下一个样本：必须保留。
        assertArrayEquals(frame.copyOfRange(0, 5), buffer.takeSample(size = 5, offset = 3))
        assertEquals(3, buffer.size)
        assertArrayEquals(frame.copyOfRange(5, 8), buffer.takeSample(size = 3, offset = 0))
        assertEquals(0, buffer.size)
    }

    @Test
    fun `windowWhoseHeadWasAlreadyConsumedReturnsNullInsteadOfMisalignedBytes`() {
        val buffer = SampleWindowBuffer()
        buffer.append(ByteArray(16) { it.toByte() }, 0, 16)
        assertArrayEquals(ByteArray(8) { it.toByte() }, buffer.takeSample(size = 8, offset = 8))
        // 样本起点落在已丢弃的前缀里：宁可丢这一帧，也不能把错位字节当负载写出。
        assertNull(buffer.takeSample(size = 12, offset = 0))
        // 游标仍推进到该样本末端，后续样本不会因此错位。
        assertEquals(0, buffer.size)
    }

    @Test
    fun `bufferCompactsWithoutLosingPendingBytes`() {
        val buffer = SampleWindowBuffer(initialCapacity = 1024)
        val payload = ByteArray(700) { (it * 7).toByte() }
        repeat(4) {
            buffer.append(payload, 0, payload.size)
            assertArrayEquals(payload, buffer.takeSample(size = payload.size, offset = 0))
        }
        assertEquals(0, buffer.size)
        assertNull(buffer.takeSample(size = 0, offset = 0))
    }
}
