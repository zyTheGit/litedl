package com.litedl.app.muxer

import java.io.ByteArrayOutputStream

/**
 * Android `MediaMuxer` 与 `SimpleMkvMuxer` 的编解码器参数（CSD）及样本分帧转换器。
 *
 * 关键区别（根治真机 MP4 `-1007` / `Error during stop()` 的核心）：
 * - Android `MediaMuxer`（`MPEG4Writer`）：
 *   - H.264 要求 `csd-0` = Annex-B SPS、`csd-1` = Annex-B PPS，样本保持 Annex-B；
 *   - H.265 要求 `csd-0` = Annex-B `VPS + SPS + PPS`，样本保持 Annex-B；
 *   - AAC 要求 `csd-0` = 2 字节 AudioSpecificConfig。
 * - `SimpleMkvMuxer`：要求 `CodecPrivate` 为 `avcC` / `hvcC` / `ASC`，视频样本为 4 字节长度前缀。
 *
 * 纯 Kotlin 实现（零 Android 依赖），便于 JVM 单测直接覆盖。
 */
object MuxCodecConfig {

    const val MIME_H264 = "video/avc"
    const val MIME_H265 = "video/hevc"
    const val MIME_AAC = "audio/mp4a-latm"

    data class Mp4Csd(
        val csd0: ByteArray,
        val csd1: ByteArray? = null
    )

    fun buildMp4Csd(
        mimeType: String,
        initData: List<ByteArray>,
        sampleRate: Int = 0,
        channelCount: Int = 0
    ): Mp4Csd {
        if (initData.isEmpty() && mimeType != MIME_AAC) {
            throw IllegalStateException("缺少解码器参数（csd-0），无法封装 MP4")
        }
        return when (mimeType) {
            MIME_H264 -> {
                val ps = resolveH264ParamSets(initData)
                if (ps.sps.isEmpty() || ps.pps.isEmpty()) {
                    Mp4Csd(csd0 = toAnnexB(initData))
                } else {
                    Mp4Csd(csd0 = toAnnexB(ps.sps), csd1 = toAnnexB(ps.pps))
                }
            }
            MIME_H265 -> {
                val ps = resolveH265ParamSets(initData)
                val combined = ps.vps + ps.sps + ps.pps
                Mp4Csd(
                    csd0 = if (combined.isNotEmpty()) toAnnexB(combined) else toAnnexB(initData)
                )
            }
            MIME_AAC -> {
                val asc = initData.firstOrNull { isPlausibleAsc(it) }
                    ?: AnnexBConverter.buildAacAsc(sampleRate, channelCount)
                    ?: throw IllegalStateException("无法构造 AAC 参数集（采样率 $sampleRate 不支持）")
                Mp4Csd(csd0 = asc)
            }
            else -> Mp4Csd(csd0 = initData[0])
        }
    }

    fun buildMkvCodecPrivate(
        mimeType: String,
        initData: List<ByteArray>,
        sampleRate: Int = 0,
        channelCount: Int = 0
    ): ByteArray {
        if (initData.isEmpty() && mimeType != MIME_AAC) {
            throw IllegalStateException("缺少解码器参数（CodecPrivate），无法封装 MKV")
        }
        return when (mimeType) {
            MIME_H264 -> {
                if (initData.size == 1 && !AnnexBConverter.isAnnexB(initData[0])) {
                    initData[0]
                } else {
                    val ps = AnnexBConverter.collectParamSets(toAnnexB(initData), h265 = false)
                    AnnexBConverter.buildAvcC(ps.sps, ps.pps)
                }
            }
            MIME_H265 -> {
                if (initData.size == 1 && !AnnexBConverter.isAnnexB(initData[0])) {
                    initData[0]
                } else {
                    val ps = AnnexBConverter.collectParamSets(toAnnexB(initData), h265 = true)
                    AnnexBConverter.buildHvcC(ps.vps, ps.sps, ps.pps)
                }
            }
            MIME_AAC -> {
                val asc = initData.firstOrNull { isPlausibleAsc(it) }
                asc ?: AnnexBConverter.buildAacAsc(sampleRate, channelCount)
                    ?: throw IllegalStateException("无法构造 AAC 参数集（采样率 $sampleRate 不支持）")
            }
            else -> initData[0]
        }
    }

    fun normalizeVideoSampleForMp4(
        data: ByteArray,
        fromLengthPrefixed: Boolean
    ): ByteArray {
        // 来自 MKV/fMP4 的样本恒为 4 字节长度前缀；不能用 isAnnexB 猜，
        // 否则首 NAL 长度为 256..511 字节（前缀 00 00 01 XX）会被误判成 3 字节起始码。
        if (!fromLengthPrefixed) return AnnexBConverter.canonicalizeAnnexB4(data)
        return AnnexBConverter.lengthPrefixedToAnnexB(data)
    }

    fun normalizeVideoSampleForMkv(
        data: ByteArray,
        fromAnnexB: Boolean
    ): ByteArray {
        if (!fromAnnexB) return data
        return AnnexBConverter.annexBToLengthPrefixed(data)
    }

    fun extractAvcParamSetsFromAvcC(avcC: ByteArray): AnnexBConverter.ParamSets {
        if (avcC.size < 7 || (avcC[0].toInt() and 0xFF) != 1) {
            return AnnexBConverter.ParamSets()
        }
        val spsList = ArrayList<ByteArray>(2)
        val ppsList = ArrayList<ByteArray>(2)
        var pos = 5
        val numSps = avcC[pos].toInt() and 0x1F
        pos++
        for (i in 0 until numSps) {
            if (pos + 2 > avcC.size) return AnnexBConverter.ParamSets()
            val len = ((avcC[pos].toInt() and 0xFF) shl 8) or (avcC[pos + 1].toInt() and 0xFF)
            pos += 2
            if (len <= 0 || pos + len > avcC.size) return AnnexBConverter.ParamSets()
            spsList.add(avcC.copyOfRange(pos, pos + len))
            pos += len
        }
        if (pos >= avcC.size) return AnnexBConverter.ParamSets(sps = spsList)
        val numPps = avcC[pos].toInt() and 0xFF
        pos++
        for (i in 0 until numPps) {
            if (pos + 2 > avcC.size) break
            val len = ((avcC[pos].toInt() and 0xFF) shl 8) or (avcC[pos + 1].toInt() and 0xFF)
            pos += 2
            if (len <= 0 || pos + len > avcC.size) break
            ppsList.add(avcC.copyOfRange(pos, pos + len))
            pos += len
        }
        return AnnexBConverter.ParamSets(sps = spsList, pps = ppsList)
    }

    fun extractHevcParamSetsFromHvcC(hvcC: ByteArray): AnnexBConverter.ParamSets {
        if (hvcC.size < 23 || (hvcC[0].toInt() and 0xFF) != 1) {
            return AnnexBConverter.ParamSets()
        }
        val vps = ArrayList<ByteArray>(1)
        val sps = ArrayList<ByteArray>(1)
        val pps = ArrayList<ByteArray>(1)
        var pos = 22
        val numArrays = hvcC[pos].toInt() and 0xFF
        pos++
        for (a in 0 until numArrays) {
            if (pos + 3 > hvcC.size) break
            val nalType = hvcC[pos].toInt() and 0x3F
            pos++
            val numNalus = ((hvcC[pos].toInt() and 0xFF) shl 8) or (hvcC[pos + 1].toInt() and 0xFF)
            pos += 2
            for (n in 0 until numNalus) {
                if (pos + 2 > hvcC.size) break
                val len = ((hvcC[pos].toInt() and 0xFF) shl 8) or (hvcC[pos + 1].toInt() and 0xFF)
                pos += 2
                if (len <= 0 || pos + len > hvcC.size) break
                val nal = hvcC.copyOfRange(pos, pos + len)
                pos += len
                when (nalType) {
                    AnnexBConverter.NAL_TYPE_VPS_HEVC -> vps.add(nal)
                    AnnexBConverter.NAL_TYPE_SPS_HEVC -> sps.add(nal)
                    AnnexBConverter.NAL_TYPE_PPS_HEVC -> pps.add(nal)
                }
            }
        }
        return AnnexBConverter.ParamSets(vps = vps, sps = sps, pps = pps)
    }

    fun toAnnexB(nals: List<ByteArray>): ByteArray {
        val out = ByteArrayOutputStream(256)
        for (nal in nals) {
            if (nal.isEmpty()) continue
            val start = AnnexBConverter.findStartCode(nal, 0)
            val payload = if (start >= 0) {
                val markerLen = if (start + 3 < nal.size &&
                    nal[start].toInt() == 0 &&
                    nal[start + 1].toInt() == 0 &&
                    nal[start + 2].toInt() == 0 &&
                    nal[start + 3].toInt() == 1
                ) 4 else 3
                nal.copyOfRange(start + markerLen, nal.size)
            } else {
                nal
            }
            out.write(byteArrayOf(0, 0, 0, 1))
            out.write(payload)
        }
        return out.toByteArray()
    }

    fun isPlausibleAsc(asc: ByteArray): Boolean {
        if (asc.size < 2) return false
        val profile = (asc[0].toInt() and 0xFF) shr 3
        val freqIndex = (((asc[0].toInt() and 0x07) shl 1) or ((asc[1].toInt() and 0x80) shr 7)) and 0x0F
        val channel = (asc[1].toInt() and 0x78) shr 3
        return profile in 1..5 && freqIndex < 13 && channel in 1..7
    }

    private fun resolveH264ParamSets(initData: List<ByteArray>): AnnexBConverter.ParamSets {
        if (initData.size == 1 && !AnnexBConverter.isAnnexB(initData[0])) {
            val fromBox = extractAvcParamSetsFromAvcC(initData[0])
            if (!fromBox.isEmpty) return fromBox
        }
        return AnnexBConverter.collectParamSets(toAnnexB(initData), h265 = false)
    }

    private fun resolveH265ParamSets(initData: List<ByteArray>): AnnexBConverter.ParamSets {
        if (initData.size == 1 && !AnnexBConverter.isAnnexB(initData[0])) {
            val fromBox = extractHevcParamSetsFromHvcC(initData[0])
            if (!fromBox.isEmpty) return fromBox
        }
        return AnnexBConverter.collectParamSets(toAnnexB(initData), h265 = true)
    }
}
