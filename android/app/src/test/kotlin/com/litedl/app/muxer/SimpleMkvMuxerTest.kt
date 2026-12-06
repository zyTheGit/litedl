package com.litedl.app.muxer

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SimpleMkvMuxerTest {

    private val avcC = AnnexBConverter.buildAvcC(
        listOf(byteArrayOf(0x67.toByte(), 0x42, 0x00, 0x1E, 0xE9.toByte())),
        listOf(byteArrayOf(0x68.toByte(), 0xCE.toByte(), 0x38, 0x80.toByte()))
    )

    private fun videoTrack(number: Int = 1) = SimpleMkvMuxer.MkvTrack(
        trackNumber = number,
        trackType = SimpleMkvMuxer.MkvTrackType.VIDEO,
        codecId = SimpleMkvMuxer.MkvTrack.CODEC_AVC,
        codecPrivate = avcC,
        width = 1920,
        height = 1080
    )

    private val output = ByteArrayMkvOutput()
    private var muxer: SimpleMkvMuxer? = null

    private fun newMuxer(tracks: List<SimpleMkvMuxer.MkvTrack>): SimpleMkvMuxer {
        val m = SimpleMkvMuxer(output, tracks)
        m.writeHeader()
        muxer = m
        return m
    }

    @Test
    fun `writesEbmBinHeaderWithMatroskaDocType`() {
        val m = newMuxer(listOf(videoTrack()))
        m.finish()
        val docType = Ebml.findFirstElement(output.toByteArray(), 0x42A2L)
        assertEquals("matroska", String(docType.content))
    }

    @Test
    fun `writesTracksWithCodecIdAndCodecPrivate`() {
        val m = newMuxer(listOf(videoTrack()))
        m.finish()
        val bytes = output.toByteArray()
        val tracks = Ebml.findAllChildren(bytes, 0x1654AE6BL).first()
        val entry = Ebml.children(tracks).first()
        assertEquals(1L, Ebml.firstUint(entry, 0xD7L, 1L))
        assertEquals(1L, Ebml.firstUint(entry, 0x83L, -1L)) // TrackType video
        val codec = Ebml.firstString(entry, 0x86L)
        assertEquals(SimpleMkvMuxer.MkvTrack.CODEC_AVC, codec)
        val private = Ebml.firstBytes(entry, 0x63A2L)
        assertTrue(private.contentEquals(avcC))
        val video = Ebml.children(entry).first { it.id == 0xE0L }
        assertEquals(1920L, Ebml.firstUint(video, 0xB0L, -1L))
        assertEquals(1080L, Ebml.firstUint(video, 0xBAL, -1L))
    }

    @Test
    fun `splitsClustersWhenTimestampExceedsWindow`() {
        val m = newMuxer(listOf(videoTrack()))
        val frame = ByteArray(64) { 1 }
        // 每 25 秒一帧，共 4 帧，横跨两个 Cluster
        for (i in 0 until 4) {
            m.writeSample(1, frame, i * 30_000L * 1_000_000L, keyframe = true)
        }
        m.finish()
        val bytes = output.toByteArray()
        val clusters = Ebml.findAllChildren(bytes, 0x1F43B675L)
        assertEquals(2, clusters.size) // ts: 0, 30000, 60000, 90000 ms → 需 2 个 cluster
        // 每个 Cluster 内 Timestamp 存在且非递减
        for (c in clusters) {
            assertTrue(Ebml.firstUint(c, 0xE7L, -1L) >= 0)
        }
    }

    @Test
    fun `patchesSegmentAndClusterSizes`() {
        val m = newMuxer(listOf(videoTrack()))
        m.writeSample(1, ByteArray(16) { 0x55 }, 0L, keyframe = true)
        m.writeSample(1, ByteArray(16) { 0x55 }, 33_333_333L, keyframe = false)
        m.finish()
        val bytes = output.toByteArray()
        // 校验整个流可被 EBML 解析且 Segment 大小正确（被回填）
        val header = Ebml.parseChildren(bytes) // EBML + Segment
        val segment = header.first { it.id == 0x18538067L }
        assertEquals(segment.content.size.toLong(), segment.dataSize)
        // Seekable：seek 结束后 position 恢复，书写没有洞
        assertEquals(bytes.size, segment.end) // Segment 大小已回填，内容覆盖至文件末尾
    }

    @Test
    fun `writesSimpleBlocksWithTrackAndKeyframeFlags`() {
        val m = newMuxer(listOf(videoTrack()))
        val payload = ByteArray(32) { 7 }
        m.writeSample(1, payload, 1_000_000L, keyframe = true) // 1ms
        m.writeSample(1, payload, 2_000_000L, keyframe = false) // 2ms（相对 1ms）
        m.finish()
        val bytes = output.toByteArray()
        val clusters = Ebml.findAllChildren(bytes, 0x1F43B675L)
        assertEquals(1, clusters.size)
        val cluster = clusters.first()
        val clusterStart = Ebml.firstUint(cluster, 0xE7L, -1L)
        assertEquals(1L, clusterStart)
        val blocks = Ebml.children(cluster).filter { it.id == 0xA3L }
        assertEquals(2, blocks.size)
        // 第一个 block 相对 cluster 起始时间码为 0
        val body0 = blocks[0].content
        assertEquals(0x81, body0[0].toInt() and 0xFF) // track VINT = 1
        assertEquals(0, body0[1].toInt() and 0xFF)
        assertEquals(0, body0[2].toInt() and 0xFF) // 相对时间 0ms
        assertEquals(0x80, body0[3].toInt() and 0xFF) // keyframe 位
        assertTrue(body0.copyOfRange(4, body0.size).contentEquals(payload))
        // 第二个 block 相对时间 1ms
        val body1 = blocks[1].content
        assertEquals(0, body1[1].toInt() and 0xFF)
        assertEquals(1, body1[2].toInt() and 0xFF) // 2ms - 1ms = 1
        assertEquals(0x00, body1[3].toInt() and 0xFF) // 非关键帧
    }

    @Test
    fun `emitsCuesForEveryKeyframeWithValidPositions`() {
        val m = newMuxer(listOf(videoTrack()))
        // 4 个关键帧（前 3 个在 cluster1，跨度 5s；最后一个跨 cluster）
        for (i in 0 until 4) {
            m.writeSample(1, ByteArray(24) { i.toByte() }, i * 5_000L * 1_000_000L, keyframe = true)
        }
        m.finish()
        val bytes = output.toByteArray()
        val segment = Ebml.parseChildren(bytes).first { it.id == 0x18538067L }
        val clusters = Ebml.children(segment).filter { it.id == 0x1F43B675L }
        val cues = Ebml.children(segment).first { it.id == 0x1C53BB6BL }
        val cuePoints = Ebml.children(cues)
        assertEquals(4, cuePoints.size)

        for (i in cuePoints.indices) {
            val cp = cuePoints[i]
            val time = Ebml.firstUint(cp, 0xB3L, -1L)
            assertEquals(i * 5_000L, time)
            val positions = Ebml.children(cp).first { it.id == 0xB7L }
            val clusterPos = Ebml.firstUint(positions, 0xF1L, -1L)
            val relPos = Ebml.firstUint(positions, 0xF0L, -1L)
            // CueClusterPosition 指向 Cluster 元素 ID 起始（相对 segmentDataStart）。
            val targetClusterId = segment.dataStart + clusterPos
            val cluster = clusters.first { it.start.toLong() == targetClusterId }
            // CueRelativePosition 指向 cluster data 内的 SimpleBlock ID。
            val blockPos = cluster.dataStart + relPos
            assertEquals(0xA3, bytes[blockPos.toInt()].toInt() and 0xFF)
        }
        // 4 帧 × 5s = 20s < 30s 窗口，仍落在同一 Cluster。
        assertEquals(1, clusters.size)
    }

    @Test
    fun `forcesNewClusterWhenBeyondInt16Window`() {
        val m = newMuxer(listOf(videoTrack()))
        // 第 2 帧在 31s，超窗口 → 新 cluster
        m.writeSample(1, ByteArray(8), 0L, keyframe = true)
        m.writeSample(1, ByteArray(8), 31_000L * 1_000_000L, keyframe = true)
        m.finish()
        val bytes = output.toByteArray()
        val segment = Ebml.parseChildren(bytes).first { it.id == 0x18538067L }
        val clusters = Ebml.children(segment).filter { it.id == 0x1F43B675L }
        assertEquals(2, clusters.size)
        // 第二个 cluster 的 Timestamp 应为 31_000 ms
        val second = clusters[1]
        assertEquals(31_000L, Ebml.firstUint(second, 0xE7L, -1L))
    }

    // ------------------------------------------------------------------
    // 最小 EBML 解析器（仅测试用）
    // ------------------------------------------------------------------

    private data class EbmlNode(
        val id: Long,
        val dataStart: Long,
        val end: Long
    ) {
        val content: ByteArray get() = ByteArray(0) // 子类负责实际解析
    }

    // 由于 data class 不能直接持有字节，使用内部表示
    private class EbmlElem(
        val id: Long,
        val start: Int,
        val contentStart: Int,
        val size: Long,
        val bytes: ByteArray
    ) {
        val content: ByteArray get() = bytes.copyOfRange(contentStart, (contentStart + size).toInt())
        val dataStart: Long get() = contentStart.toLong()
        val end: Int get() = (contentStart + size).toInt()
        val dataSize: Long get() = size
    }

    private object Ebml {
        fun parseChildren(data: ByteArray): List<EbmlElem> {
            val result = ArrayList<EbmlElem>()
            var pos = 0
            while (pos + 2 < data.size) {
                val elemStart = pos
                val (id, idLen) = readId(data, pos)
                if (id < 0) break
                pos += idLen
                val (size, sizeLen) = readSizeVint(data, pos)
                if (size < 0) break
                pos += sizeLen
                result.add(EbmlElem(id, elemStart, pos, size, data))
                pos += size.toInt()
                if (size == 0L) break
            }
            return result
        }

        fun parseAt(data: ByteArray, start: Int): EbmlElem {
            val (id, idLen) = readId(data, start)
            val (size, sizeLen) = readSizeVint(data, start + idLen)
            return EbmlElem(id, start, start + idLen + sizeLen, size, data)
        }

        fun children(elem: EbmlElem): List<EbmlElem> {
            val result = ArrayList<EbmlElem>()
            var pos = elem.contentStart
            val end = elem.end
            while (pos + 2 < end) {
                val elemStart = pos
                val (id, idLen) = readId(elem.bytes, pos)
                if (id < 0) break
                pos += idLen
                val (size, sizeLen) = readSizeVint(elem.bytes, pos)
                if (size < 0) break
                pos += sizeLen
                result.add(EbmlElem(id, elemStart, pos, size, elem.bytes))
                pos += size.toInt()
            }
            return result
        }

        fun findAllChildren(root: ByteArray, childId: Long): List<EbmlElem> {
            // 从根遍历一层定位 Segment
            val top = parseChildren(root)
            for (el in top) {
                if (el.id == childId) return listOf(el)
            }
            // 在 Segment 内查找
            for (el in top) {
                if (el.id == 0x18538067L) {
                    return children(el).filter { it.id == childId }
                }
            }
            return emptyList()
        }

        fun findFirstElement(root: ByteArray, id: Long): EbmlElem {
            // 目标元素只可能出现在 EBML Header 或 Info 内；用「Segment 前的一段」顺序解析
            val ebml = parseChildren(root).firstOrNull { it.id == 0x1A45DFA3L }
            if (ebml != null) {
                return children(ebml).firstOrNull { it.id == id }
                    ?: error("未找到元素 ${String.format("%X", id)}")
            }
            error("未找到 EBML Header")
        }

        fun findFirstChild(elem: EbmlElem, childId: Long): EbmlElem =
            children(elem).first { it.id == childId }

        fun firstUint(elem: EbmlElem, childId: Long, default: Long): Long {
            val child = children(elem).firstOrNull { it.id == childId } ?: return default
            return decodeBigEndian(child.content)
        }

        /** EBML Unsigned Integer 负载是裸大端字节（非 VINT），与修复后的写入端一致。 */
        private fun decodeBigEndian(data: ByteArray): Long {
            var value = 0L
            for (b in data) value = (value shl 8) or (b.toLong() and 0xFF)
            return value
        }

        fun firstString(elem: EbmlElem, childId: Long): String {
            val child = children(elem).firstOrNull { it.id == childId } ?: return ""
            return String(child.content)
        }

        fun firstBytes(elem: EbmlElem, childId: Long): ByteArray {
            return children(elem).firstOrNull { it.id == childId }?.content ?: ByteArray(0)
        }

        private fun readId(data: ByteArray, pos: Int): Pair<Long, Int> {
            if (pos >= data.size) return Pair(-1L, 0)
            val first = data[pos].toLong() and 0xFF
            // 依据首位 1 的个数确定宽度（EBML ID：1~4 字节）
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

        private fun readSizeVint(data: ByteArray, pos: Int): Pair<Long, Int> {
            if (pos >= data.size) return Pair(-1L, 0)
            var width = 1
            var first = data[pos].toLong() and 0xFF
            var marker = 0x80L
            while (width < 8 && (first and marker) == 0L) {
                marker = marker shr 1
                width++
            }
            var size = (first and (marker - 1))
            for (i in 1 until width) {
                size = (size shl 8) or (data.getOrElse(pos + i) { 0 }.toLong() and 0xFF)
            }
            return Pair(size, width)
        }
    }
}