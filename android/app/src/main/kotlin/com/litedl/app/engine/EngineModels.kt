package com.litedl.app.engine

import org.json.JSONArray
import org.json.JSONObject

enum class SourceType {
    M3U8,
    MP4,
    MKV
}

enum class TargetFormat {
    MP4,
    MKV,
    TS;

    val extension: String
        get() = name.lowercase()
}

enum class TaskStatus {
    QUEUED,
    DOWNLOADING,
    PAUSED,
    MERGING,
    COMPLETED,
    FAILED;

    val isActiveGroup: Boolean
        get() = this != COMPLETED
}

enum class UnitStatus {
    PENDING,
    DONE,
    FAILED
}

enum class UnitTrackType {
    VIDEO,
    AUDIO
}

data class VideoVariant(
    val url: String,
    val qualityLabel: String,
    val codecLabel: String,
    val bandwidth: Long = 0L,
    val width: Int = 0,
    val height: Int = 0,
    val estimatedBytes: Long = 0L,
    val audioGroupId: String = "",
    val subtitleGroupId: String = "",
    val audioTracks: List<AudioTrackOption> = emptyList(),
    val subtitleTracks: List<SubtitleTrack> = emptyList(),
    val hasSeparateAudio: Boolean = audioTracks.isNotEmpty()
) {
    val defaultAudioTrack: AudioTrackOption?
        get() = HlsAudioParser.selectDefaultAudioTrack(audioTracks)

    fun toJson(): JSONObject = JSONObject().apply {
        put("url", url)
        put("qualityLabel", qualityLabel)
        put("codecLabel", codecLabel)
        put("bandwidth", bandwidth)
        put("width", width)
        put("height", height)
        put("estimatedBytes", estimatedBytes)
        if (audioGroupId.isNotEmpty()) put("audioGroupId", audioGroupId)
        if (subtitleGroupId.isNotEmpty()) put("subtitleGroupId", subtitleGroupId)
        if (audioTracks.isNotEmpty()) {
            put("audioTracks", AudioTrackOption.listToJsonArray(audioTracks))
        }
        if (hasSeparateAudio) put("hasSeparateAudio", true)
        if (subtitleTracks.isNotEmpty()) {
            put("subtitleTracks", SubtitleTrack.listToJsonArray(subtitleTracks))
        }
    }

    fun toMap(): Map<String, Any?> = mapOf(
        "url" to url,
        "qualityLabel" to qualityLabel,
        "codecLabel" to codecLabel,
        "bandwidth" to bandwidth,
        "width" to width,
        "height" to height,
        "estimatedBytes" to estimatedBytes,
        "audioGroupId" to audioGroupId,
        "subtitleGroupId" to subtitleGroupId,
        "audioTracks" to audioTracks.map { it.toMap() },
        "subtitleTracks" to subtitleTracks.map { it.toMap() },
        "hasSeparateAudio" to hasSeparateAudio
    )

    companion object {
        fun fromJson(obj: JSONObject): VideoVariant {
            val tracks = AudioTrackOption.listFromJsonArray(obj.optJSONArray("audioTracks"))
            return VideoVariant(
                url = obj.optString("url", ""),
                qualityLabel = obj.optString("qualityLabel", "未知画质"),
                codecLabel = obj.optString("codecLabel", "UNKNOWN"),
                bandwidth = obj.optLong("bandwidth", 0L),
                width = obj.optInt("width", 0),
                height = obj.optInt("height", 0),
                estimatedBytes = obj.optLong("estimatedBytes", 0L),
                audioGroupId = obj.optString("audioGroupId", ""),
                subtitleGroupId = obj.optString("subtitleGroupId", ""),
                audioTracks = tracks,
                subtitleTracks = SubtitleTrack.listFromJsonArray(obj.optJSONArray("subtitleTracks")),
                hasSeparateAudio = obj.optBoolean("hasSeparateAudio", tracks.isNotEmpty())
            )
        }

        fun listToJsonString(variants: List<VideoVariant>): String {
            val arr = JSONArray()
            for (v in variants) {
                arr.put(v.toJson())
            }
            return arr.toString()
        }

        fun listFromJsonString(raw: String?): List<VideoVariant> {
            if (raw.isNullOrBlank()) return emptyList()
            val arr = JSONArray(raw)
            val result = ArrayList<VideoVariant>(arr.length())
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                result.add(fromJson(obj))
            }
            return result
        }
    }
}

data class ProbeResult(
    val sourceUrl: String,
    val sourceType: SourceType,
    val isLive: Boolean,
    val isDrm: Boolean,
    val durationSec: Double,
    val totalBytes: Long,
    val supportsRange: Boolean,
    val suggestedName: String,
    val isFmp4: Boolean,
    val variants: List<VideoVariant>
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "sourceUrl" to sourceUrl,
        "sourceType" to sourceType.name,
        "isLive" to isLive,
        "isDrm" to isDrm,
        "durationSec" to durationSec,
        "totalBytes" to totalBytes,
        "supportsRange" to supportsRange,
        "suggestedName" to suggestedName,
        "isFmp4" to isFmp4,
        "variants" to variants.map { it.toMap() }
    )
}

data class SniffSummary(
    val sourceUrl: String,
    val sourceType: SourceType,
    val isLive: Boolean,
    val isDrm: Boolean,
    val durationSec: Double,
    val totalBytes: Long,
    val supportsRange: Boolean,
    val qualityLabel: String,
    val codecLabel: String,
    val multiVariant: Boolean,
    val isEncrypted: Boolean,
    val hasSeparateAudio: Boolean = false
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "sourceUrl" to sourceUrl,
        "sourceType" to sourceType.name,
        "isLive" to isLive,
        "isDrm" to isDrm,
        "durationSec" to durationSec,
        "totalBytes" to totalBytes,
        "supportsRange" to supportsRange,
        "qualityLabel" to qualityLabel,
        "codecLabel" to codecLabel,
        "multiVariant" to multiVariant,
        "isEncrypted" to isEncrypted,
        "hasSeparateAudio" to hasSeparateAudio
    )
}

data class MediaSegment(
    val index: Int,
    val url: String,
    val durationSec: Double,
    val keyUrl: String? = null,
    val keyIvHex: String? = null
)

data class MediaPlaylist(
    val segments: List<MediaSegment>,
    val initMapUrl: String? = null,
    val isLive: Boolean = false,
    val isDrm: Boolean = false,
    val isFmp4: Boolean = false,
    val totalDurationSec: Double = 0.0
)

data class DownloadTaskRecord(
    val id: String,
    val name: String,
    val sourceUrl: String,
    val sourceType: SourceType,
    val selectedVariantUrl: String,
    val qualityLabel: String,
    val codecLabel: String,
    val variantsJson: String,
    val targetFormat: TargetFormat,
    val headersJson: String,
    val status: TaskStatus,
    val queueOrder: Int,
    val totalBytes: Long,
    val downloadedBytes: Long,
    val totalUnits: Int,
    val completedUnits: Int,
    val outputPath: String?,
    val errorMsg: String?,
    val createdAt: Long,
    val updatedAt: Long,
    val speedBytesPerSec: Long = 0L,
    val selectedAudioUrl: String = "",
    val audioLabel: String = ""
) {
    fun progress(): Double {
        if (status == TaskStatus.COMPLETED) return 1.0
        if (totalBytes > 0L) {
            return (downloadedBytes.toDouble() / totalBytes.toDouble()).coerceIn(0.0, 1.0)
        }
        if (totalUnits > 0) {
            return (completedUnits.toDouble() / totalUnits.toDouble()).coerceIn(0.0, 1.0)
        }
        return 0.0
    }

    fun toMap(): Map<String, Any?> = mapOf(
        "id" to id,
        "name" to name,
        "sourceUrl" to sourceUrl,
        "sourceType" to sourceType.name,
        "selectedVariantUrl" to selectedVariantUrl,
        "qualityLabel" to qualityLabel,
        "codecLabel" to codecLabel,
        "variants" to VideoVariant.listFromJsonString(variantsJson).map { it.toMap() },
        "targetFormat" to targetFormat.name,
        "headers" to JsonHeaders.fromJsonString(headersJson),
        "status" to status.name,
        "queueOrder" to queueOrder,
        "totalBytes" to totalBytes,
        "downloadedBytes" to downloadedBytes,
        "totalUnits" to totalUnits,
        "completedUnits" to completedUnits,
        "progress" to progress(),
        "speedBytesPerSec" to speedBytesPerSec,
        "outputPath" to outputPath,
        "errorMsg" to errorMsg,
        "createdAt" to createdAt,
        "updatedAt" to updatedAt,
        "selectedAudioUrl" to selectedAudioUrl,
        "audioLabel" to audioLabel
    )
}

data class DownloadUnitRecord(
    val taskId: String,
    val unitIndex: Int,
    val url: String,
    val rangeStart: Long,
    val rangeEnd: Long,
    val downloadedOffset: Long,
    val keyUrl: String?,
    val keyIv: String?,
    val status: UnitStatus,
    val tempPath: String,
    val retryCount: Int,
    val trackType: UnitTrackType = UnitTrackType.VIDEO
)

data class EngineConfig(
    val maxThreads: Int = 8,
    val maxConcurrentTasks: Int = 2,
    val maxBytesPerSec: Long = 0L,
    val wifiOnly: Boolean = true,
    val preferH265: Boolean = true,
    val completionVibration: Boolean = true,
    val completionSound: Boolean = true,
    val saveDirUri: String? = null,
    val proxyMode: String = "NONE",
    val proxyHost: String = "",
    val proxyPort: Int = 0
) {
    fun clamped(): EngineConfig = copy(
        maxThreads = maxThreads.coerceIn(1, 32),
        maxConcurrentTasks = maxConcurrentTasks.coerceIn(1, 5),
        maxBytesPerSec = maxBytesPerSec.coerceAtLeast(0L),
        proxyHost = proxyHost.trim(),
        proxyPort = proxyPort.coerceIn(0, 65535)
    )
}

object JsonHeaders {
    fun toJsonString(headers: Map<String, String>): String {
        val obj = JSONObject()
        for ((k, v) in headers) {
            if (v.isNotBlank()) {
                obj.put(k, v)
            }
        }
        return obj.toString()
    }

    fun fromJsonString(raw: String?): Map<String, String> {
        if (raw.isNullOrBlank()) return emptyMap()
        val obj = JSONObject(raw)
        val result = LinkedHashMap<String, String>()
        val keys = obj.keys()
        while (keys.hasNext()) {
            val k = keys.next()
            val v = obj.optString(k, "")
            if (v.isNotBlank()) {
                result[k] = v
            }
        }
        return result
    }
}
