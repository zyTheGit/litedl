package com.litedl.app.muxer

import android.media.MediaCodec
import android.media.MediaMuxer
import androidx.media3.common.Format
import com.litedl.app.engine.DownloadUnitRecord
import com.litedl.app.engine.TargetFormat
import com.litedl.app.engine.UnitTrackType
import java.io.File
import java.io.FileInputStream
import java.nio.ByteBuffer
import kotlin.math.abs

/**
 * 零 FFmpeg 双轨无损合流管线：
 * 协同解复用视频轨与独立音频轨（TS / fMP4 / ADTS），对齐起始 PTS 并按单调递增顺序写入
 * Android `MediaMuxer`（MP4）或纯 Kotlin `SimpleMkvMuxer`（MKV）。
 */
object DualTrackMuxPipeline {

    enum class TrackStreamKind { TS, FMP4, ADTS }

    data class TrackInput(
        val kind: TrackStreamKind,
        val files: List<File>
    )

    private val mp4BoxTypes = setOf("ftyp", "styp", "moov", "moof", "sidx")

    fun remuxDualTrack(
        target: TargetFormat,
        units: List<DownloadUnitRecord>,
        tempDir: File,
        outFile: File
    ) {
        val videoUnits = units.filter { it.trackType == UnitTrackType.VIDEO }
        val audioUnits = units.filter { it.trackType == UnitTrackType.AUDIO }
        val videoInput = buildTrackInput(videoUnits, File(tempDir, "init.mp4"))
        val audioInput = buildTrackInput(audioUnits, File(tempDir, "audio_init.mp4"))
        when (target) {
            TargetFormat.MP4 -> remuxToMp4(videoInput, audioInput, outFile)
            TargetFormat.MKV -> remuxToMkv(videoInput, audioInput, outFile)
            TargetFormat.TS -> throw IllegalArgumentException("音画分离流不支持 TS 输出")
        }
    }

    fun buildTrackInput(units: List<DownloadUnitRecord>, initFile: File?): TrackInput {
        val sorted = units.sortedBy { it.unitIndex }
        if (sorted.isEmpty()) throw IllegalStateException("轨道分片列表为空")
        val segments = sorted.map { unit ->
            val file = File(unit.tempPath)
            if (!file.exists() || file.length() <= 0L) {
                throw IllegalStateException("分片 ${unit.unitIndex} 缺失")
            }
            file
        }
        val hasInit = initFile != null && initFile.exists() && initFile.length() > 0L
        val kind = detectTrackKind(if (hasInit) initFile else null, segments)
        val files = if (hasInit) listOf(initFile) + segments else segments
        return TrackInput(kind = kind, files = files)
    }

    internal fun detectTrackKind(initFile: File?, segments: List<File>): TrackStreamKind {
        if (initFile != null && initFile.exists() && initFile.length() > 0L) {
            return TrackStreamKind.FMP4
        }
        val first = segments.firstOrNull() ?: return TrackStreamKind.TS
        val head = ByteArray(4096)
        val n = FileInputStream(first).use { it.read(head) }.coerceAtLeast(0)
        if (n >= 8) {
            val boxType = String(head, 4, 4, Charsets.US_ASCII)
            if (boxType in mp4BoxTypes) return TrackStreamKind.FMP4
        }
        if (n > 0 && TsSyncOffset.findSyncOffset(head, length = n) >= 0) {
            return TrackStreamKind.TS
        }
        if (n >= 3 && head[0] == 'I'.code.toByte() && head[1] == 'D'.code.toByte() && head[2] == '3'.code.toByte()) {
            return TrackStreamKind.ADTS
        }
        if (n >= 2 && head[0] == 0xFF.toByte() && (head[1].toInt() and 0xF6) == 0xF0) {
            return TrackStreamKind.ADTS
        }
        return TrackStreamKind.TS
    }

    internal fun computePtsBases(videoFirstUs: Long, audioFirstUs: Long): Pair<Long, Long> {
        // 异源时间戳（如视频 0s 起、音频 3600s 起）各自归零；同源小偏移保留真实音画差。
        return if (abs(videoFirstUs - audioFirstUs) > 5_000_000L) {
            videoFirstUs to audioFirstUs
        } else {
            val shared = minOf(videoFirstUs, audioFirstUs)
            shared to shared
        }
    }

    fun remuxToMp4(video: TrackInput, audio: TrackInput, outFile: File) {
        val muxer = MediaMuxer(outFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var videoTrackIdx = -1
        var audioTrackIdx = -1
        var started = false
        var videoSamples = 0
        var audioSamples = 0
        try {
            streamInterleaved(
                video = video,
                audio = audio,
                onFormatsReady = { videoFormat, audioFormat ->
                    val vMf = MuxPipeline.buildMediaFormat(videoFormat)
                        ?: throw IllegalStateException("不支持的视频编码：${videoFormat.sampleMimeType}")
                    val aMf = MuxPipeline.buildMediaFormat(audioFormat)
                        ?: throw IllegalStateException("暂不支持该音频编码（${audioFormat.sampleMimeType}），当前仅支持 AAC 音轨合流")
                    videoTrackIdx = muxer.addTrack(vMf)
                    audioTrackIdx = muxer.addTrack(aMf)
                    muxer.start()
                    started = true
                },
                onVideoSample = { sample, ptsUs ->
                    val normalized = MuxCodecConfig.normalizeVideoSampleForMp4(
                        sample.data,
                        fromLengthPrefixed = video.kind != TrackStreamKind.TS
                    )
                    if (writeMp4Sample(muxer, videoTrackIdx, normalized, ptsUs, sample.keyframe)) {
                        videoSamples++
                    }
                },
                onAudioSample = { sample, ptsUs ->
                    if (writeMp4Sample(muxer, audioTrackIdx, sample.data, ptsUs, sample.keyframe)) {
                        audioSamples++
                    }
                }
            )
            if (!started) throw IllegalStateException("未读取到任何音视频样本，无法封装 MP4")
            if (videoSamples == 0 || audioSamples == 0) {
                throw IllegalStateException("双轨样本不完整（视频 $videoSamples 帧 / 音频 $audioSamples 帧），无法封装 MP4")
            }
            muxer.stop()
        } finally {
            runCatching { muxer.release() }
        }
    }

    fun remuxToMkv(video: TrackInput, audio: TrackInput, outFile: File) {
        val output = FileMkvOutput(outFile)
        try {
            remuxToMkvOutput(video, audio, output)
        } finally {
            output.close()
        }
    }

    internal fun remuxToMkvOutput(
        video: TrackInput,
        audio: TrackInput,
        output: MkvSeekableOutput
    ) {
        var mkvMuxer: SimpleMkvMuxer? = null
        streamInterleaved(
            video = video,
            audio = audio,
            onFormatsReady = { videoFormat, audioFormat ->
                val vTrack = MuxPipeline.buildMkvTrack(videoFormat, trackNumber = 1)
                    ?: throw IllegalStateException("不支持的视频编码：${videoFormat.sampleMimeType}")
                val aTrack = MuxPipeline.buildMkvTrack(audioFormat, trackNumber = 2)
                    ?: throw IllegalStateException("暂不支持该音频编码（${audioFormat.sampleMimeType}），当前仅支持 AAC 音轨合流")
                mkvMuxer = SimpleMkvMuxer(output, listOf(vTrack, aTrack)).also { it.writeHeader() }
            },
            onVideoSample = { sample, ptsUs ->
                val isAnnexB = video.kind == TrackStreamKind.TS ||
                    (video.kind == TrackStreamKind.FMP4 && AnnexBConverter.isAnnexB(sample.data))
                val normalized = MuxCodecConfig.normalizeVideoSampleForMkv(
                    sample.data,
                    fromAnnexB = isAnnexB
                )
                mkvMuxer!!.writeSample(1, normalized, ptsUs * 1000L, sample.keyframe)
            },
            onAudioSample = { sample, ptsUs ->
                mkvMuxer!!.writeSample(2, sample.data, ptsUs * 1000L, sample.keyframe)
            }
        )
        val finished = mkvMuxer ?: throw IllegalStateException("未读取到任何音视频样本，无法封装 MKV")
        finished.finish()
    }

    private fun writeMp4Sample(
        muxer: MediaMuxer,
        trackIdx: Int,
        data: ByteArray,
        ptsUs: Long,
        keyframe: Boolean
    ): Boolean {
        if (data.isEmpty()) return false
        val info = MediaCodec.BufferInfo().apply {
            size = data.size
            presentationTimeUs = if (ptsUs < 0L) 0L else ptsUs
            flags = if (keyframe) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0
        }
        muxer.writeSampleData(trackIdx, ByteBuffer.wrap(data), info)
        return true
    }

    private fun streamInterleaved(
        video: TrackInput,
        audio: TrackInput,
        onFormatsReady: (Format, Format) -> Unit,
        onVideoSample: (BufferedTrackSample, Long) -> Unit,
        onAudioSample: (BufferedTrackSample, Long) -> Unit
    ) {
        val videoCursor = TrackDemuxCursor(video, expectVideo = true)
        val audioCursor = TrackDemuxCursor(audio, expectVideo = false)
        try {
            val vFirst = videoCursor.peekSample()
            val aFirst = audioCursor.peekSample()
            val vFormat = videoCursor.resolvedFormat
                ?: throw IllegalStateException("未从视频流解析到有效 H.264/H.265 视频轨")
            val aFormat = audioCursor.resolvedFormat
                ?: throw IllegalStateException(
                    audioCursor.unsupportedMime?.let { "暂不支持该音频编码（$it），当前仅支持 AAC 音轨合流" }
                        ?: "未从音频流解析到有效 AAC 音轨"
                )
            if (vFirst == null || aFirst == null) {
                throw IllegalStateException("音视频轨道样本为空，无法完成双轨合流")
            }

            onFormatsReady(vFormat, aFormat)
            val (vBaseUs, aBaseUs) = computePtsBases(vFirst.timeUs, aFirst.timeUs)
            var lastVideoUs = Long.MIN_VALUE
            var lastAudioUs = Long.MIN_VALUE

            while (true) {
                val vs = videoCursor.peekSample()
                val asSample = audioCursor.peekSample()
                if (vs == null && asSample == null) break

                val chooseVideo = when {
                    vs == null -> false
                    asSample == null -> true
                    else -> (vs.timeUs - vBaseUs) <= (asSample.timeUs - aBaseUs)
                }
                if (chooseVideo) {
                    val sample = videoCursor.popSample()!!
                    val norm = (sample.timeUs - vBaseUs).coerceAtLeast(0L)
                    val monotonic = MuxTimestamp.next(lastVideoUs, norm)
                    lastVideoUs = monotonic
                    onVideoSample(sample, monotonic)
                } else {
                    val sample = audioCursor.popSample()!!
                    val norm = (sample.timeUs - aBaseUs).coerceAtLeast(0L)
                    val monotonic = MuxTimestamp.next(lastAudioUs, norm)
                    lastAudioUs = monotonic
                    onAudioSample(sample, monotonic)
                }
            }
        } finally {
            videoCursor.close()
            audioCursor.close()
        }
    }
}
