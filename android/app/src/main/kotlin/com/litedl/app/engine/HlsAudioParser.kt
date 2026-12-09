package com.litedl.app.engine

import org.json.JSONArray
import org.json.JSONObject

/**
 * HLS Master Playlist 中的独立音频轨描述（RFC 8216 `#EXT-X-MEDIA:TYPE=AUDIO`）。
 */
data class AudioTrackOption(
    val groupId: String,
    val url: String,
    val name: String,
    val language: String = "",
    val isDefault: Boolean = false,
    val autoSelect: Boolean = false,
    val channels: String = "",
    val codecs: String = ""
) {
    val displayLabel: String
        get() {
            val cleanName = name.trim()
            val cleanLang = language.trim()
            return when {
                cleanName.isNotBlank() && cleanLang.isNotBlank() &&
                    !cleanName.equals(cleanLang, ignoreCase = true) -> "$cleanName · $cleanLang"
                cleanName.isNotBlank() -> cleanName
                cleanLang.isNotBlank() -> cleanLang
                else -> "默认音轨"
            }
        }

    fun toJson(): JSONObject = JSONObject().apply {
        put("groupId", groupId)
        put("url", url)
        put("name", name)
        put("language", language)
        put("isDefault", isDefault)
        put("autoSelect", autoSelect)
        put("channels", channels)
        put("codecs", codecs)
    }

    fun toMap(): Map<String, Any?> = mapOf(
        "groupId" to groupId,
        "url" to url,
        "name" to name,
        "language" to language,
        "isDefault" to isDefault,
        "autoSelect" to autoSelect,
        "channels" to channels,
        "codecs" to codecs,
        "displayLabel" to displayLabel
    )

    companion object {
        fun fromJson(obj: JSONObject): AudioTrackOption = AudioTrackOption(
            groupId = obj.optString("groupId", ""),
            url = obj.optString("url", ""),
            name = obj.optString("name", ""),
            language = obj.optString("language", ""),
            isDefault = obj.optBoolean("isDefault", false),
            autoSelect = obj.optBoolean("autoSelect", false),
            channels = obj.optString("channels", ""),
            codecs = obj.optString("codecs", "")
        )

        fun listToJsonArray(tracks: List<AudioTrackOption>): JSONArray {
            val arr = JSONArray()
            for (track in tracks) {
                arr.put(track.toJson())
            }
            return arr
        }

        fun listFromJsonArray(arr: JSONArray?): List<AudioTrackOption> {
            if (arr == null || arr.length() == 0) return emptyList()
            val out = ArrayList<AudioTrackOption>(arr.length())
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val option = fromJson(obj)
                if (option.url.isNotBlank()) out.add(option)
            }
            return out
        }
    }
}

/**
 * 纯 Kotlin HLS Master Playlist 音画分离解析与选轨辅助器（无 Android 框架依赖）。
 */
object HlsAudioParser {

    private val attrRegex = Regex("""([A-Z0-9-]+)=("([^"]*)"|[^,]*)""")

    fun parseAttributes(attrText: String): Map<String, String> {
        val map = LinkedHashMap<String, String>()
        for (match in attrRegex.findAll(attrText)) {
            val key = match.groupValues[1].uppercase()
            val quoted = match.groupValues[3]
            val raw = match.groupValues[2]
            val value = if (raw.startsWith("\"")) quoted else raw
            map[key] = value.trim()
        }
        return map
    }

    /**
     * 两遍扫描 Master Playlist：`#EXT-X-MEDIA:TYPE=AUDIO` 可能出现在 `#EXT-X-STREAM-INF`
     * 之前或之后，先收集有效独立音轨组，再解析视频变体并按 `GROUP-ID` 绑定。
     */
    fun parseMasterVariants(
        baseUrl: String,
        text: String,
        preferH265: Boolean,
        resolveUrl: (String, String) -> String
    ): List<VideoVariant> {
        val lines = text.lines()
        val audioGroups = LinkedHashMap<String, MutableList<AudioTrackOption>>()

        for (rawLine in lines) {
            val line = rawLine.trim()
            if (!line.startsWith("#EXT-X-MEDIA:", ignoreCase = true)) continue
            val attrs = parseAttributes(line.substringAfter(':'))
            if (!attrs["TYPE"].equals("AUDIO", ignoreCase = true)) continue
            val groupId = attrs["GROUP-ID"]?.trim().orEmpty()
            val rawUri = attrs["URI"]?.trim().orEmpty()
            // RFC 8216：省略 URI 表示音频已复用在视频流内，不视作独立音轨。
            if (groupId.isEmpty() || rawUri.isEmpty()) continue
            val resolvedUri = resolveUrl(baseUrl, rawUri)
            val option = AudioTrackOption(
                groupId = groupId,
                url = resolvedUri,
                name = attrs["NAME"]?.trim().orEmpty(),
                language = attrs["LANGUAGE"]?.trim().orEmpty(),
                isDefault = attrs["DEFAULT"].equals("YES", ignoreCase = true),
                autoSelect = attrs["AUTOSELECT"].equals("YES", ignoreCase = true),
                channels = attrs["CHANNELS"]?.trim().orEmpty(),
                codecs = attrs["CODECS"]?.trim().orEmpty()
            )
            audioGroups.getOrPut(groupId) { ArrayList() }.add(option)
        }

        val variants = ArrayList<VideoVariant>()
        var pendingAttrs: Map<String, String>? = null
        for (rawLine in lines) {
            val line = rawLine.trim()
            if (line.isEmpty()) continue
            if (line.startsWith("#EXT-X-STREAM-INF:", ignoreCase = true)) {
                pendingAttrs = parseAttributes(line.substringAfter(':'))
            } else if (!line.startsWith("#") && pendingAttrs != null) {
                val attrs = pendingAttrs
                pendingAttrs = null
                val resolvedUrl = resolveUrl(baseUrl, line)
                val bandwidth = attrs["BANDWIDTH"]?.toLongOrNull() ?: 0L
                val (width, height) = parseResolution(attrs["RESOLUTION"].orEmpty())
                val codecLabel = detectCodecLabel(attrs["CODECS"].orEmpty())
                val qualityLabel = when {
                    height > 0 -> "${height}p"
                    bandwidth > 0L -> "${(bandwidth / 1000L).coerceAtLeast(1L)}kbps"
                    else -> "默认画质"
                }
                val audioGroupId = attrs["AUDIO"]?.trim().orEmpty()
                val subtitleGroupId = attrs["SUBTITLES"]?.trim().orEmpty()
                val tracks = if (audioGroupId.isNotEmpty()) {
                    audioGroups[audioGroupId].orEmpty().toList()
                } else {
                    emptyList()
                }
                variants.add(
                    VideoVariant(
                        url = resolvedUrl,
                        qualityLabel = qualityLabel,
                        codecLabel = codecLabel,
                        bandwidth = bandwidth,
                        width = width,
                        height = height,
                        audioGroupId = audioGroupId,
                        subtitleGroupId = subtitleGroupId,
                        audioTracks = tracks,
                        hasSeparateAudio = tracks.isNotEmpty()
                    )
                )
            }
        }

        return variants.sortedWith { a, b ->
            val heightCmp = b.height.compareTo(a.height)
            if (heightCmp != 0) return@sortedWith heightCmp
            if (preferH265) {
                val aHevc = if (a.codecLabel == "H.265") 1 else 0
                val bHevc = if (b.codecLabel == "H.265") 1 else 0
                val codecCmp = bHevc.compareTo(aHevc)
                if (codecCmp != 0) return@sortedWith codecCmp
            }
            b.bandwidth.compareTo(a.bandwidth)
        }
    }

    /** 选轨优先级：DEFAULT=YES → AUTOSELECT=YES → 首个有效 URI 音轨。 */
    fun selectDefaultAudioTrack(tracks: List<AudioTrackOption>): AudioTrackOption? {
        val valid = tracks.filter { it.url.isNotBlank() }
        if (valid.isEmpty()) return null
        return valid.firstOrNull { it.isDefault }
            ?: valid.firstOrNull { it.autoSelect }
            ?: valid.first()
    }

    fun resolveAudioTrack(
        variant: VideoVariant?,
        requestedAudioUrl: String?
    ): AudioTrackOption? {
        val tracks = variant?.audioTracks.orEmpty()
        val req = requestedAudioUrl?.trim().orEmpty()
        if (req.isNotEmpty()) {
            tracks.firstOrNull { it.url == req }?.let { return it }
            if (variant?.hasSeparateAudio == true) {
                return AudioTrackOption(groupId = variant.audioGroupId, url = req, name = "音轨")
            }
        }
        return selectDefaultAudioTrack(tracks)
    }

    /** 切换画质时按语言/名称延续原任务的音轨偏好。 */
    fun matchPreferredAudioTrack(
        targetVariant: VideoVariant,
        previousAudioUrl: String,
        previousAudioLabel: String,
        allVariants: List<VideoVariant>
    ): AudioTrackOption? {
        val targetTracks = targetVariant.audioTracks
        if (targetTracks.isEmpty()) return null
        val prevTrack = allVariants
            .asSequence()
            .flatMap { it.audioTracks.asSequence() }
            .firstOrNull { it.url == previousAudioUrl }

        if (prevTrack != null) {
            targetTracks.firstOrNull {
                it.language.equals(prevTrack.language, ignoreCase = true) &&
                    it.name.equals(prevTrack.name, ignoreCase = true)
            }?.let { return it }

            if (prevTrack.language.isNotBlank()) {
                targetTracks.firstOrNull {
                    it.language.equals(prevTrack.language, ignoreCase = true)
                }?.let { return it }
            }
            if (prevTrack.name.isNotBlank()) {
                targetTracks.firstOrNull {
                    it.name.equals(prevTrack.name, ignoreCase = true)
                }?.let { return it }
            }
        }

        if (previousAudioLabel.isNotBlank()) {
            targetTracks.firstOrNull {
                it.displayLabel.equals(previousAudioLabel, ignoreCase = true)
            }?.let { return it }
        }
        return selectDefaultAudioTrack(targetTracks)
    }

    private fun parseResolution(value: String): Pair<Int, Int> {
        val parts = value.lowercase().split('x')
        if (parts.size != 2) return 0 to 0
        val w = parts[0].trim().toIntOrNull() ?: 0
        val h = parts[1].trim().toIntOrNull() ?: 0
        return w to h
    }

    private fun detectCodecLabel(codecs: String): String {
        val lower = codecs.lowercase()
        return when {
            lower.contains("hvc1") || lower.contains("hev1") || lower.contains("hevc") -> "H.265"
            lower.contains("avc1") || lower.contains("h264") -> "H.264"
            else -> "UNKNOWN"
        }
    }
}
