package com.litedl.app.muxer

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * P0 缺陷回归测试：EBML 规范、Matroska 元素布局、Annex-B 起始码、
 * 同步流数据完整性、多轨样本暂存、以及 Media3 真实 MatroskaExtractor 回读。
 */
class MuxP0RegressionTest {

    private val avcC = AnnexBConverter.buildAvcC(
        listOf(byteArrayOf(0x67, 0x42, 0x00, 0x1E, 0xE9.toByte())),
        listOf(byteArrayOf(0x68, 0xCE.toByte(), 0x38, 0x80.toByte()))
    )

    private fun videoTrack(number: Int = 1) = SimpleMkvMuxer.MkvTrack(
        trackNumber = number,
        trackType = SimpleMkvMuxer.MkvTrackType.VIDEO,
        codecId = SimpleMkvMuxer.MkvTrack.CODEC_AVC,
        codecPrivate = avcC,
        width = 1920,
        height = 1080,
        defaultDurationNs = 40_000_000L
    )

    private fun audioTrack(number: Int = 2) = SimpleMkvMuxer.MkvTrack(
        trackNumber = number,
        trackType = SimpleMkvMuxer.MkvTrackType.AUDIO,
        codecId = SimpleMkvMuxer.MkvTrack.CODEC_AAC,
        codecPrivate = byteArrayOf(0x12, 0x10),
        sampleRate = 48000,
        channels = 2
    )

    // ---------------- EBML 规范 ----------------

    @Test
    fun `ebmlUnsignedIntegersUseRawBigEndianPayload`() {
        val out = ByteArrayMkvOutput()
        val m = SimpleMkvMuxer(out, listOf(videoTrack()))
        m.writeHeader()
        m.finish()
        val bytes = out.toByteArray()

        // EBMLVersion(0x4286) 的负载必须是裸 0x01，而非带 VINT 标记的 0x81。
        assertArrayEquals(byteArrayOf(0x01), uintPayload(bytes, 0x1A45DFA3L, 0x4286L))
        // PixelWidth(0xB0) = 1920 → 裸大端 0x07 0x80，而非 VINT 编码 0x47 0x80。
        assertArrayEquals(
            byteArrayOf(0x07, 0x80.toByte()),
            uintPayload(bytes, 0x18538067L, 0x1654AE6BL, 0xAEL, 0xE0L, 0xB0L)
        )
    }

    @Test
    fun `cuesUseStandardElementIdAndClusterIdPosition`() {
        val out = ByteArrayMkvOutput()
        val m = SimpleMkvMuxer(out, listOf(videoTrack()))
        m.writeHeader()
        m.writeSample(1, ByteArray(16) { 1 }, 0L, keyframe = true)
        m.finish()
        val bytes = out.toByteArray()
        // 规范 Cues ID = 1C 53 BB 6B；错误实现为 1B 53 C6 67。
        assertTrue(indexOf(bytes, byteArrayOf(0x1C, 0x53, 0xBB.toByte(), 0x6B), 0) >= 0)
        assertEquals(-1, indexOf(bytes, byteArrayOf(0x1B, 0x53, 0xC6.toByte(), 0x67), 0))
    }

    @Test
    fun `defaultDurationIsDirectChildOfTrackEntry`() {
        val out = ByteArrayMkvOutput()
        val m = SimpleMkvMuxer(out, listOf(videoTrack()))
        m.writeHeader()
        m.finish()
        val bytes = out.toByteArray()
        val trackEntry = indexOf(bytes, byteArrayOf(0xAE.toByte()), 0)
        val video = indexOf(bytes, byteArrayOf(0xE0.toByte()), trackEntry)
        val duration = indexOf(bytes, byteArrayOf(0x23, 0xE3.toByte(), 0x83.toByte()), trackEntry)
        assertTrue(trackEntry >= 0 && video >= 0 && duration >= 0)
        // DefaultDuration 必须出现在 Video(0xE0) 之前（同属 TrackEntry 直属子）。
        assertTrue(duration < video)
    }

    @Test
    fun `audioKeyframesDoNotEmitCuePoints`() {
        val outVideoOnly = ByteArrayMkvOutput()
        val video = SimpleMkvMuxer(outVideoOnly, listOf(videoTrack()))
        video.writeHeader()
        video.writeSample(1, ByteArray(8), 0L, keyframe = true)
        video.finish()

        val outMixed = ByteArrayMkvOutput()
        val mixed = SimpleMkvMuxer(outMixed, listOf(videoTrack(), audioTrack()))
        mixed.writeHeader()
        // 音频轨 24 个 keyframe=true 样本；视频轨 1 个关键帧。
        repeat(24) { i -> mixed.writeSample(2, ByteArray(8), i * 20L * 1_000_000L, keyframe = true) }
        mixed.writeSample(1, ByteArray(8), 0L, keyframe = true)
        mixed.finish()

        val cuesId = byteArrayOf(0x1C, 0x53, 0xBB.toByte(), 0x6B)
        val videoCues = outVideoOnly.toByteArray()
        val mixedCues = outMixed.toByteArray()
        // 两条流各有 1 个 CuePoint（各自 1 个视频关键帧），音频不产生 cue。
        assertEquals(cuePointCount(videoCues, cuesId), cuePointCount(mixedCues, cuesId))
        assertEquals(1, cuePointCount(mixedCues, cuesId))
    }

    @Test
    fun `singleByteVintDoesNotEncodeUnknownLength`() {
        // 通过 writeSize 边界间接验证：payload 恰为 0x7E 时仍用 1 字节（0xFE）。
        val out = ByteArrayMkvOutput()
        val m = SimpleMkvMuxer(out, listOf(videoTrack()))
        m.writeHeader()
        // 0x7E 字节负载 → 元素 size 字段应为 0xFE（marker 0x80 | 0x7E）。
        m.writeSample(1, ByteArray(0x7E), 0L, keyframe = true)
        m.finish()
        val bytes = out.toByteArray()
        // SimpleBlock size = trackVint(1) + 2 + 1 + 126 = 130 = 0x82。
        // 130 > 0x7E，必须用 2 字节 VINT：0x40 0x82（若误用 1 字节会写成 0xFF = 未知长度）。
        val blockSizeVint = sizeVintOfFirstSimpleBlock(bytes)
        assertArrayEquals(byteArrayOf(0x40, 0x82.toByte()), blockSizeVint)
    }

    // ---------------- Annex-B / 同步流 ----------------

    @Test
    fun `isAnnexBAcceptsThreeByteStartCode`() {
        assertTrue(AnnexBConverter.isAnnexB(byteArrayOf(0, 0, 1, 0x67, 0x42)))
        assertTrue(AnnexBConverter.isAnnexB(byteArrayOf(0, 0, 0, 1, 0x67)))
        assertEquals(false, AnnexBConverter.isAnnexB(byteArrayOf(0, 1, 0x67)))
    }

    @Test
    fun `syncStreamKeepsPreadDataWhenNoSyncFound`() {
        val payload = ByteArray(5000) { (it % 251).toByte() } // 无 0x47 同步字
        val input = TsSyncOffsetInputStream(java.io.ByteArrayInputStream(payload))
        val got = input.readNBytes(payload.size)
        assertEquals(-1, input.syncOffset)
        assertTrue(got.contentEquals(payload))
    }

    // ---------------- 多轨样本暂存 ----------------

    @Test
    fun `deferralHoldsSamplesUntilTracksReadyAndReplaysInOrder`() {
        val d = MuxSampleDeferral()
        // 两条轨道已声明：只定轨 1 条时仍不得启动（endTracks 早于 format 的真实时序）。
        d.expectTrack()
        d.expectTrack()
        assertTrue(d.offer(DeferredSample(1, byteArrayOf(1), 0L, true)))
        assertTrue(d.offer(DeferredSample(2, byteArrayOf(2), 10L, false)))
        d.onFormatResolved()
        assertFalse("仅 1/2 定轨不应就绪", d.isReady)
        assertTrue(d.markTracksReady().isEmpty())
        d.onFormatResolved()
        assertTrue(d.isReady)
        val replayed = d.markTracksReady()
        assertEquals(2, replayed.size)
        assertEquals(1, replayed[0].trackId)
        assertEquals(2, replayed[1].trackId)
        assertEquals(false, d.offer(DeferredSample(1, byteArrayOf(3), 20L, true)))
        assertTrue(d.markTracksReady().isEmpty())

        // finish 兜底：未定轨也要能把暂存样本交出来。
        val stuck = MuxSampleDeferral()
        stuck.expectTrack()
        stuck.expectTrack()
        stuck.offer(DeferredSample(1, byteArrayOf(4), 0L, true))
        assertTrue(stuck.markTracksReady().isEmpty())
        assertEquals(1, stuck.releaseAll().size)
    }

    @Test
    fun `deferralOverflowsCleanlyAtByteCapWhenUnresolvedTrackHangs`() {
        val d = MuxSampleDeferral(maxDeferredBytes = 100L)
        d.expectTrack()
        d.expectTrack()
        d.onFormatResolved() // 仅 1 条轨道定轨，另一条（如幽灵字幕/元数据轨）始终无 format()

        assertTrue(d.offer(DeferredSample(0, ByteArray(60), 0L, true)))
        assertFalse("超过 100B 上限时必须触发溢出保护，防止全片堆内存 OOM", d.offer(DeferredSample(0, ByteArray(60), 10L, false)))
        assertTrue(d.isReady)
        assertEquals(1, d.markTracksReady().size)
    }

    // ---------------- helpers ----------------

    private fun indexOf(haystack: ByteArray, needle: ByteArray, from: Int): Int {
        if (needle.isEmpty()) return from
        for (i in from..haystack.size - needle.size) {
            var match = true
            for (j in needle.indices) {
                if (haystack[i + j] != needle[j]) {
                    match = false
                    break
                }
            }
            if (match) return i
        }
        return -1
    }

    // ---------- 最小 EBML 解析器（按元素路径精确定位，避免字节搜索误匹配） ----------

    private class Elem(
        val id: Long,
        val idStart: Int,
        val sizeStart: Int,
        val dataStart: Int,
        val size: Long,
        val bytes: ByteArray
    ) {
        val dataEnd: Int get() = dataStart + size.toInt()
        val content: ByteArray get() = bytes.copyOfRange(dataStart, dataEnd)
        val sizeVint: ByteArray get() = bytes.copyOfRange(sizeStart, dataStart)
    }

    private fun children(data: ByteArray, start: Int, end: Int): List<Elem> {
        val result = ArrayList<Elem>()
        var pos = start
        while (pos + 2 < end) {
            val idStart = pos
            val (id, idLen) = readId(data, pos)
            if (id < 0) break
            pos += idLen
            val sizeStart = pos
            val (size, sizeLen) = readSize(data, pos)
            if (size < 0 || size == Long.MAX_VALUE) break
            pos += sizeLen
            result.add(Elem(id, idStart, sizeStart, pos, size, data))
            pos += size.toInt()
            if (pos > end) break
        }
        return result
    }

    /** 按层级路径逐层下钻，返回最末元素的裸负载。 */
    private fun uintPayload(data: ByteArray, vararg path: Long): ByteArray {
        var scope = data
        var found: Elem? = null
        for (id in path) {
            found = children(scope, 0, scope.size).firstOrNull { it.id == id }
                ?: throw AssertionError("未找到 EBML 元素 ${id.toString(16)}")
            scope = found.content
        }
        return found!!.content
    }

    /** 找到第一个 SimpleBlock(0xA3) 的 Size VINT 字节。 */
    private fun sizeVintOfFirstSimpleBlock(data: ByteArray): ByteArray {
        val segment = children(data, 0, data.size).first { it.id == 0x18538067L }
        val cluster = children(segment.content, 0, segment.content.size)
            .first { it.id == 0x1F43B675L }
        val block = children(cluster.content, 0, cluster.content.size)
            .first { it.id == 0xA3L }
        return block.sizeVint
    }

    private fun readId(data: ByteArray, pos: Int): Pair<Long, Int> {
        val first = data[pos].toLong() and 0xFF
        var width = 1
        var probe = 0x80L
        while (width < 4 && (first and probe) == 0L) {
            probe = probe shr 1
            width++
        }
        var id = 0L
        for (i in 0 until width) {
            id = (id shl 8) or (data.getOrElse(pos + i) { 0 }.toLong() and 0xFF)
        }
        return Pair(id, width)
    }

    private fun readSize(data: ByteArray, pos: Int): Pair<Long, Int> {
        val first = data[pos].toLong() and 0xFF
        var width = 1
        var marker = 0x80L
        while (width < 8 && (first and marker) == 0L) {
            marker = marker shr 1
            width++
        }
        if ((first and marker) == 0L) return Pair(Long.MAX_VALUE, width)
        var size = first and (marker - 1)
        for (i in 1 until width) {
            size = (size shl 8) or (data.getOrElse(pos + i) { 0 }.toLong() and 0xFF)
        }
        return Pair(size, width)
    }

    private fun lastIndexOf(bytes: ByteArray, pattern: ByteArray): Int {
        for (i in bytes.size - pattern.size downTo 0) {
            var hit = true
            for (j in pattern.indices) {
                if (bytes[i + j] != pattern[j]) { hit = false; break }
            }
            if (hit) return i
        }
        return -1
    }

    private fun cuePointCount(bytes: ByteArray, cuesId: ByteArray): Int {
        // 用最后一次出现：SeekHead 的 SeekID 也含同样的 Cues 元素 ID 字节。
        val cuesPos = lastIndexOf(bytes, cuesId)
        if (cuesPos < 0) return 0
        var count = 0
        // Cues 元素头 = ID(4) + size(1~8 VINT)；本测试的 Cues 负载远小于 127，size 为 1 字节。
        var pos = cuesPos + cuesId.size + 1
        while (pos + 2 < bytes.size) {
            // CuePoint 的 ID 为 0xBB（带 0x80 marker），负载里的字节不会误匹配此位置。
            if (bytes[pos].toInt() and 0xFF != 0xBB) break
            count++
            val size = bytes[pos + 1].toInt() and 0x7F
            pos += 2 + size
        }
        return count
    }
}
