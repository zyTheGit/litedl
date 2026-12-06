package com.litedl.app.muxer

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.assertNull
import org.junit.Test

class AnnexBConverterTest {

    // 合成 H.264 SPS/PPS/P 帧 NAL（结构只需满足 avcC 提取字段）
    private val sps = byteArrayOf(0x67, 0x42, 0x00, 0x1E, 0xE9.toByte(), 0x01, 0x40)
    private val pps = byteArrayOf(0x68, 0xCE.toByte(), 0x38, 0x80.toByte())
    private val idr = byteArrayOf(0x65, 0x88.toByte(), 0x84.toByte(), 0x00, 0x0F, 0x10)
    private val nonIdr = byteArrayOf(0x41, 0x9A.toByte(), 0x04)

    private fun annexB(vararg nals: ByteArray): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        for (n in nals) {
            out.write(byteArrayOf(0, 0, 0, 1))
            out.write(n)
        }
        return out.toByteArray()
    }

    @Test
    fun `detectsAnnexBAndStartCodes`() {
        val data = annexB(sps, pps, idr)
        assertTrue(AnnexBConverter.isAnnexB(data))
        // 3 字节起始码检测（Annex-B 规范允许 0x000001）
        val threeByte = byteArrayOf(0, 0, 1, 0x67.toByte(), 0x42)
        assertEquals(0, AnnexBConverter.findStartCode(threeByte, 0))
        assertEquals(-1, AnnexBConverter.findStartCode(byteArrayOf(1, 2, 3), 0))
    }

    @Test
    fun `collectsH264ParamSets`() {
        val data = annexB(idr, sps, pps, nonIdr)
        val ps = AnnexBConverter.collectParamSets(data, h265 = false)
        assertArrayEquals(sps, ps.sps[0])
        assertArrayEquals(pps, ps.pps[0])
        assertFalse(ps.isEmpty)
    }

    @Test
    fun `annexBToLengthPrefixedRoundTrip`() {
        val annexB = annexB(sps, pps, idr, nonIdr)
        val lengthPrefixed = AnnexBConverter.annexBToLengthPrefixed(annexB)
        // 校验第一个 NAL 长度前缀
        val len0 = ((lengthPrefixed[0].toInt() and 0xFF) shl 24) or
            ((lengthPrefixed[1].toInt() and 0xFF) shl 16) or
            ((lengthPrefixed[2].toInt() and 0xFF) shl 8) or
            (lengthPrefixed[3].toInt() and 0xFF)
        assertEquals(sps.size, len0)
        assertArrayEquals(sps, lengthPrefixed.copyOfRange(4, 4 + sps.size))

        val back = AnnexBConverter.lengthPrefixedToAnnexB(lengthPrefixed)
        assertArrayEquals(annexB, back)
    }

    @Test
    fun `buildAvcCStructure`() {
        val avcC = AnnexBConverter.buildAvcC(listOf(sps), listOf(pps))
        assertEquals(0x01, avcC[0].toInt() and 0xFF) // version
        assertEquals(sps[1].toInt() and 0xFF, avcC[1].toInt() and 0xFF) // profile_idc
        assertEquals(0xFC or 0x03, avcC[4].toInt() and 0xFF) // 默认 4 字节长度（lengthSizeMinusOne=3）
        assertEquals(0xE0 or 0x01, avcC[5].toInt() and 0xFF) // reserved(3) + numSps=1
        assertEquals(1, avcC[6 + sps.size + 2].toInt() and 0xFF) // numPps
        // pps 载荷紧随其后
        val ppsOffset = 6 + 2 + sps.size + 1 + 2
        assertArrayEquals(pps, avcC.copyOfRange(ppsOffset, ppsOffset + pps.size))
    }

    @Test
    fun `buildAvcCWithFourByteLengths`() {
        val avcC = AnnexBConverter.buildAvcC(listOf(sps), listOf(pps), lengthSizeMinusOne = 3)
        assertEquals(3, avcC[4].toInt() and 0x03)
    }

    @Test
    fun `collectHevcParamSetsAndBuildHvcC`() {
        val vps = byteArrayOf(0x40.toByte(), 0x01, 0x0C, 0x01)
        val hevcSps = byteArrayOf(0x42.toByte(), 0x01, 0x01, 0x02)
        val hevcPps = byteArrayOf(0x44.toByte(), 0x01, 0xC1.toByte())
        val data = annexB(hevcPps, vps, hevcSps, idr) // 乱序写入验证按类型收集
        val ps = AnnexBConverter.collectParamSets(data, h265 = true)
        assertArrayEquals(vps, ps.vps[0])
        assertArrayEquals(hevcSps, ps.sps[0])
        assertArrayEquals(hevcPps, ps.pps[0])

        val hvcC = AnnexBConverter.buildHvcC(ps.vps, ps.sps, ps.pps)
        assertEquals(0x01, hvcC[0].toInt() and 0xFF) // configurationVersion
        assertEquals(30, hvcC[12].toInt() and 0xFF) // general_level_idc
        assertEquals(3, hvcC[21].toInt() and 0x03) // lengthSizeMinusOne=3
        assertEquals(3, hvcC[22].toInt() and 0xFF) // numOfArrays = vps/sps/pps
        // 数组依次为 vps/sps/pps，均为单条；每个数组 = type(1) + numNalus(2) + len(2) + nal
        val vpsTypeIdx = 23
        val spsTypeIdx = vpsTypeIdx + 1 + 2 + 2 + vps.size
        val ppsTypeIdx = spsTypeIdx + 1 + 2 + 2 + hevcSps.size
        val hex = hvcC.joinToString(" ") { String.format("%02X", it) }
        assertEquals(0xA0, hvcC[vpsTypeIdx].toInt() and 0xFF) // completeness | vps(32)
        assertEquals("spsTypeIdx=$spsTypeIdx\n$hex", 0x21, hvcC[spsTypeIdx].toInt() and 0xFF) // sps(33)
        assertEquals(0x22, hvcC[ppsTypeIdx].toInt() and 0xFF) // pps(34)
        assertArrayEquals(hevcPps, hvcC.copyOfRange(ppsTypeIdx + 1 + 2 + 2, ppsTypeIdx + 1 + 2 + 2 + hevcPps.size))
    }

    @Test
    fun `buildAacAscRoundTrip`() {
        val asc = AnnexBConverter.buildAacAsc(44100, 2)
        assertTrue(asc != null)
        val b0 = asc!![0].toInt() and 0xFF
        val b1 = asc[1].toInt() and 0xFF
        assertEquals(2, (b0 shr 3) and 0x1F) // AAC-LC
        assertEquals(4, ((b0 and 0x07) shl 1) or ((b1 and 0x80) shr 7)) // 44100 下标=4
        assertEquals(2, (b1 shr 3) and 0x0F) // 2 声道
        assertNull(AnnexBConverter.buildAacAsc(12345, 2)) // 非法采样率
    }

    @Test
    fun `parsesAndStripsAdts`() {
        val frame1 = adtsFrame(off0 = 12, payload = byteArrayOf(1, 2, 3))
        val frame2 = adtsFrame(off0 = 13, payload = byteArrayOf(9, 8))
        val stream = frame1 + frame2
        val info = AnnexBConverter.parseAdtsHeader(stream)
        assertTrue(info != null)
        assertEquals(44100, info!!.sampleRate)
        assertEquals(2, info.channelConfig)
        assertEquals(frame1.size, info.frameLength)

        val stripped = AnnexBConverter.stripAdtsFrames(stream)
        assertArrayEquals(byteArrayOf(1, 2, 3, 9, 8), stripped)
    }

    private fun adtsFrame(off0: Int, payload: ByteArray): ByteArray {
        // 7 字节 ADTS 头：MPEG-4 AAC-LC(profile=1) / 44100(sf=4) / 2 声道，无 CRC
        val len = 7 + payload.size
        val sizeBit = len and 0x1FFF
        val b2 = (1 shl 6) or (4 shl 2) // profile=1, sfi=4
        // b3：channel_config 低 2 位(=0b10) 在 bit7..6，其余为 FL 高 4 位
        val b3 = (0x80 or ((sizeBit shr 11) and 0x0F)).toInt()
        val b4 = (sizeBit shr 3) and 0xFF
        val b5 = ((sizeBit and 0x07) shl 5) and 0xFF
        return byteArrayOf(
            0xFF.toByte(),
            0xF1.toByte(),
            b2.toByte(),
            b3.toByte(),
            b4.toByte(),
            b5.toByte(),
            0x00.toByte()
        ) + payload
    }
}