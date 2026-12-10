package com.litedl.app.muxer

import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer

/**
 * Annex-B / AVCC 码流互转与 H.264（avcC）/ H.265（hvcC）CodecConfig 组装器。
 *
 * 纯 Kotlin 实现，无任何 Android 依赖，便于 JVM 单测：
 * - Annex-B：以 0x000001 / 0x00000001 起始码分帧；
 * - AVCC / 长度前缀：每个 NAL 前写 [lengthSize] 字节大端长度，再跟 NAL 载荷。
 *
 * 输出到 MP4 / MKV 时统一使用 4 字节长度（lengthSizeMinusOne = 3），
 * 与 `SimpleMkvMuxer` 及 Android `MediaMuxer` 的默认约定保持一致。
 */
object AnnexBConverter {

    const val NAL_TYPE_SPS_H264 = 7
    const val NAL_TYPE_PPS_H264 = 8
    const val NAL_TYPE_VPS_HEVC = 32
    const val NAL_TYPE_SPS_HEVC = 33
    const val NAL_TYPE_PPS_HEVC = 34

    /** 默认与 SimpleMkvMuxer / MediaMuxer 对齐：4 字节长度前缀。 */
    const val DEFAULT_LENGTH_SIZE = 4

    data class ParamSets(
        val vps: List<ByteArray> = emptyList(),
        val sps: List<ByteArray> = emptyList(),
        val pps: List<ByteArray> = emptyList()
    ) {
        val isEmpty: Boolean get() = sps.isEmpty() && pps.isEmpty()
    }

    data class AdtsInfo(
        val profile: Int,
        val samplingFrequencyIndex: Int,
        val channelConfig: Int,
        val sampleRate: Int,
        val frameLength: Int
    )

    val AAC_SAMPLE_RATES: IntArray = intArrayOf(
        96000, 88200, 64000, 48000, 44100, 32000,
        24000, 22050, 16000, 12000, 11025, 8000, 7350
    )

    /** 判断 [data] 是否以 Annex-B 起始码开头（兼容 3 字节 00 00 01 与 4 字节 00 00 00 01）。 */
    fun isAnnexB(data: ByteArray): Boolean {
        if (data.size < 3) return false
        if ((data[0].toInt() and 0xFF) != 0 || (data[1].toInt() and 0xFF) != 0) return false
        val third = data[2].toInt() and 0xFF
        if (third == 1) return true
        return third == 0 && data.size >= 4 && (data[3].toInt() and 0xFF) == 1
    }

    /**
     * 查找从 [from] 起的下一个起始码位置（返回 0x000001 或 0x00000001 起始下标）。
     * @return 起始码下标；未找到返回 -1。
     */
    fun findStartCode(data: ByteArray, from: Int): Int {
        var i = from
        val n = data.size
        while (i + 2 < n) {
            if (data[i].toInt() == 0 && data[i + 1].toInt() == 0 && data[i + 2].toInt() == 1) {
                // 4 字节起始码：0x00000001（前一个字节也是 0x00）
                if (i > from && data[i - 1].toInt() == 0) return i - 1
                return i
            }
            i++
        }
        return -1
    }

    private fun startCodeLength(data: ByteArray, pos: Int): Int {
        return if (pos + 3 < data.size &&
            data[pos].toInt() == 0 &&
            data[pos + 1].toInt() == 0 &&
            data[pos + 2].toInt() == 0 &&
            data[pos + 3].toInt() == 1
        ) {
            4
        } else {
            3
        }
    }

    /**
     * 遍历 [data] 中每个完整 NAL（下一个起始码处截断，最后一个 NAL 延伸到末尾）。
     *
     * @param block 回调查看 NAL：包头首字节 [headerByte]、NAL 载荷（含 1 字节头）起始下标
     *              [payloadOffset]、NAL 总长度 [nalLength]（不含起始码）。
     */
    fun forEachNal(
        data: ByteArray,
        block: (headerByte: Int, payloadOffset: Int, nalLength: Int) -> Unit
    ) {
        val starts = ArrayList<Int>(8)
        var pos = findStartCode(data, 0)
        while (pos >= 0) {
            starts.add(pos)
            pos = findStartCode(data, pos + startCodeLength(data, pos))
        }
        for (k in starts.indices) {
            val s = starts[k]
            val markerLen = startCodeLength(data, s)
            val nalOff = s + markerLen
            val end = if (k + 1 < starts.size) starts[k + 1] else data.size
            if (end > nalOff) {
                block(data[nalOff].toInt() and 0xFF, nalOff, end - nalOff)
            }
        }
    }

    /**
     * 将 Annex-B 样本规范化为严格的 4 字节起始码格式（`00 00 00 01` + 非空 NAL）。
     * 过滤空起始码、孤立短包或无起始码脏数据，防止 Android `MPEG4Writer` 在
     * `addMultipleLengthPrefixedSamples_l` 中减法下溢触发 `FORTIFY: write` SIGABRT。
     */
    fun canonicalizeAnnexB4(data: ByteArray): ByteArray {
        if (data.size < 4) return ByteArray(0)
        val out = ByteArrayOutputStream(data.size + 16)
        forEachNal(data) { _, off, len ->
            if (len > 0) {
                out.write(0)
                out.write(0)
                out.write(0)
                out.write(1)
                out.write(data, off, len)
            }
        }
        return out.toByteArray()
    }

    /** H.264 NAL type（低 5 位）。 */
    fun nalTypeH264(headerByte: Int): Int = headerByte and 0x1F

    /** H.265 NAL type（bit 1..6）。 */
    fun nalTypeHevc(headerByte: Int): Int = (headerByte shr 1) and 0x3F

    /** 从 [data]（Annex-B 流）提取参数集。 */
    fun collectParamSets(data: ByteArray, h265: Boolean): ParamSets {
        val vps = ArrayList<ByteArray>()
        val sps = ArrayList<ByteArray>()
        val pps = ArrayList<ByteArray>()
        forEachNal(data) { header, off, len ->
            val type = if (h265) nalTypeHevc(header) else nalTypeH264(header)
            val nal = data.copyOfRange(off, off + len)
            if (h265) {
                when (type) {
                    NAL_TYPE_VPS_HEVC -> vps.add(nal)
                    NAL_TYPE_SPS_HEVC -> sps.add(nal)
                    NAL_TYPE_PPS_HEVC -> pps.add(nal)
                }
            } else {
                when (type) {
                    NAL_TYPE_SPS_H264 -> sps.add(nal)
                    NAL_TYPE_PPS_H264 -> pps.add(nal)
                }
            }
        }
        return ParamSets(vps = vps, sps = sps, pps = pps)
    }

    /** Annex-B → 长度前缀格式（各 NAL 前加 [lengthSize] 字节大端长度）。 */
    fun annexBToLengthPrefixed(data: ByteArray, lengthSize: Int = DEFAULT_LENGTH_SIZE): ByteArray {
        if (!isAnnexB(data)) return data
        val out = ByteArrayOutputStream(data.size + 16)
        forEachNal(data) { _, off, len ->
            writeUInt(out, len, lengthSize)
            out.write(data, off, len)
        }
        return out.toByteArray()
    }

    /** 长度前缀 → Annex-B 格式（各 NAL 前加 0x00000001 起始码）。 */
    fun lengthPrefixedToAnnexB(data: ByteArray, lengthSize: Int = DEFAULT_LENGTH_SIZE): ByteArray {
        val out = ByteArrayOutputStream(data.size + 16)
        var pos = 0
        val n = data.size
        while (pos + lengthSize <= n) {
            var len = 0
            for (i in 0 until lengthSize) {
                len = (len shl 8) or (data[pos + i].toInt() and 0xFF)
            }
            pos += lengthSize
            val realLen = minOf(len, n - pos)
            if (realLen <= 0) break
            out.write(0)
            out.write(0)
            out.write(0)
            out.write(1)
            out.write(data, pos, realLen)
            pos += realLen
        }
        return out.toByteArray()
    }

    /**
     * 组装 H.264 avcC（AVCDecoderConfigurationRecord）。
     *
     * @param spsList / [ppsList] 为去掉起始码的完整 NAL（含 1 字节头部）的列表。
     * @param lengthSizeMinusOne 与输出码流长度前缀对应（本工程统一为 3）。
     */
    fun buildAvcC(
        spsList: List<ByteArray>,
        ppsList: List<ByteArray>,
        lengthSizeMinusOne: Int = 3
    ): ByteArray {
        require(spsList.isNotEmpty()) { "avcC 至少需要一个 SPS" }
        val sps = spsList[0]
        require(sps.size >= 4) { "SPS 过短" }
        val out = ByteArrayOutputStream(32)
        out.write(0x01) // configurationVersion
        out.write(sps[1].toInt() and 0xFF) // profile_idc
        out.write(sps[2].toInt() and 0xFF) // profile_compatibility
        out.write(sps[3].toInt() and 0xFF) // level_idc
        out.write(0xFC or (lengthSizeMinusOne and 0x03)) // 6 reserved + lengthSizeMinusOne
        out.write(0xE0 or (spsList.size and 0x1F)) // 3 reserved + numOfSps
        for (nal in spsList) {
            writeUInt16(out, nal.size)
            out.write(nal)
        }
        out.write(ppsList.size and 0xFF)
        for (nal in ppsList) {
            writeUInt16(out, nal.size)
            out.write(nal)
        }
        return out.toByteArray()
    }

    /**
     * 组装 H.265 hvcC（HEVCDecoderConfigurationRecord）。
     *
     * 除参数集外的字段使用常规默认值（profile=Main、level=3.0、4:2:0 8bit、4 字节长度前缀），
     * 解码器以 VPS/SPS/PPS 为准，这些导出字段仅作辅助提示。
     */
    fun buildHvcC(
        vpsList: List<ByteArray>,
        spsList: List<ByteArray>,
        ppsList: List<ByteArray>,
        generalProfileIdc: Int = 1,
        generalLevelIdc: Int = 30, // HEVC level 3.0
        chromaFormatIdc: Int = 1, // 4:2:0
        bitDepthMinus8: Int = 0, // 8bit
        lengthSizeMinusOne: Int = 3
    ): ByteArray {
        require(spsList.isNotEmpty() && ppsList.isNotEmpty() && vpsList.isNotEmpty()) {
            "hvcC 需要 VPS/SPS/PPS 各至少一个"
        }
        val out = ByteArrayOutputStream(64)
        out.write(0x01) // byte0: configurationVersion
        out.write(generalProfileIdc and 0x1F) // byte1: profile_space(2)=00 tier(1)=0 profile_idc(5)
        // bytes2..5: general_profile_compatibility_flags (32 bit)
        out.write(0)
        out.write(0)
        out.write(0)
        out.write(0)
        // bytes6..11: general_constraint_indicator_flags (48 bit)
        out.write(0)
        out.write(0)
        out.write(0)
        out.write(0)
        out.write(0)
        out.write(0)
        out.write(generalLevelIdc and 0xFF) // byte12: general_level_idc
        out.write(0xF0) // byte13: reserved(4)=1111 + min_spatial_segmentation(12) high(0)
        out.write(0x00) // byte14: min_spatial_segmentation low
        out.write(0xFC) // byte15: reserved(6)=111111 + parallelismType(2)=0
        out.write(0xFC or (chromaFormatIdc and 0x03)) // byte16: reserved(6)=111111 + chroma_format_idc
        out.write(0xF8 or (bitDepthMinus8 and 0x07)) // byte17: reserved(5)=11111 + bit_depth_luma_minus8
        out.write(0xF8 or (bitDepthMinus8 and 0x07)) // byte18: reserved(5)=11111 + bit_depth_chroma_minus8
        out.write(0x00) // byte19: avgFrameRate high
        out.write(0x00) // byte20: avgFrameRate low
        // byte21: constantFrameRate(2)=00 numTemporalLayers(3)=000 temporalIdNested(1)=0 lengthSizeMinusOne(2)=11
        out.write(0x03)
        // numOfArrays
        val arrays = listOf(
            NAL_TYPE_VPS_HEVC to vpsList,
            NAL_TYPE_SPS_HEVC to spsList,
            NAL_TYPE_PPS_HEVC to ppsList
        )
        out.write(arrays.count { it.second.isNotEmpty() } and 0xFF)
        var firstArray = true
        for ((type, nals) in arrays) {
            if (nals.isEmpty()) continue
            // array_completeness 仅对首个数组置 1
            out.write((if (firstArray) 0x80 else 0x00) or (type and 0x3F))
            firstArray = false
            writeUInt16(out, nals.size)
            for (nal in nals) {
                writeUInt16(out, nal.size)
                out.write(nal)
            }
        }
        return out.toByteArray()
    }

    /**
     * 由采样率与声道数生成最小 2 字节 AAC AudioSpecificConfig（仅支持 AAC-LC）。
     * @return ASC 字节；不支持的采样率/声道返回 null。
     */
    fun buildAacAsc(sampleRate: Int, channels: Int, audioObjectType: Int = 2): ByteArray? {
        val freqIndex = AAC_SAMPLE_RATES.indexOf(sampleRate)
        if (freqIndex < 0) return null
        if (channels !in 1..7) return null
        val mpeg4 = audioObjectType and 0x1F // 5 bits
        val freq = freqIndex and 0x0F // 4 bits
        val chan = channels and 0x0F // 4 bits
        val bits = (mpeg4 shl 11) or (freq shl 7) or (chan shl 3)
        return ByteBuffer.allocate(2)
            .put(((bits shr 8) and 0xFF).toByte())
            .put((bits and 0xFF).toByte())
            .array()
    }

    /** 解析 [data] 偏移 [offset] 处的一帧 ADTS 头信息；不足 7 字节或同步字不对返回 null。 */
    fun parseAdtsHeader(data: ByteArray, offset: Int = 0): AdtsInfo? {
        if (data.size - offset < 7) return null
        val b0 = data[offset].toInt() and 0xFF
        val b1 = data[offset + 1].toInt() and 0xFF
        if (b0 != 0xFF || (b1 and 0xF0) != 0xF0) return null
        val b2 = data[offset + 2].toInt() and 0xFF
        val b3 = data[offset + 3].toInt() and 0xFF
        val profile = (b2 shr 6) and 0x03
        val freqIndex = (b2 shr 2) and 0x0F
        // channel_configuration(3)：b2 bit0 为最高位，b3 bit7..6 为低 2 位
        val channelConfig = (((b2 and 0x01) shl 2) or ((b3 and 0xC0) shr 6)) and 0x07
        val sampleRate = AAC_SAMPLE_RATES.getOrElse(freqIndex) { 0 }
        return AdtsInfo(
            profile = profile,
            samplingFrequencyIndex = freqIndex,
            channelConfig = channelConfig,
            sampleRate = sampleRate,
            frameLength = adtsFrameLength(data, offset)
        )
    }

    private fun adtsFrameLength(data: ByteArray, offset: Int): Int {
        if (data.size - offset < 6) return 0
        val b3 = data[offset + 3].toInt() and 0xFF
        val b4 = data[offset + 4].toInt() and 0xFF
        val b5 = data[offset + 5].toInt() and 0xFF
        return ((b3 and 0x0F) shl 11) or (b4 shl 3) or ((b5 shr 5) and 0x07)
    }

    /** 从 ADTS 流中剔除每帧头，返回裸 AAC 帧（供 MKV A_AAC 使用）；非法处截断。 */
    fun stripAdtsFrames(data: ByteArray): ByteArray {
        val out = ByteArrayOutputStream(data.size)
        var pos = 0
        while (pos + 7 <= data.size) {
            val info = parseAdtsHeader(data, pos) ?: break
            val len = info.frameLength
            if (len < 7) break
            val end = pos + len
            if (end > data.size) break
            out.write(data, pos + 7, len - 7)
            pos = end
        }
        return out.toByteArray()
    }

    // ---------- helpers ----------
    private fun writeUInt16(out: java.io.OutputStream, value: Int) {
        out.write((value shr 8) and 0xFF)
        out.write(value and 0xFF)
    }

    private fun writeUInt(out: java.io.OutputStream, value: Int, len: Int) {
        for (i in len - 1 downTo 0) {
            out.write((value shr (i * 8)) and 0xFF)
        }
    }
}