package com.litedl.app.muxer

import android.content.Context
import androidx.media3.common.C
import androidx.media3.common.DataReader
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.ParsableByteArray
import androidx.media3.extractor.DefaultExtractorInput
import androidx.media3.extractor.Extractor
import androidx.media3.extractor.ExtractorOutput
import androidx.media3.extractor.PositionHolder
import androidx.media3.extractor.SeekMap
import androidx.media3.extractor.TrackOutput
import androidx.media3.extractor.mkv.MatroskaExtractor
import com.litedl.app.engine.DownloadTaskRecord
import com.litedl.app.engine.DownloadUnitRecord
import com.litedl.app.engine.SourceType
import com.litedl.app.engine.TargetFormat
import com.litedl.app.engine.TaskStatus
import com.litedl.app.engine.UnitStatus
import com.litedl.app.engine.UnitTrackType
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.io.path.createTempDirectory

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [33])
class DualTrackMuxPipelineTest {

    private val testSps = byteArrayOf(
        0x67, 0x42, 0xC0.toByte(), 0x1E, 0xD9.toByte(), 0x00, 0x89.toByte(),
        0xF9.toByte(), 0x61, 0x00, 0x00, 0x03, 0x00, 0x01, 0x00, 0x00,
        0x03, 0x03, 0xC0.toByte(), 0xF1.toByte(), 0x42, 0x99.toByte()
    )
    private val testPps = byteArrayOf(0x68, 0xCE.toByte(), 0x3C.toByte(), 0x80.toByte())

    @Test
    fun `detectTrackKind identifies FMP4 TS and ADTS accurately`() {
        val dir = createTempDirectory("kind-test").toFile()
        try {
            val init = File(dir, "init.mp4").apply { writeBytes(byteArrayOf(0, 0, 0, 8, 'f'.code.toByte(), 't'.code.toByte(), 'y'.code.toByte(), 'p'.code.toByte())) }
            val seg = File(dir, "seg.bin").apply { writeBytes(ByteArray(188 * 3)) }
            assertEquals(DualTrackMuxPipeline.TrackStreamKind.FMP4, DualTrackMuxPipeline.detectTrackKind(init, listOf(seg)))

            val tsBytes = ByteArray(188 * 3).also { buf ->
                buf[0] = 0x47
                buf[188] = 0x47
                buf[376] = 0x47
            }
            val tsSeg = File(dir, "seg.ts").apply { writeBytes(tsBytes) }
            assertEquals(DualTrackMuxPipeline.TrackStreamKind.TS, DualTrackMuxPipeline.detectTrackKind(null, listOf(tsSeg)))

            val adtsSeg = File(dir, "seg.aac").apply { writeBytes(buildAdtsStream(frameCount = 2)) }
            assertEquals(DualTrackMuxPipeline.TrackStreamKind.ADTS, DualTrackMuxPipeline.detectTrackKind(null, listOf(adtsSeg)))
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun `computePtsBases preserves small sync offset and resets large heterogeneous offset`() {
        val (v1, a1) = DualTrackMuxPipeline.computePtsBases(100_000L, 120_000L)
        assertEquals(100_000L, v1)
        assertEquals(100_000L, a1)

        val (v2, a2) = DualTrackMuxPipeline.computePtsBases(0L, 3_600_000_000L)
        assertEquals(0L, v2)
        assertEquals(3_600_000_000L, a2)
    }

    @Test
    fun `remuxToMkvOutput muxes TS video and ADTS audio into valid two-track Matroska`() {
        val dir = createTempDirectory("dual-mux-mkv").toFile()
        try {
            val videoFile = File(dir, "v_0.seg").apply { writeBytes(buildH264TsStream(frameCount = 3)) }
            val audioFile = File(dir, "a_0.seg").apply { writeBytes(buildAdtsStream(frameCount = 4)) }

            val out = ByteArrayMkvOutput()
            DualTrackMuxPipeline.remuxToMkvOutput(
                video = DualTrackMuxPipeline.TrackInput(DualTrackMuxPipeline.TrackStreamKind.TS, listOf(videoFile)),
                audio = DualTrackMuxPipeline.TrackInput(DualTrackMuxPipeline.TrackStreamKind.ADTS, listOf(audioFile)),
                output = out
            )

            val mkvBytes = out.toByteArray()
            val readback = readMkvWithMedia3(mkvBytes)
            assertEquals(2, readback.size)
            val videoTrack = readback.firstOrNull { it.format?.sampleMimeType == MimeTypes.VIDEO_H264 }
            val audioTrack = readback.firstOrNull { it.format?.sampleMimeType == MimeTypes.AUDIO_AAC }
            assertTrue(videoTrack != null && videoTrack.sampleCount >= 2)
            assertTrue(audioTrack != null && audioTrack.sampleCount == 4)
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun `exportTask preserves tempDir when dual-track targets TS or remux fails`() {
        val context: Context = RuntimeEnvironment.getApplication()
        val dir = createTempDirectory("dual-remux-fail").toFile()
        try {
            val vSeg = File(dir, "v_0.seg").apply { writeBytes(byteArrayOf(1, 2, 3, 4)) }
            val aSeg = File(dir, "a_0.seg").apply { writeBytes(byteArrayOf(5, 6, 7, 8)) }
            val units = listOf(
                DownloadUnitRecord("t1", 0, "https://x/v0", 0, -1, 4, null, null, UnitStatus.DONE, vSeg.absolutePath, 0, UnitTrackType.VIDEO),
                DownloadUnitRecord("t1", 1, "https://x/a0", 0, -1, 4, null, null, UnitStatus.DONE, aSeg.absolutePath, 0, UnitTrackType.AUDIO)
            )
            val remuxer = LosslessRemuxer(context)

            val tsTask = sampleTask(TargetFormat.TS)
            val tsOutcome = remuxer.exportTask(tsTask, units, dir)
            assertTrue(tsOutcome is RemuxOutcome.Failure)
            assertTrue(vSeg.exists() && aSeg.exists())

            val mkvTask = sampleTask(TargetFormat.MKV)
            val failOutcome = remuxer.exportTask(mkvTask, units, dir)
            assertTrue(failOutcome is RemuxOutcome.Failure)
            assertTrue(vSeg.exists() && aSeg.exists())
        } finally {
            dir.deleteRecursively()
        }
    }

    private fun sampleTask(format: TargetFormat) = DownloadTaskRecord(
        id = "t1",
        name = "test",
        sourceUrl = "https://x/master.m3u8",
        sourceType = SourceType.M3U8,
        selectedVariantUrl = "https://x/v.m3u8",
        qualityLabel = "720p",
        codecLabel = "H.264",
        variantsJson = "[]",
        targetFormat = format,
        headersJson = "{}",
        status = TaskStatus.MERGING,
        queueOrder = 0,
        totalBytes = 0L,
        downloadedBytes = 0L,
        totalUnits = 2,
        completedUnits = 2,
        outputPath = null,
        errorMsg = null,
        createdAt = 1L,
        updatedAt = 1L
    )

    private data class ReadbackTrack(var format: Format? = null, var sampleCount: Int = 0)

    private fun readMkvWithMedia3(bytes: ByteArray): List<ReadbackTrack> {
        val tracks = ArrayList<ReadbackTrack>()
        var pos = 0
        val reader = object : DataReader {
            override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
                if (length == 0) return 0
                if (pos >= bytes.size) return C.RESULT_END_OF_INPUT
                val n = minOf(length, bytes.size - pos)
                System.arraycopy(bytes, pos, buffer, offset, n)
                pos += n
                return n
            }
        }
        val extractor = MatroskaExtractor()
        extractor.init(object : ExtractorOutput {
            override fun track(id: Int, type: Int): TrackOutput {
                val t = ReadbackTrack()
                tracks.add(t)
                return object : TrackOutput {
                    override fun format(format: Format) { t.format = format }
                    override fun sampleData(data: ParsableByteArray, length: Int, sampleDataPart: Int) = Unit
                    override fun sampleData(input: DataReader, length: Int, allowEndOfInput: Boolean, sampleDataPart: Int): Int {
                        val tmp = ByteArray(4096)
                        var rem = length
                        while (rem > 0) {
                            val n = input.read(tmp, 0, minOf(tmp.size, rem))
                            if (n <= 0) break
                            rem -= n
                        }
                        return length - rem
                    }
                    override fun sampleMetadata(timeUs: Long, flags: Int, size: Int, offset: Int, cryptoData: TrackOutput.CryptoData?) {
                        t.sampleCount++
                    }
                }
            }
            override fun endTracks() = Unit
            override fun seekMap(seekMap: SeekMap) = Unit
        })
        var input = DefaultExtractorInput(reader, 0L, C.LENGTH_UNSET.toLong())
        val holder = PositionHolder()
        while (true) {
            val res = extractor.read(input, holder)
            if (res == Extractor.RESULT_SEEK) {
                pos = holder.position.toInt()
                input = DefaultExtractorInput(reader, holder.position, C.LENGTH_UNSET.toLong())
            } else if (res != Extractor.RESULT_CONTINUE) {
                break
            }
        }
        extractor.release()
        return tracks
    }

    private fun buildAdtsStream(frameCount: Int): ByteArray {
        val payload = byteArrayOf(0x21, 0x00, 0x49, 0x90.toByte(), 0x02, 0x19, 0x00, 0x23, 0x80.toByte())
        val frameSize = 7 + payload.size
        val out = ByteArrayOutputStream()
        repeat(frameCount) {
            // ADTS syncword 0xFFF, MPEG-4, Layer 0, no CRC(1), AAC-LC(profile=1), 48kHz(freqIdx=3), stereo(2)
            val header = byteArrayOf(
                0xFF.toByte(),
                0xF1.toByte(),
                ((1 shl 6) or (3 shl 2) or (2 shr 2)).toByte(),
                (((2 and 0x3) shl 6) or ((frameSize shr 11) and 0x3)).toByte(),
                ((frameSize shr 3) and 0xFF).toByte(),
                (((frameSize and 0x7) shl 5) or 0x1F).toByte(),
                0xFC.toByte()
            )
            out.write(header)
            out.write(payload)
        }
        return out.toByteArray()
    }

    private fun buildH264TsStream(frameCount: Int): ByteArray {
        val out = ByteArrayOutputStream()
        // PAT (PID 0x0000) -> program 1 on PMT PID 0x1000
        out.write(tsSectionPacket(pid = 0x0000, cc = 0, section = mpegSectionWithCrc(
            byteArrayOf(
                0x00, 0xB0.toByte(), 0x0D, 0x00, 0x01, 0xC1.toByte(), 0x00, 0x00,
                0x00, 0x01, 0xF0.toByte(), 0x00
            )
        )))
        // PMT (PID 0x1000) -> H.264 stream_type 0x1B on PID 0x0100
        out.write(tsSectionPacket(pid = 0x1000, cc = 0, section = mpegSectionWithCrc(
            byteArrayOf(
                0x02, 0xB0.toByte(), 0x12, 0x00, 0x01, 0xC1.toByte(), 0x00, 0x00,
                0xE1.toByte(), 0x00, 0xF0.toByte(), 0x00,
                0x1B, 0xE1.toByte(), 0x00, 0xF0.toByte(), 0x00
            )
        )))
        val aud = byteArrayOf(0x00, 0x00, 0x00, 0x01, 0x09, 0xF0.toByte())
        val sps = byteArrayOf(0x00, 0x00, 0x00, 0x01) + testSps
        val pps = byteArrayOf(0x00, 0x00, 0x00, 0x01) + testPps
        val idr = byteArrayOf(0x00, 0x00, 0x00, 0x01, 0x65, 0x88.toByte(), 0x84.toByte(), 0x21, 0x00)
        var cc = 0
        repeat(frameCount) { i ->
            val pts90k = i * 3600L // 40ms per frame
            val es = ByteArrayOutputStream().apply {
                write(aud)
                write(sps)
                write(pps)
                write(idr)
            }.toByteArray()
            val pes = buildPesPacket(pts90k, es)
            var offset = 0
            var first = true
            while (offset < pes.size) {
                val pkt = ByteArray(188) { 0xFF.toByte() }
                val chunk = minOf(184, pes.size - offset)
                val pad = 184 - chunk
                pkt[0] = 0x47
                pkt[1] = (if (first) 0x41 else 0x01).toByte()
                pkt[2] = 0x00
                if (pad > 0) {
                    pkt[3] = (0x30 or (cc and 0x0F)).toByte()
                    pkt[4] = (pad - 1).toByte()
                    if (pad > 1) pkt[5] = 0x00
                    for (k in 6 until 4 + pad) pkt[k] = 0xFF.toByte()
                    System.arraycopy(pes, offset, pkt, 4 + pad, chunk)
                } else {
                    pkt[3] = (0x10 or (cc and 0x0F)).toByte()
                    System.arraycopy(pes, offset, pkt, 4, chunk)
                }
                out.write(pkt)
                offset += chunk
                cc = (cc + 1) and 0x0F
                first = false
            }
        }
        return out.toByteArray()
    }

    private fun mpegSectionWithCrc(body: ByteArray): ByteArray {
        var crc = -1
        for (b in body) {
            var data = (b.toInt() and 0xFF) shl 24
            for (bit in 0 until 8) {
                crc = if (((crc xor data) and Int.MIN_VALUE) != 0) {
                    (crc shl 1) xor 0x04C11DB7
                } else {
                    crc shl 1
                }
                data = data shl 1
            }
        }
        return body + byteArrayOf(
            ((crc ushr 24) and 0xFF).toByte(),
            ((crc ushr 16) and 0xFF).toByte(),
            ((crc ushr 8) and 0xFF).toByte(),
            (crc and 0xFF).toByte()
        )
    }

    private fun tsSectionPacket(pid: Int, cc: Int, section: ByteArray): ByteArray {
        val pkt = ByteArray(188) { 0xFF.toByte() }
        pkt[0] = 0x47
        pkt[1] = (0x40 or ((pid shr 8) and 0x1F)).toByte()
        pkt[2] = (pid and 0xFF).toByte()
        pkt[3] = (0x10 or (cc and 0x0F)).toByte()
        pkt[4] = 0x00 // pointer_field
        System.arraycopy(section, 0, pkt, 5, section.size)
        return pkt
    }

    private fun buildPesPacket(pts90k: Long, es: ByteArray): ByteArray {
        val ptsBytes = byteArrayOf(
            (0x21 or (((pts90k shr 30) and 0x07).toInt() shl 1)).toByte(),
            ((pts90k shr 22) and 0xFF).toByte(),
            (0x01 or (((pts90k shr 15) and 0x7F).toInt() shl 1)).toByte(),
            ((pts90k shr 7) and 0xFF).toByte(),
            (0x01 or ((pts90k and 0x7F).toInt() shl 1)).toByte()
        )
        val header = byteArrayOf(0x00, 0x00, 0x01, 0xE0.toByte(), 0x00, 0x00, 0x80.toByte(), 0x80.toByte(), 0x05)
        return header + ptsBytes + es
    }
}
