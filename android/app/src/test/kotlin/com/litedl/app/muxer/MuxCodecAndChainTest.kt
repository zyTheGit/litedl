package com.litedl.app.muxer

import androidx.media3.common.C
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class MuxCodecAndChainTest {

    @get:Rule
    val tempFolder = TemporaryFolder()

    private val sps = byteArrayOf(0x67, 0x42, 0xC0.toByte(), 0x1E, 0xD9.toByte(), 0x00)
    private val pps = byteArrayOf(0x68, 0xCE.toByte(), 0x3C.toByte(), 0x80.toByte())
    private val vps = byteArrayOf(0x40, 0x01, 0x0C, 0x01, 0xFF.toByte())
    private val hevcSps = byteArrayOf(0x42, 0x01, 0x01, 0x01, 0x60)
    private val hevcPps = byteArrayOf(0x44, 0x01, 0xC1.toByte(), 0x73)

    @Test
    fun `buildMp4Csd extracts AnnexB csd0 and csd1 for H264 from both AnnexB and avcC`() {
        val annexList = listOf(
            byteArrayOf(0, 0, 0, 1) + sps,
            byteArrayOf(0, 0, 1) + pps
        )
        val fromAnnex = MuxCodecConfig.buildMp4Csd(MuxCodecConfig.MIME_H264, annexList)
        assertArrayEquals(byteArrayOf(0, 0, 0, 1) + sps, fromAnnex.csd0)
        assertArrayEquals(byteArrayOf(0, 0, 0, 1) + pps, fromAnnex.csd1)

        val avcC = AnnexBConverter.buildAvcC(listOf(sps), listOf(pps))
        val fromBox = MuxCodecConfig.buildMp4Csd(MuxCodecConfig.MIME_H264, listOf(avcC))
        assertArrayEquals(byteArrayOf(0, 0, 0, 1) + sps, fromBox.csd0)
        assertArrayEquals(byteArrayOf(0, 0, 0, 1) + pps, fromBox.csd1)
    }

    @Test
    fun `buildMp4Csd combines VPS SPS PPS into AnnexB csd0 for H265 from both AnnexB and hvcC`() {
        val annexList = listOf(
            byteArrayOf(0, 0, 0, 1) + vps +
                byteArrayOf(0, 0, 0, 1) + hevcSps +
                byteArrayOf(0, 0, 0, 1) + hevcPps
        )
        val expected = byteArrayOf(0, 0, 0, 1) + vps +
            byteArrayOf(0, 0, 0, 1) + hevcSps +
            byteArrayOf(0, 0, 0, 1) + hevcPps

        val fromAnnex = MuxCodecConfig.buildMp4Csd(MuxCodecConfig.MIME_H265, annexList)
        assertArrayEquals(expected, fromAnnex.csd0)
        assertNull(fromAnnex.csd1)

        val hvcC = AnnexBConverter.buildHvcC(listOf(vps), listOf(hevcSps), listOf(hevcPps))
        val fromBox = MuxCodecConfig.buildMp4Csd(MuxCodecConfig.MIME_H265, listOf(hvcC))
        assertArrayEquals(expected, fromBox.csd0)
        assertNull(fromBox.csd1)
    }

    @Test
    fun `buildMp4Csd keeps valid ASC or synthesizes from sampleRate and channels`() {
        val validAsc = byteArrayOf(0x11, 0x90.toByte()) // AAC-LC 48kHz stereo
        val csd = MuxCodecConfig.buildMp4Csd(MuxCodecConfig.MIME_AAC, listOf(validAsc))
        assertArrayEquals(validAsc, csd.csd0)
        assertNull(csd.csd1)

        val fallback = MuxCodecConfig.buildMp4Csd(
            MuxCodecConfig.MIME_AAC,
            listOf(byteArrayOf(0x00)),
            sampleRate = 44100,
            channelCount = 2
        )
        assertArrayEquals(AnnexBConverter.buildAacAsc(44100, 2), fallback.csd0)
    }

    @Test
    fun `sample normalization avoids 3-byte 000001 false positive on 256 to 511 byte length prefixes`() {
        // Length = 260 (0x00 0x00 0x01 0x04) — starts with 00 00 01!
        val nalPayload = ByteArray(260) { 0x65 }
        val lengthPrefixed = byteArrayOf(0x00, 0x00, 0x01, 0x04) + nalPayload

        // For MP4 from length-prefixed source (MKV/fMP4), must convert to 00 00 00 01 + payload.
        val mp4Out = MuxCodecConfig.normalizeVideoSampleForMp4(
            lengthPrefixed,
            fromLengthPrefixed = true
        )
        assertArrayEquals(byteArrayOf(0, 0, 0, 1) + nalPayload, mp4Out)

        // For MKV from length-prefixed source, must NOT double-convert.
        val mkvFromMp4 = MuxCodecConfig.normalizeVideoSampleForMkv(
            lengthPrefixed,
            fromAnnexB = false
        )
        assertArrayEquals(lengthPrefixed, mkvFromMp4)

        // For MP4 from TS Annex-B source, keeps Annex-B intact.
        val annexB = byteArrayOf(0, 0, 0, 1) + nalPayload
        assertArrayEquals(
            annexB,
            MuxCodecConfig.normalizeVideoSampleForMp4(annexB, fromLengthPrefixed = false)
        )

        // For MKV from TS Annex-B source, converts to 4-byte length-prefixed.
        assertArrayEquals(
            lengthPrefixed,
            MuxCodecConfig.normalizeVideoSampleForMkv(annexB, fromAnnexB = true)
        )
    }

    @Test
    fun `muxFileChainReader reads across multiple files and seeks accurately`() {
        val f1 = File(tempFolder.root, "p1.bin").apply { writeBytes(byteArrayOf(1, 2, 3, 4)) }
        val empty = File(tempFolder.root, "empty.bin").apply { writeBytes(ByteArray(0)) }
        val f2 = File(tempFolder.root, "p2.bin").apply { writeBytes(byteArrayOf(5, 6, 7)) }
        val f3 = File(tempFolder.root, "p3.bin").apply { writeBytes(byteArrayOf(8, 9, 10, 11, 12)) }

        val reader = MuxFileChainReader(listOf(f1, empty, f2, f3))
        val buf = ByteArray(12)
        var total = 0
        while (total < buf.size) {
            val n = reader.read(buf, total, buf.size - total)
            assertTrue(n > 0)
            total += n
        }
        assertArrayEquals(ByteArray(12) { (it + 1).toByte() }, buf)
        assertEquals(C.RESULT_END_OF_INPUT, reader.read(ByteArray(4), 0, 4))

        // Seek backwards across file boundary into f2
        reader.seek(5L)
        val afterSeek = ByteArray(4)
        var got = 0
        while (got < afterSeek.size) {
            val n = reader.read(afterSeek, got, afterSeek.size - got)
            assertTrue(n > 0)
            got += n
        }
        assertArrayEquals(byteArrayOf(6, 7, 8, 9), afterSeek)

        // Seek to EOF returns RESULT_END_OF_INPUT
        reader.seek(12L)
        assertEquals(C.RESULT_END_OF_INPUT, reader.read(ByteArray(2), 0, 2))
        reader.close()
    }

    @Test
    fun `buildMp4Csd falls back to AAC ASC when initData is empty`() {
        val csd = MuxCodecConfig.buildMp4Csd(
            mimeType = MuxCodecConfig.MIME_AAC,
            initData = emptyList(),
            sampleRate = 48000,
            channelCount = 2
        )
        assertEquals(2, csd.csd0.size)
        assertNull(csd.csd1)
    }

    @Test
    fun `normalizeVideoSampleForMp4 canonicalizes 3-byte start codes including 0x01 NAL header and strips empty or bare chunks`() {
        // 3-byte start code 00 00 01 followed by 0x01 NAL header must keep 0x01 intact!
        val threeByteSample = byteArrayOf(
            0x00, 0x00, 0x01, 0x09, 0xF0.toByte(),
            0x00, 0x00, 0x01, 0x01, 0x9A.toByte(), 0x88.toByte(),
            0x00, 0x00, 0x01 // trailing bare start code
        )
        val normalized = MuxCodecConfig.normalizeVideoSampleForMp4(
            threeByteSample,
            fromLengthPrefixed = false
        )
        assertArrayEquals(
            byteArrayOf(
                0x00, 0x00, 0x00, 0x01, 0x09, 0xF0.toByte(),
                0x00, 0x00, 0x00, 0x01, 0x01, 0x9A.toByte(), 0x88.toByte()
            ),
            normalized
        )

        // Bare 00 00 01 or garbage without start codes must return empty so MPEG4Writer is never invoked.
        assertEquals(0, MuxCodecConfig.normalizeVideoSampleForMp4(byteArrayOf(0x00, 0x00, 0x01), fromLengthPrefixed = false).size)
        assertEquals(0, MuxCodecConfig.normalizeVideoSampleForMp4(byteArrayOf(0x11, 0x22, 0x33, 0x44), fromLengthPrefixed = false).size)
    }
}
