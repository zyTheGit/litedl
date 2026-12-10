package com.litedl.app.muxer

import android.media.MediaCodec
import android.media.MediaFormat
import android.media.MediaMuxer
import androidx.annotation.VisibleForTesting
import androidx.media3.common.C
import androidx.media3.common.DataReader
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.ParsableByteArray
import androidx.media3.extractor.DefaultExtractorInput
import androidx.media3.extractor.DiscardingTrackOutput
import androidx.media3.extractor.Extractor
import androidx.media3.extractor.ExtractorOutput
import androidx.media3.extractor.PositionHolder
import androidx.media3.extractor.SeekMap
import androidx.media3.extractor.TrackOutput
import androidx.media3.extractor.mkv.MatroskaExtractor
import androidx.media3.extractor.mp4.FragmentedMp4Extractor
import androidx.media3.extractor.mp4.Mp4Extractor
import androidx.media3.extractor.ts.DefaultTsPayloadReaderFactory
import androidx.media3.extractor.ts.TsExtractor
import java.io.File

/**
 * Media3 Extractor + MediaMuxer / SimpleMkvMuxer 调度管线。
 *
 * 输入抽象 [MuxInput]（TS 分片链 / fMP4(init+segment) 链 / MP4 / MKV 直链），
 * 输出统一为目标容器：MP4 走 Android `MediaMuxer`，MKV 走纯 Kotlin `SimpleMkvMuxer`。
 * 伪装 TS 头跳过与样本分帧/CSD 组装分别委托给 [MuxTsChainReader]、[MuxFileChainReader] 与 [MuxCodecConfig]。
 */
object MuxPipeline {

    sealed class MuxInput {
        abstract val kind: Kind
        abstract fun openReader(): PositionAwareReader

        enum class Kind { TS, FMP4, MP4, MKV }

        data class Files(
            override val kind: Kind,
            val files: List<File>
        ) : MuxInput() {
            override fun openReader(): PositionAwareReader {
                if (kind == Kind.TS) return MuxTsChainReader(files)
                return MuxFileChainReader(files)
            }
        }
    }

    /** MP4 输出：Media3 → Android MediaMuxer（Annex-B 样本与 csd-0/csd-1）。 */
    fun remuxToMp4(input: MuxInput, outFile: File) {
        val muxer = MediaMuxer(outFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        val sink = Mp4Sink(muxer, input.kind)
        try {
            demux(input, sink)
            sink.finish()
        } finally { runCatching { muxer.release() } }
    }

    /** MKV 输出：Media3 → 纯 Kotlin SimpleMkvMuxer（avcC/hvcC + 4 字节长度前缀 + Cues）。 */
    fun remuxToMkv(input: MuxInput, outFile: File) {
        val output = FileMkvOutput(outFile)
        val sink = MkvSink(output, input.kind)
        try {
            demux(input, sink)
            sink.finish()
        } finally { output.close() }
    }

    private fun demux(input: MuxInput, sink: DemuxSink) {
        val extractor: Extractor = when (input.kind) {
            MuxInput.Kind.TS ->
                TsExtractor(DefaultTsPayloadReaderFactory.FLAG_ALLOW_NON_IDR_KEYFRAMES)
            MuxInput.Kind.FMP4 -> FragmentedMp4Extractor()
            MuxInput.Kind.MP4 -> Mp4Extractor()
            MuxInput.Kind.MKV -> MatroskaExtractor()
        }
        val trackOutputs = ArrayList<SinkTrackOutput>()
        val reader = input.openReader()
        try {
            val session = object : ExtractorOutput {
        override fun track(id: Int, type: Int): TrackOutput {
            if (type != C.TRACK_TYPE_VIDEO && type != C.TRACK_TYPE_AUDIO &&
                type != C.TRACK_TYPE_UNKNOWN && type != C.TRACK_TYPE_DEFAULT
            ) return DiscardingTrackOutput()
            sink.onTrackDeclared()
            return SinkTrackOutput(sink).also { trackOutputs.add(it) }
        }

                override fun endTracks() = sink.onTracksReady()
                override fun seekMap(seekMap: SeekMap) = Unit
            }
            extractor.init(session)
            var extractorInput = DefaultExtractorInput(reader, 0L, C.LENGTH_UNSET.toLong())
            val posHolder = PositionHolder()
            while (true) {
                val result = try {
                    extractor.read(extractorInput, posHolder)
                } catch (_: java.io.EOFException) {
                    C.RESULT_END_OF_INPUT
                }
                when (result) {
                    Extractor.RESULT_CONTINUE -> Unit
                    Extractor.RESULT_SEEK -> {
                        reader.seek(posHolder.position)
                        extractorInput = DefaultExtractorInput(
                            reader,
                            posHolder.position,
                            C.LENGTH_UNSET.toLong()
                        )
                    }
                    else -> break
                }
            }
        } finally {
            extractor.release()
            trackOutputs.forEach { it.release() }
            reader.close()
        }
    }

    private interface DemuxSink {
        fun onFormat(format: Format): Int
        fun onTrackDeclared()
        fun onTracksReady()
        fun onSample(trackId: Int, mimeType: String?, data: ByteArray, timeUs: Long, keyframe: Boolean)
        fun finish()
    }

    private class SinkTrackOutput(
        private val sink: DemuxSink
    ) : TrackOutput {
        private var muxTrackId = -1
        private var formatResolved = false
        private var mimeType: String? = null
        private val window = SampleWindowBuffer()
        private val readChunk = ByteArray(8 * 1024)

        override fun format(format: Format) {
            // 防止流中重复回调 format() 造成已定轨数翻倍或在 start 后再调 addTrack。
            if (formatResolved) return
            formatResolved = true
            mimeType = format.sampleMimeType
            muxTrackId = sink.onFormat(format)
            if (muxTrackId < 0) window.reset()
        }

        override fun sampleData(data: ParsableByteArray, length: Int, sampleDataPart: Int) {
            if (sampleDataPart != TrackOutput.SAMPLE_DATA_PART_MAIN || length <= 0) return
            if (formatResolved && muxTrackId < 0) { data.skipBytes(length); return }
            window.append(data.data, data.position, length)
            data.skipBytes(length)
        }

        override fun sampleData(input: DataReader, length: Int, allowEndOfInput: Boolean, sampleDataPart: Int): Int {
            if (sampleDataPart != TrackOutput.SAMPLE_DATA_PART_MAIN || length <= 0) return 0
            val drop = formatResolved && muxTrackId < 0
            var total = 0
            while (total < length) {
                val n = try {
                    input.read(readChunk, 0, minOf(readChunk.size, length - total))
                } catch (_: java.io.EOFException) {
                    C.RESULT_END_OF_INPUT
                }
                if (n <= 0) break
                if (!drop) window.append(readChunk, 0, n)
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
            if (cryptoData != null) {
                window.reset()
                throw IllegalStateException("暂不支持加密（DRM）流")
            }
            val sample = window.takeSample(size, offset) ?: return
            if (muxTrackId < 0) return
            sink.onSample(
                muxTrackId,
                mimeType,
                sample,
                timeUs,
                flags and C.BUFFER_FLAG_KEY_FRAME != 0
            )
        }

        fun release() = window.reset()
    }

    private class Mp4Sink(
        private val muxer: MediaMuxer,
        private val sourceKind: MuxInput.Kind
    ) : DemuxSink {
        private val tracks = ArrayList<Mp4Track>()
        private var started = false
        private val deferral = MuxSampleDeferral()

        private class Mp4Track(val muxerIndex: Int, val isVideo: Boolean) {
            var lastTimeUs = Long.MIN_VALUE; var sampleCount = 0
        }

        override fun onTrackDeclared() = deferral.expectTrack()

        override fun onFormat(format: Format): Int {
            val mediaFormat = if (started) null else buildMediaFormat(format)
            deferral.onFormatResolved()
            val trackId = if (mediaFormat != null) {
                val index = muxer.addTrack(mediaFormat)
                val mime = format.sampleMimeType
                val isVideo = mime == MimeTypes.VIDEO_H264 || mime == MimeTypes.VIDEO_H265
                tracks.add(Mp4Track(index, isVideo))
                tracks.size - 1
            } else {
                -1
            }
            // 最后一条声明轨定轨时立即回放早期暂存样本，避免片头帧被延迟到 finish() 尾部。
            drainDeferred()
            return trackId
        }

        override fun onTracksReady() = drainDeferred()

        override fun onSample(
            trackId: Int,
            mimeType: String?,
            data: ByteArray,
            timeUs: Long,
            keyframe: Boolean
        ) {
            val track = tracks[trackId]
            val formatted = if (track.isVideo) {
                MuxCodecConfig.normalizeVideoSampleForMp4(
                    data,
                    fromLengthPrefixed = sourceKind != MuxInput.Kind.TS
                )
            } else {
                data
            }
            if (deferral.offer(DeferredSample(trackId, formatted, timeUs, keyframe))) return
            drainDeferred()
            writeSample(trackId, formatted, timeUs, keyframe)
        }

        private fun drainDeferred() {
            deferral.markTracksReady().forEach { (trackId, data, timeUs, keyframe) ->
                writeSample(trackId, data, timeUs, keyframe)
            }
        }

        private fun writeSample(trackId: Int, data: ByteArray, timeUs: Long, keyframe: Boolean) {
            if (data.isEmpty()) return
            if (!started) { muxer.start(); started = true }
            val track = tracks[trackId]
            val clamped = if (timeUs < 0L) 0L else timeUs
            val pts = if (clamped > track.lastTimeUs) clamped else track.lastTimeUs
            track.lastTimeUs = pts
            val info = MediaCodec.BufferInfo().apply {
                size = data.size
                presentationTimeUs = pts
                flags = if (keyframe) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0
            }
            muxer.writeSampleData(track.muxerIndex, java.nio.ByteBuffer.wrap(data), info)
            track.sampleCount++
        }

        override fun finish() {
            deferral.releaseAll().forEach { (trackId, data, timeUs, keyframe) -> writeSample(trackId, data, timeUs, keyframe) }
            if (!started) throw IllegalStateException("未读取到任何音视频样本，无法封装 MP4")
            if (tracks.any { it.sampleCount == 0 }) throw IllegalStateException("存在无样本轨道，无法封装 MP4")
            muxer.stop()
        }
    }

    private class MkvSink(
        private val output: MkvSeekableOutput,
        private val sourceKind: MuxInput.Kind
    ) : DemuxSink {
        private val tracks = ArrayList<MkvTrackEntry>()
        private var muxer: SimpleMkvMuxer? = null
        private val deferral = MuxSampleDeferral()

        private class MkvTrackEntry(val track: SimpleMkvMuxer.MkvTrack) {
            var lastTimeNs = Long.MIN_VALUE
        }

        override fun onTrackDeclared() = deferral.expectTrack()

        override fun onFormat(format: Format): Int {
            val track = if (muxer != null) null else buildMkvTrack(format, tracks.size + 1)
            deferral.onFormatResolved()
            val trackId = if (track != null) {
                tracks.add(MkvTrackEntry(track))
                tracks.size - 1
            } else {
                -1
            }
            drainDeferred()
            return trackId
        }

        override fun onTracksReady() = drainDeferred()

        override fun onSample(
            trackId: Int,
            mimeType: String?,
            data: ByteArray,
            timeUs: Long,
            keyframe: Boolean
        ) {
            val entry = tracks[trackId]
            val formatted = if (entry.track.trackType == SimpleMkvMuxer.MkvTrackType.VIDEO) {
                MuxCodecConfig.normalizeVideoSampleForMkv(
                    data,
                    fromAnnexB = sourceKind == MuxInput.Kind.TS
                )
            } else {
                data
            }
            if (deferral.offer(DeferredSample(trackId, formatted, timeUs, keyframe))) return
            drainDeferred()
            writeSample(trackId, formatted, timeUs, keyframe)
        }

        private fun drainDeferred() {
            deferral.markTracksReady().forEach { (trackId, data, timeUs, keyframe) ->
                writeSample(trackId, data, timeUs, keyframe)
            }
        }

        private fun writeSample(trackId: Int, data: ByteArray, timeUs: Long, keyframe: Boolean) {
            ensureStarted()
            val entry = tracks[trackId]
            val ns = if (timeUs * 1000L > entry.lastTimeNs) timeUs * 1000L else entry.lastTimeNs
            entry.lastTimeNs = ns
            muxer!!.writeSample(trackId + 1, data, ns, keyframe)
        }

        override fun finish() {
            deferral.releaseAll().forEach { (trackId, data, timeUs, keyframe) ->
                writeSample(trackId, data, timeUs, keyframe)
            }
            ensureStarted()
            muxer!!.finish()
        }

        private fun ensureStarted() {
            if (muxer == null) {
                if (tracks.isEmpty()) {
                    throw IllegalStateException("未识别到支持的音视频轨，无法封装 MKV")
                }
                val m = SimpleMkvMuxer(output, tracks.map { it.track })
                m.writeHeader()
                muxer = m
            }
        }
    }

    internal fun buildMediaFormat(format: Format): MediaFormat? {
        val mime = format.sampleMimeType ?: return null
        val isVideo = mime == MimeTypes.VIDEO_H264 || mime == MimeTypes.VIDEO_H265
        val isAudio = mime == MimeTypes.AUDIO_AAC
        if (!isVideo && !isAudio) return null
        val csd = MuxCodecConfig.buildMp4Csd(
            mimeType = mime,
            initData = format.initializationData,
            sampleRate = format.sampleRate,
            channelCount = format.channelCount
        )
        val mf = MediaFormat()
        mf.setString(MediaFormat.KEY_MIME, mime)
        mf.setByteBuffer("csd-0", java.nio.ByteBuffer.wrap(csd.csd0))
        csd.csd1?.let { mf.setByteBuffer("csd-1", java.nio.ByteBuffer.wrap(it)) }
        if (isVideo) {
            if (format.width > 0) mf.setInteger(MediaFormat.KEY_WIDTH, format.width)
            if (format.height > 0) mf.setInteger(MediaFormat.KEY_HEIGHT, format.height)
            if (format.rotationDegrees != 0) mf.setInteger(MediaFormat.KEY_ROTATION, format.rotationDegrees)
        } else {
            if (format.channelCount > 0) mf.setInteger(MediaFormat.KEY_CHANNEL_COUNT, format.channelCount)
            if (format.sampleRate > 0) mf.setInteger(MediaFormat.KEY_SAMPLE_RATE, format.sampleRate)
            if (format.maxInputSize != Format.NO_VALUE && format.maxInputSize > 0) {
                mf.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, format.maxInputSize)
            }
        }
        return mf
    }

    internal fun buildMkvTrack(
        format: Format,
        trackNumber: Int
    ): SimpleMkvMuxer.MkvTrack? {
        val mime = format.sampleMimeType ?: return null
        val isVideo = mime == MimeTypes.VIDEO_H264 || mime == MimeTypes.VIDEO_H265
        val isAudio = mime == MimeTypes.AUDIO_AAC
        if (!isVideo && !isAudio) return null
        val codecId = when {
            mime == MimeTypes.VIDEO_H264 -> SimpleMkvMuxer.MkvTrack.CODEC_AVC
            mime == MimeTypes.VIDEO_H265 -> SimpleMkvMuxer.MkvTrack.CODEC_HEVC
            else -> SimpleMkvMuxer.MkvTrack.CODEC_AAC
        }
        val codecPrivate = codecConfigFor(format)
        return if (isVideo) {
            SimpleMkvMuxer.MkvTrack(
                trackNumber = trackNumber,
                trackType = SimpleMkvMuxer.MkvTrackType.VIDEO,
                codecId = codecId,
                codecPrivate = codecPrivate,
                width = format.width,
                height = format.height,
                defaultDurationNs = if (format.frameRate > 0f) {
                    (1_000_000_000.0 / format.frameRate).toLong()
                } else {
                    0L
                }
            )
        } else {
            SimpleMkvMuxer.MkvTrack(
                trackNumber = trackNumber,
                trackType = SimpleMkvMuxer.MkvTrackType.AUDIO,
                codecId = codecId,
                codecPrivate = codecPrivate,
                sampleRate = format.sampleRate,
                channels = format.channelCount
            )
        }
    }

    @VisibleForTesting
    fun codecConfigFor(format: Format): ByteArray = MuxCodecConfig.buildMkvCodecPrivate(
        mimeType = format.sampleMimeType.orEmpty(),
        initData = format.initializationData,
        sampleRate = format.sampleRate,
        channelCount = format.channelCount
    )

    interface PositionAwareReader : DataReader {
        fun seek(absolute: Long)
        fun close()
    }
}
