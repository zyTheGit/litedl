package com.litedl.app.engine

import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.io.FileOutputStream
import java.io.IOException

/**
 * 为下载任务生成分片/分块工作单元（含 M3U8 独立音轨与 init map 下载）。
 */
internal class HlsUnitBuilder(
    private val prober: SourceProber,
    private val httpClient: OkHttpClient
) {
    fun buildUnits(
        taskId: String,
        sourceType: SourceType,
        selectedVariantUrl: String,
        selectedAudioUrl: String,
        totalBytes: Long,
        supportsRange: Boolean,
        headers: Map<String, String>,
        tempDir: File
    ): List<DownloadUnitRecord> {
        if (sourceType == SourceType.M3U8) {
            return buildM3u8Units(
                taskId = taskId,
                videoPlaylistUrl = selectedVariantUrl,
                audioPlaylistUrl = selectedAudioUrl.trim(),
                headers = headers,
                tempDir = tempDir
            )
        }
        return buildDirectUnits(
            taskId = taskId,
            url = selectedVariantUrl,
            totalBytes = totalBytes,
            supportsRange = supportsRange,
            tempDir = tempDir
        )
    }

    private fun buildM3u8Units(
        taskId: String,
        videoPlaylistUrl: String,
        audioPlaylistUrl: String,
        headers: Map<String, String>,
        tempDir: File
    ): List<DownloadUnitRecord> {
        val videoPlaylist = prober.fetchMediaPlaylist(videoPlaylistUrl, headers)
        validateMediaPlaylist(videoPlaylist, trackLabel = "视频")

        val hasAudio = audioPlaylistUrl.isNotEmpty()
        val audioPlaylist = if (hasAudio) {
            val fetched = try {
                prober.fetchMediaPlaylist(audioPlaylistUrl, headers)
            } catch (e: Exception) {
                throw IllegalStateException("音频轨清单获取失败：${e.message ?: "请求异常"}", e)
            }
            validateMediaPlaylist(fetched, trackLabel = "音频")
            fetched
        } else {
            null
        }

        videoPlaylist.initMapUrl?.let { mapUrl ->
            downloadInitMap(mapUrl, headers, File(tempDir, "init.mp4"))
        }
        audioPlaylist?.initMapUrl?.let { mapUrl ->
            downloadInitMap(mapUrl, headers, File(tempDir, "audio_init.mp4"))
        }

        val videoUnits = videoPlaylist.segments.map { seg ->
            val segName = if (hasAudio) "v_${seg.index}.seg" else "${seg.index}.seg"
            DownloadUnitRecord(
                taskId = taskId,
                unitIndex = seg.index,
                url = seg.url,
                rangeStart = 0L,
                rangeEnd = -1L,
                downloadedOffset = 0L,
                keyUrl = seg.keyUrl,
                keyIv = seg.keyIvHex,
                status = UnitStatus.PENDING,
                tempPath = File(tempDir, segName).absolutePath,
                retryCount = 0,
                trackType = UnitTrackType.VIDEO
            )
        }

        if (audioPlaylist == null) return videoUnits

        val baseIndex = videoUnits.size
        val audioUnits = audioPlaylist.segments.map { seg ->
            DownloadUnitRecord(
                taskId = taskId,
                unitIndex = baseIndex + seg.index,
                url = seg.url,
                rangeStart = 0L,
                rangeEnd = -1L,
                downloadedOffset = 0L,
                keyUrl = seg.keyUrl,
                keyIv = seg.keyIvHex,
                status = UnitStatus.PENDING,
                tempPath = File(tempDir, "a_${seg.index}.seg").absolutePath,
                retryCount = 0,
                trackType = UnitTrackType.AUDIO
            )
        }
        return videoUnits + audioUnits
    }

    private fun validateMediaPlaylist(playlist: MediaPlaylist, trackLabel: String) {
        if (playlist.isDrm) {
            throw IllegalStateException("暂不支持 DRM 受保护视频")
        }
        if (playlist.isLive) {
            throw IllegalStateException("暂不支持无限直播流下载")
        }
        if (playlist.segments.isEmpty()) {
            throw IllegalStateException("${trackLabel}媒体清单中未找到任何分片")
        }
    }

    private fun buildDirectUnits(
        taskId: String,
        url: String,
        totalBytes: Long,
        supportsRange: Boolean,
        tempDir: File
    ): List<DownloadUnitRecord> {
        val partPath = File(tempDir, "output.part").absolutePath
        if (supportsRange && totalBytes > 0L) {
            val ranges = SchedulerPolicy.computeRangeChunks(totalBytes)
            return ranges.mapIndexed { idx, range ->
                DownloadUnitRecord(
                    taskId = taskId,
                    unitIndex = idx,
                    url = url,
                    rangeStart = range.first,
                    rangeEnd = range.last,
                    downloadedOffset = 0L,
                    keyUrl = null,
                    keyIv = null,
                    status = UnitStatus.PENDING,
                    tempPath = partPath,
                    retryCount = 0,
                    trackType = UnitTrackType.VIDEO
                )
            }
        }
        return listOf(
            DownloadUnitRecord(
                taskId = taskId,
                unitIndex = 0,
                url = url,
                rangeStart = 0L,
                rangeEnd = -1L,
                downloadedOffset = 0L,
                keyUrl = null,
                keyIv = null,
                status = UnitStatus.PENDING,
                tempPath = partPath,
                retryCount = 0,
                trackType = UnitTrackType.VIDEO
            )
        )
    }

    private fun downloadInitMap(
        url: String,
        headers: Map<String, String>,
        destFile: File
    ) {
        val builder = Request.Builder().url(url)
        for ((k, v) in headers) {
            if (k.isNotBlank() && v.isNotBlank()) builder.header(k, v)
        }
        httpClient.newCall(builder.get().build()).execute().use { resp ->
            if (!resp.isSuccessful) {
                throw IOException("获取初始化分片失败，HTTP ${resp.code}")
            }
            val body = resp.body ?: throw IOException("初始化分片响应为空")
            body.byteStream().use { input ->
                FileOutputStream(destFile).use { out ->
                    input.copyTo(out)
                }
            }
            if (destFile.length() <= 0L) {
                throw IOException("初始化分片内容为空")
            }
        }
    }
}
