package com.litedl.app.muxer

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
import androidx.media3.extractor.mp4.FragmentedMp4Extractor
import androidx.media3.extractor.ts.AdtsExtractor
import androidx.media3.extractor.ts.DefaultTsPayloadReaderFactory
import androidx.media3.extractor.ts.TsExtractor

internal data class BufferedTrackSample(
    val data: ByteArray,
    val timeUs: Long,
    val keyframe: Boolean
)

/**
 * 拉取式单轨解复用游标：按需驱动 Media3 `Extractor` 读取样本到内部队列，
 * 供 [DualTrackMuxPipeline] 做双轨时间戳归零对齐与交叉写盘。
 */
internal class TrackDemuxCursor(
    input: DualTrackMuxPipeline.TrackInput,
    private val expectVideo: Boolean
) {
    private val reader: MuxPipeline.PositionAwareReader = when (input.kind) {
        DualTrackMuxPipeline.TrackStreamKind.TS -> MuxTsChainReader(input.files)
        DualTrackMuxPipeline.TrackStreamKind.FMP4,
        DualTrackMuxPipeline.TrackStreamKind.ADTS -> MuxFileChainReader(input.files)
    }
    private val extractor: Extractor = when (input.kind) {
        DualTrackMuxPipeline.TrackStreamKind.TS ->
            TsExtractor(DefaultTsPayloadReaderFactory.FLAG_ALLOW_NON_IDR_KEYFRAMES)
        DualTrackMuxPipeline.TrackStreamKind.FMP4 -> FragmentedMp4Extractor()
        DualTrackMuxPipeline.TrackStreamKind.ADTS -> AdtsExtractor()
    }
    private var extractorInput = DefaultExtractorInput(reader, 0L, C.LENGTH_UNSET.toLong())
    private val posHolder = PositionHolder()
    private val trackOutputs = ArrayList<CursorTrackOutput>()
    private val queue = ArrayDeque<BufferedTrackSample>()
    private var eos = false

    var resolvedFormat: Format? = null
        private set
    var unsupportedMime: String? = null
        private set

    init {
        extractor.init(object : ExtractorOutput {
            override fun track(id: Int, type: Int): TrackOutput {
                val out = CursorTrackOutput()
                trackOutputs.add(out)
                return out
            }

            override fun endTracks() = Unit
            override fun seekMap(seekMap: SeekMap) = Unit
        })
    }

    fun peekSample(): BufferedTrackSample? {
        ensureBuffered()
        return queue.firstOrNull()
    }

    fun popSample(): BufferedTrackSample? {
        ensureBuffered()
        return if (queue.isEmpty()) null else queue.removeFirst()
    }

    private fun ensureBuffered() {
        while (queue.isEmpty() && !eos) {
            val res = try {
                extractor.read(extractorInput, posHolder)
            } catch (_: java.io.EOFException) {
                C.RESULT_END_OF_INPUT
            }
            when (res) {
                Extractor.RESULT_CONTINUE -> Unit
                Extractor.RESULT_SEEK -> {
                    reader.seek(posHolder.position)
                    extractorInput = DefaultExtractorInput(
                        reader,
                        posHolder.position,
                        C.LENGTH_UNSET.toLong()
                    )
                }
                else -> eos = true
            }
            unsupportedMime?.let { mime ->
                throw IllegalStateException("暂不支持该音频编码（$mime），当前仅支持 AAC 音轨合流")
            }
        }
    }

    fun close() {
        runCatching { extractor.release() }
        trackOutputs.forEach { it.release() }
        runCatching { reader.close() }
    }

    private inner class CursorTrackOutput : TrackOutput {
        private var accepted = false
        private var formatSeen = false
        private val window = SampleWindowBuffer()
        private val readChunk = ByteArray(8 * 1024)

        override fun format(format: Format) {
            if (formatSeen) return
            formatSeen = true
            val mime = format.sampleMimeType.orEmpty()
            if (expectVideo) {
                if (resolvedFormat == null &&
                    (mime == MimeTypes.VIDEO_H264 || mime == MimeTypes.VIDEO_H265)
                ) {
                    resolvedFormat = format
                    accepted = true
                }
            } else {
                if (resolvedFormat == null && mime == MimeTypes.AUDIO_AAC) {
                    resolvedFormat = format
                    accepted = true
                } else if (mime.startsWith("audio/")) {
                    unsupportedMime = mime
                }
            }
        }

        override fun sampleData(
            data: ParsableByteArray,
            length: Int,
            sampleDataPart: Int
        ) {
            if (sampleDataPart != TrackOutput.SAMPLE_DATA_PART_MAIN || length <= 0) return
            if (!accepted) {
                data.skipBytes(length)
                return
            }
            window.append(data.data, data.position, length)
            data.skipBytes(length)
        }

        override fun sampleData(
            input: DataReader,
            length: Int,
            allowEndOfInput: Boolean,
            sampleDataPart: Int
        ): Int {
            if (sampleDataPart != TrackOutput.SAMPLE_DATA_PART_MAIN || length <= 0) return 0
            var total = 0
            while (total < length) {
                val n = try {
                    input.read(readChunk, 0, minOf(readChunk.size, length - total))
                } catch (_: java.io.EOFException) {
                    C.RESULT_END_OF_INPUT
                }
                if (n <= 0) break
                if (accepted) window.append(readChunk, 0, n)
                total += n
            }
            return total
        }

        override fun sampleMetadata(
            timeUs: Long,
            flags: Int,
            size: Int,
            offset: Int,
            cryptoData: TrackOutput.CryptoData?
        ) {
            if (!accepted) return
            if (cryptoData != null) {
                window.reset()
                throw IllegalStateException("暂不支持加密（DRM）流")
            }
            val sample = window.takeSample(size, offset) ?: return
            queue.addLast(
                BufferedTrackSample(
                    data = sample,
                    timeUs = timeUs,
                    keyframe = (flags and C.BUFFER_FLAG_KEY_FRAME) != 0
                )
            )
        }

        fun release() = window.reset()
    }
}
