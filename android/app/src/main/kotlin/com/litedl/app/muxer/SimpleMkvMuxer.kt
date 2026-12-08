package com.litedl.app.muxer

import java.io.ByteArrayOutputStream
import java.io.RandomAccessFile
import java.nio.charset.StandardCharsets

/**
 * 轻量纯 Kotlin Matroska 封装器（零 FFmpeg、零 Android 依赖）。
 *
 * 按 Matroska/EBML 规范写入：
 *   EBML Header → Segment{ Info → Tracks → Cluster(SimpleBlock) × N → Cues }
 *
 * 关键设计：
 * - Segment 与各 Cluster 通过「预留 8 字节 VINT → 结束 Seek 回填」写大小，因此输出必须
 *   可随机寻址（[MkvSeekableOutput]），由上层写成临时文件后再落 MediaStore；
 * - 每 [maxClusterTimeMs] 自动开启新 Cluster，避免 SimpleBlock 的 int16 相对时间戳溢出；
 * - Cues 记录每个关键帧（SimpleBlock keyframe 位）位置，保证进度条可精确拖动；
 * - 视频负载使用 4 字节长度前缀 NAL（AVCC 格式），与 CodecPrivate(avcC/hvcC) 的
 *   lengthSizeMinusOne=3 一致；音频（A_AAC）负载为裸 AAC 帧。
 *
 * 时间戳单位为纳秒，内部换算为 1 ms（默认 TimestampScale）时间刻度。
 */
class SimpleMkvMuxer(
    out: MkvSeekableOutput,
    tracks: List<MkvTrack>,
    private val maxClusterTimeMs: Int = 30_000
) {
    private val trackList = tracks.sortedBy { it.trackNumber }

    /** 当前写入目标；嵌套子元素时临时切换到内存缓冲。 */
    private var current: MkvSeekableOutput = out

    private var segmentSizePos = 0L
    private var segmentDataStart = 0L
    private var clusterSizePos = 0L
    private var clusterDataPos = 0L
    /** Cluster 元素（含 ID + Size 头）相对 segmentDataStart 的起始偏移，供 Cue 定位。 */
    private var clusterStartPos = 0L
    private var clusterTimecodeMs = 0L
    private var clusterOpen = false
    private val cuePoints = ArrayList<CuePoint>()
    private var headerReady = false
    /** SeekHead 里 Cues 位置字段（8 字节定宽）的绝对偏移，finish 时回填。 */
    private var cuesSeekPos = 0L
    /** Info 里 Duration 字段（8 字节定宽 double）的绝对偏移，finish 时回填。 */
    private var durationPos = 0L
    /** 已写入样本的最大时间戳（ms），用于推算 Segment 总时长。 */
    private var maxTsMs = 0L

    private data class CuePoint(
        val timeMs: Long,
        val clusterPos: Long,
        val relativePos: Long
    )

    /** 写入 EBML 头 + Segment 头 + Info + Tracks。仅调用一次。 */
    fun writeHeader() {
        writeElem(0x1A45DFA3L) { emitEbmlHeader() }
        // Segment
        writeId(0x18538067L)
        segmentSizePos = current.position()
        writeSize(0L, width = 8) // 占位，finish 回填
        segmentDataStart = current.position()
        writeSeekHead()
        writeInfo()
        writeTracks()
        headerReady = true
    }

    /**
     * 写入一个 SimpleBlock。
     * @param trackIndex 基于 1 的轨道号。
     * @param data 已按 CodecPrivate 约定封装的负载（H.264/265 为 4 字节长度前缀，AAC 为裸帧）。
     * @param timestampNs 展示时间戳（纳秒）。
     * @param keyframe 是否关键帧（视频 I 帧 / 音频恒为 true）。
     */
    fun writeSample(trackIndex: Int, data: ByteArray, timestampNs: Long, keyframe: Boolean) {
        require(headerReady) { "请先调用 writeHeader()" }
        check(trackList.any { it.trackNumber == trackIndex }) { "未知轨道号 $trackIndex" }
        require(data.isNotEmpty()) { "空样本不应写入" }

        val tsMs = timestampNs / 1_000_000
        if (tsMs > maxTsMs) maxTsMs = tsMs
        if (!clusterOpen || tsMs - clusterTimecodeMs > maxClusterTimeMs) {
            closeCluster()
            openCluster(tsMs)
        }
        val relativeMs = (tsMs - clusterTimecodeMs).coerceIn(0L, 0x7FFF)
        val blockAbsPos = current.position()

        val trackVint = encodeVint(trackIndex.toLong())
        val payloadSize = trackVint.size + 2 + 1 + data.size
        writeId(0xA3L)
        writeSize(payloadSize.toLong())
        current.writeBytes(trackVint)
        writeInt16(relativeMs.toInt())
        current.writeByte(if (keyframe) 0x80 else 0x00)
        current.writeBytes(data)

        // 仅视频轨关键帧写入 Cues：音频帧的 keyframe 位不代表可定位的关键帧。
        if (keyframe && trackList.first { it.trackNumber == trackIndex }.trackType ==
            SimpleMkvMuxer.MkvTrackType.VIDEO
        ) {
            cuePoints.add(
                CuePoint(
                    timeMs = tsMs,
                    clusterPos = clusterStartPos - segmentDataStart,
                    relativePos = blockAbsPos - clusterDataPos
                )
            )
        }
    }

    /** 收尾：关闭 Cluster、写 Cues、回填 Segment 大小并刷盘。 */
    fun finish() {
        closeCluster()
        // Duration = 最后样本时间戳 + 一帧时长（拿不到则取最后一帧时间戳）。
        val tailMs = trackList.maxOfOrNull { it.defaultDurationNs }?.div(1_000_000L) ?: 0L
        patchUint(cuesSeekPos, current.position() - segmentDataStart, width = 8)
        patchFloat(durationPos, (maxTsMs + tailMs).toDouble(), width = 8)
        writeCues()
        val segmentSize = current.position() - segmentDataStart
        patchSize(segmentSizePos, segmentSize)
        current.flush()
    }

    // ---------------- Segment 内容 ----------------

    private fun openCluster(timeMs: Long) {
        clusterStartPos = current.position()
        writeId(0x1F43B675L) // Cluster
        clusterSizePos = current.position()
        writeSize(0L, width = 8) // 占位，closeCluster 回填
        clusterDataPos = current.position()
        clusterTimecodeMs = timeMs
        clusterOpen = true
        writeUintElem(0xE7L, timeMs) // Timestamp
    }

    private fun closeCluster() {
        if (!clusterOpen) return
        val size = current.position() - clusterDataPos
        patchSize(clusterSizePos, size)
        clusterOpen = false
    }

    /**
     * 写 Segment 首个子元素 SeekHead：只索引 Cues，位置在 [finish] 时回填。
     *
     * 没有 SeekHead 时，MatroskaExtractor 在读到 Cluster 时还不知道 Cues 在哪，
     * 会把 SeekMap 定为 Unseekable（进度条无法拖动）。元素长度因此固定为 26 字节：
     * SeekHead(4+1+21) → Seek(2+1+18) → SeekID(2+1+4) + SeekPosition(2+1+8)。
     */
    private fun writeSeekHead() {
        writeId(0x114D9B74L)
        writeSize(21L)
        writeId(0x4DBBL)
        writeSize(18L)
        writeId(0x53ABL) // SeekID
        writeSize(4L)
        writeId(0x1C53BB6BL) // Cues
        writeId(0x53ACL) // SeekPosition
        writeSize(8L)
        cuesSeekPos = current.position()
        current.writeBytes(ByteArray(8))
    }

    /**
     * Info 固定 37 字节负载（MuxingApp 13 + WritingApp 13 + Duration 11）。
     * Duration 先写 8 字节占位、[finish] 回填（单位 = TimestampScale，即毫秒）；
     * 缺 Duration 时 MatroskaExtractor 会把 SeekMap 定为 Unseekable，进度条无法拖动。
     */
    private fun writeInfo() {
        writeId(0x1549A966L)
        writeSize(37L)
        writeStringElem(0x4D80L, "LiteDL/1.0") // MuxingApp
        writeStringElem(0x5741L, "LiteDL/1.0") // WritingApp
        writeId(0x4489L) // Duration
        writeSize(8L)
        durationPos = current.position()
        current.writeBytes(ByteArray(8))
    }

    private fun writeTracks() {
        writeElem(0x1654AE6BL) { // Tracks
            for (track in trackList) {
                writeElem(0xAEL) { // TrackEntry
                    writeUintElem(0xD7L, track.trackNumber.toLong()) // TrackNumber
                    writeUintElem(0x73C5L, track.uid) // TrackUID
                    writeUintElem(0x83L, track.trackType.ebmlValue.toLong()) // TrackType
                    writeStringElem(0x86L, track.codecId) // CodecID
                    if (track.codecPrivate.isNotEmpty()) {
                        writeBytesElem(0x63A2L, track.codecPrivate) // CodecPrivate
                    }
                    // DefaultDuration 是 TrackEntry 的直接子元素（不在 Video 下）。
                    if (track.defaultDurationNs > 0L) {
                        writeUintElem(0x23E383L, track.defaultDurationNs)
                    }
                    if (track.trackType == SimpleMkvMuxer.MkvTrackType.VIDEO) {
                        writeElem(0xE0L) { // Video
                            writeUintElem(0xB0L, track.width.toLong()) // PixelWidth
                            // Matroska PixelHeight = 0xBA（0xB1 不是规范元素：Media3
                            // MatroskaExtractor 会忽略它，回读得到 height=-1）。
                            writeUintElem(0xBAL, track.height.toLong()) // PixelHeight
                        }
                    } else {
                        writeElem(0xE1L) { // Audio
                            writeFloatElem(0xB5L, track.sampleRate.toDouble()) // SamplingFrequency
                            writeUintElem(0x9FL, track.channels.toLong()) // Channels
                        }
                    }
                    writeStringElem(0x22B59CL, track.language) // Language
                }
            }
        }
    }

    private fun writeCues() {
        // Cue 索引目标为视频轨（关键帧只可能出现在视频轨）
        val videoTrackNumber = trackList
            .firstOrNull { it.trackType == SimpleMkvMuxer.MkvTrackType.VIDEO }
            ?.trackNumber ?: 1
        writeElem(0x1C53BB6BL) { // Cues（规范 ID）
            for (cue in cuePoints) {
                writeElem(0xBBL) { // CuePoint
                    writeUintElem(0xB3L, cue.timeMs) // CueTime
                    writeElem(0xB7L) { // CueTrackPositions
                        writeUintElem(0xF7L, videoTrackNumber.toLong()) // CueTrack
                        writeUintElem(0xF1L, cue.clusterPos) // CueClusterPosition
                        writeUintElem(0xF0L, cue.relativePos) // CueRelativePosition
                    }
                }
            }
        }
    }

    // ---------------- EBML 编码 ----------------

    /** 将子元素写入内存缓冲，随后以 `ID + size + payload` 输出到当前目标。 */
    private inline fun writeElem(id: Long, crossinline block: () -> Unit) {
        val buffer = ByteArrayMkvOutput()
        val saved = current
        current = buffer
        try {
            block()
        } finally {
            current = saved
        }
        val payload = buffer.toByteArray()
        writeId(id)
        writeSize(payload.size.toLong())
        current.writeBytes(payload)
    }

    private fun emitEbmlHeader() {
        writeUintElem(0x4286L, 1L) // EBMLVersion
        writeUintElem(0x42F7L, 1L) // EBMLReadVersion
        writeUintElem(0x42F2L, 4L) // EBMLMaxIDLength
        writeUintElem(0x42F3L, 8L) // EBMLMaxSizeLength
        writeStringElem(0x42A2L, "matroska") // DocType
        writeUintElem(0x4287L, 4L) // DocTypeVersion
        writeUintElem(0x4285L, 2L) // DocTypeReadVersion
    }

    private fun writeId(id: Long) {
        when {
            id <= 0xFF -> current.writeByte(id.toInt() and 0xFF)
            id <= 0xFFFF -> {
                current.writeByte(((id shr 8) and 0xFF).toInt())
                current.writeByte((id and 0xFF).toInt())
            }
            id <= 0xFFFFFF -> {
                current.writeByte(((id shr 16) and 0xFF).toInt())
                current.writeByte(((id shr 8) and 0xFF).toInt())
                current.writeByte((id and 0xFF).toInt())
            }
            else -> {
                current.writeByte(((id shr 24) and 0xFF).toInt())
                current.writeByte(((id shr 16) and 0xFF).toInt())
                current.writeByte(((id shr 8) and 0xFF).toInt())
                current.writeByte((id and 0xFF).toInt())
            }
        }
    }

    private fun writeSize(value: Long, width: Int = vintWidth(value)) {
        current.writeBytes(encodeVintFixed(value, width))
    }

    private fun patchSize(pos: Long, value: Long, width: Int = 8) {
        val saved = current.position()
        current.seek(pos)
        current.writeBytes(encodeVintFixed(value, width))
        current.seek(saved)
    }

    /** 回填定宽的 EBML Unsigned Integer（裸大端，非 VINT）。 */
    private fun patchUint(pos: Long, value: Long, width: Int) {
        val payload = ByteArray(width)
        var v = value
        for (i in width - 1 downTo 0) {
            payload[i] = (v and 0xFF).toByte()
            v = v ushr 8
        }
        val saved = current.position()
        current.seek(pos)
        current.writeBytes(payload)
        current.seek(saved)
    }

    /** 回填定宽的 EBML Float（大端 IEEE-754）。 */
    private fun patchFloat(pos: Long, value: Double, width: Int) {
        val payload = ByteArray(width)
        var bits = java.lang.Double.doubleToLongBits(value)
        for (i in width - 1 downTo 0) {
            payload[i] = (bits and 0xFF).toByte()
            bits = bits shr 8
        }
        val saved = current.position()
        current.seek(pos)
        current.writeBytes(payload)
        current.seek(saved)
    }

    /**
     * EBML Unsigned Integer 负载必须是裸大端无符号字节（RFC 8794 §11.2），
     * 不能带 VINT 标记位——只有 Element ID 与 Size 才使用 VINT 编码。
     * 使用最短表示：value=1 → 0x01，1920 → 0x07 0x80。
     */
    private fun writeUintElem(id: Long, value: Long) {
        require(value >= 0) { "EBML uint 不能为负: $value" }
        val payload = encodeUnsignedBigEndian(value)
        writeId(id)
        writeSize(payload.size.toLong())
        current.writeBytes(payload)
    }

    private fun encodeUnsignedBigEndian(value: Long): ByteArray {
        if (value == 0L) return byteArrayOf(0)
        var n = value
        val reversed = ArrayList<Byte>(8)
        while (n > 0L) {
            reversed.add((n and 0xFF).toByte())
            n = n ushr 8
        }
        return ByteArray(reversed.size) { i -> reversed[reversed.size - 1 - i] }
    }

    private fun writeBytesElem(id: Long, bytes: ByteArray) {
        writeId(id)
        writeSize(bytes.size.toLong())
        current.writeBytes(bytes)
    }

    private fun writeStringElem(id: Long, value: String) {
        writeBytesElem(id, value.toByteArray(StandardCharsets.UTF_8))
    }

    private fun writeFloatElem(id: Long, value: Double) {
        val payload = ByteArray(8)
        var bits = java.lang.Double.doubleToLongBits(value)
        for (i in 7 downTo 0) {
            payload[i] = (bits and 0xFF).toByte()
            bits = bits shr 8
        }
        writeBytesElem(id, payload)
    }

    private fun writeInt16(value: Int) {
        current.writeByte((value shr 8) and 0xFF)
        current.writeByte(value and 0xFF)
    }

    private fun vintWidth(value: Long): Int {
        // w 字节 VINT 最大有效值为 2^(7w) - 2：全 1 在 EBML 中表示「未知长度」。
        // 1 字节时为 0x7E（0x7F 会写成 0xFF），2 字节为 0x3FFE，依此类推。
        var width = 1
        while (width < 8 && value > (1L shl (7 * width)) - 2L) {
            width++
        }
        return width
    }

    private fun encodeVint(value: Long): ByteArray = encodeVintFixed(value, vintWidth(value))

    private fun encodeVintFixed(value: Long, width: Int): ByteArray {
        require(width in 1..8) { "VINT 宽度越界: $width" }
        val marker = (0x80 shr (width - 1)).toInt()
        val bytes = ByteArray(width)
        var v = value
        for (i in width - 1 downTo 1) {
            bytes[i] = (v and 0xFF).toByte()
            v = v shr 8
        }
        bytes[0] = (marker.toLong() or (v and 0xFF)).toByte()
        return bytes
    }

    // ---------------- 轨道模型 ----------------

    data class MkvTrack(
        val trackNumber: Int, // 1-based
        val trackType: MkvTrackType,
        val codecId: String,
        val codecPrivate: ByteArray = ByteArray(0),
        val width: Int = 0,
        val height: Int = 0,
        val sampleRate: Int = 0,
        val channels: Int = 0,
        val defaultDurationNs: Long = 0L,
        val language: String = "und"
    ) {
        val uid: Long get() = 0x10000000L + trackNumber.toLong() * 7919L

        companion object {
            const val CODEC_AVC = "V_MPEG4/ISO/AVC"
            const val CODEC_HEVC = "V_MPEGH/ISO/HEVC"
            const val CODEC_AAC = "A_AAC"
        }
    }

    enum class MkvTrackType(val ebmlValue: Int) {
        VIDEO(1),
        AUDIO(2)
    }
}

/** 可随机寻址的字节输出，供 [SimpleMkvMuxer] 回填长度。 */
abstract class MkvSeekableOutput : AutoCloseable {
    abstract fun position(): Long
    abstract fun seek(pos: Long)
    abstract fun writeBytes(bytes: ByteArray, off: Int, len: Int)
    abstract fun writeByte(b: Int)
    abstract fun flush()

    fun writeBytes(bytes: ByteArray) = writeBytes(bytes, 0, bytes.size)
}

/** 内存实现（供单元测试校验）。 */
class ByteArrayMkvOutput(private val initialCapacity: Int = 4096) : MkvSeekableOutput() {
    private var data = ByteArray(initialCapacity)
    private var len = 0L
    private var pos = 0L

    fun toByteArray(): ByteArray = data.copyOf(len.toInt())
    fun size(): Long = len

    override fun position(): Long = pos

    override fun seek(target: Long) {
        require(target >= 0) { "seek 越界: $target" }
        pos = target
        if (target > len) len = target
    }

    override fun writeByte(b: Int) {
        ensure(pos + 1)
        data[pos.toInt()] = (b and 0xFF).toByte()
        pos++
        len = maxOf(len, pos)
    }

    override fun writeBytes(bytes: ByteArray, off: Int, count: Int) {
        if (count <= 0) return
        ensure(pos + count)
        bytes.copyInto(data, pos.toInt(), off, off + count)
        pos += count
        len = maxOf(len, pos)
    }

    private fun ensure(required: Long) {
        if (required > data.size) {
            var cap = data.size
            while (cap < required) cap = (cap * 3) / 2
            data = data.copyOf(cap)
        }
    }

    override fun flush() {}
    override fun close() {}
}

/** 文件实现：带 64KB 内存写缓冲，减少高频小写入系统调用。 */
class FileMkvOutput(file: java.io.File) : MkvSeekableOutput() {
    private val raf = RandomAccessFile(file, "rw")
    private val buf = ByteArray(64 * 1024)
    private var bufLen = 0

    private fun flushBuffer() {
        if (bufLen > 0) {
            raf.write(buf, 0, bufLen)
            bufLen = 0
        }
    }

    override fun position(): Long = raf.filePointer + bufLen

    override fun seek(pos: Long) {
        flushBuffer()
        raf.seek(pos)
    }

    override fun writeByte(b: Int) {
        if (bufLen >= buf.size) flushBuffer()
        buf[bufLen++] = b.toByte()
    }

    override fun writeBytes(bytes: ByteArray, off: Int, len: Int) {
        if (len <= 0) return
        if (len >= buf.size) {
            flushBuffer()
            raf.write(bytes, off, len)
            return
        }
        if (bufLen + len > buf.size) {
            flushBuffer()
        }
        System.arraycopy(bytes, off, buf, bufLen, len)
        bufLen += len
    }

    override fun flush() {
        flushBuffer()
        raf.fd.sync()
    }

    override fun close() {
        runCatching { flushBuffer() }
        raf.close()
    }
}