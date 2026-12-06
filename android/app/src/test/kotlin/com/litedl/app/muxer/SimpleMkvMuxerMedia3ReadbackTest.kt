package com.litedl.app.muxer

import androidx.media3.common.C
import androidx.media3.common.DataReader
import androidx.media3.common.Format
import androidx.media3.common.util.ParsableByteArray
import androidx.media3.extractor.DefaultExtractorInput
import androidx.media3.extractor.Extractor
import androidx.media3.extractor.ExtractorOutput
import androidx.media3.extractor.PositionHolder
import androidx.media3.extractor.SeekMap
import androidx.media3.extractor.TrackOutput
import androidx.media3.extractor.mkv.MatroskaExtractor
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * 用 Media3 真实 [MatroskaExtractor] 回读 [SimpleMkvMuxer] 产物，验证 EBML/Matroska
 * 布局修复后能被主流播放器解析（轨数、宽高、CodecPrivate、样本数、SeekMap）。
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [33])
class SimpleMkvMuxerMedia3ReadbackTest {

    // 真实 H.264 Baseline SPS/PPS（足以通过 Media3 AvcConfig.parse 的严格校验）。
    private val testSps = byteArrayOf(
        0x67, 0x42, 0xC0.toByte(), 0x1E, 0xD9.toByte(), 0x00, 0x89.toByte(),
        0xF9.toByte(), 0x61, 0x00, 0x00, 0x03, 0x00, 0x01, 0x00, 0x00,
        0x03, 0x03, 0xC0.toByte(), 0xF1.toByte(), 0x42, 0x99.toByte()
    )
    private val testPps = byteArrayOf(0x68, 0xCE.toByte(), 0x3C.toByte(), 0x80.toByte())
    private val avcC = AnnexBConverter.buildAvcC(listOf(testSps), listOf(testPps))

    private class CapturedTrack {
        var format: Format? = null
        var sampleCount = 0
    }

    /** 最小 DataReader：基于 ByteArray 的前向读取，供 DefaultExtractorInput 使用。 */
    private class BytesDataReader(private val data: ByteArray) : DataReader {
        private var pos = 0

        fun seekTo(position: Long) {
            pos = position.toInt()
        }

        override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
            if (length == 0) return 0
            if (pos >= data.size) return C.RESULT_END_OF_INPUT
            val n = minOf(length, data.size - pos)
            System.arraycopy(data, pos, buffer, offset, n)
            pos += n
            return n
        }
    }

    @Test
    fun `matroskaExtractorReadsBackTracksDimensionsCodecPrivateAndSamples`() {
        val out = ByteArrayMkvOutput()
        val muxer = SimpleMkvMuxer(
            out,
            listOf(
                SimpleMkvMuxer.MkvTrack(
                    trackNumber = 1,
                    trackType = SimpleMkvMuxer.MkvTrackType.VIDEO,
                    codecId = SimpleMkvMuxer.MkvTrack.CODEC_AVC,
                    codecPrivate = avcC,
                    width = 1920,
                    height = 1080,
                    defaultDurationNs = 40_000_000L
                )
            )
        )
        muxer.writeHeader()
        repeat(5) { i ->
            // 合法 AVCC 负载：4 字节 NAL 长度（avcC lengthSizeMinusOne=3）+ NAL 内容。
            // 若用任意字节，Media3 会把前 4 字节当 NAL 长度而越界吞掉后续样本。
            val nal = byteArrayOf(0x65, (0x80 or i).toByte(), 0x40, 0x00)
            val sample = byteArrayOf(0, 0, 0, nal.size.toByte()) + nal
            muxer.writeSample(1, sample, i * 40L * 1_000_000L, keyframe = i % 2 == 0)
        }
        muxer.finish()
        val data = out.toByteArray()

        val captured = ArrayList<CapturedTrack>()
        var capturedSeekMap: SeekMap? = null
        val output = object : ExtractorOutput {
            override fun track(id: Int, type: Int): TrackOutput {
                val track = CapturedTrack()
                captured.add(track)
                return object : TrackOutput {
                    override fun format(format: Format) {
                        track.format = format
                    }

                    override fun sampleData(
                        data: ParsableByteArray,
                        length: Int,
                        sampleDataPart: Int
                    ) = Unit

                    override fun sampleData(
                        input: DataReader,
                        length: Int,
                        allowEndOfInput: Boolean,
                        sampleDataPart: Int
                    ): Int {
                        var remaining = length
                        val buf = ByteArray(4096)
                        while (remaining > 0) {
                            val n = input.read(buf, 0, minOf(buf.size, remaining))
                            if (n == C.RESULT_END_OF_INPUT || n <= 0) break
                            remaining -= n
                        }
                        return length - remaining
                    }

                    override fun sampleMetadata(
                        timeUs: Long,
                        flags: Int,
                        size: Int,
                        offset: Int,
                        cryptoData: TrackOutput.CryptoData?
                    ) {
                        track.sampleCount++
                    }
                }
            }

            override fun endTracks() = Unit
            override fun seekMap(seekMap: SeekMap) {
                capturedSeekMap = seekMap
            }
        }

        val extractor = MatroskaExtractor()
        extractor.init(output)
        val reader = BytesDataReader(data)
        var input = DefaultExtractorInput(reader, 0L, data.size.toLong())
        val holder = PositionHolder()
        var readError: Throwable? = null
        try {
            while (true) {
                when (extractor.read(input, holder)) {
                    Extractor.RESULT_CONTINUE -> Unit
                    Extractor.RESULT_SEEK -> {
                        // 与 MuxPipeline.demux 一致：重定位底层 reader 后重建输入。
                        reader.seekTo(holder.position)
                        input = DefaultExtractorInput(reader, holder.position, data.size.toLong())
                    }
                    else -> break
                }
            }
        } catch (e: Throwable) {
            readError = e
            println("READ_ERROR=${e.javaClass.simpleName}: ${e.message}")
        } finally {
            extractor.release()
        }
        println("CAPTURED=${captured.size} formats=${captured.map { it.format?.sampleMimeType }} seek=${capturedSeekMap?.isSeekable}")
        if (readError != null) throw readError

        assertEquals(1, captured.size)
        val video = captured.first()
        assertEquals(1920, video.format!!.width)
        assertEquals(1080, video.format!!.height)
        // Media3 的 MatroskaExtractor 会把 avcC 解析成「带 4 字节起始码的 NAL 列表」
        // （见 AvcConfig.buildNalUnitForChild），因此这里按 Annex-B 口径校验，
        // 既能验证 CodecPrivate 合法（非法会抛 ParserException），也验证 SPS/PPS 内容未损。
        val initData = video.format!!.initializationData
        assertEquals(2, initData.size)
        assertArrayEquals(byteArrayOf(0, 0, 0, 1) + testSps, initData[0])
        assertArrayEquals(byteArrayOf(0, 0, 0, 1) + testPps, initData[1])
        assertEquals(5, video.sampleCount)
        assertNotNull(capturedSeekMap)
        assertTrue(capturedSeekMap!!.isSeekable)
        // Cues 里的 CueClusterPosition 必须指向真实存在的 Cluster：SeekPoint 落在文件内。
        val point = capturedSeekMap!!.getSeekPoints(80_000L).first
        assertTrue("seek position=${point.position}", point.position in 1 until data.size)
    }
}
