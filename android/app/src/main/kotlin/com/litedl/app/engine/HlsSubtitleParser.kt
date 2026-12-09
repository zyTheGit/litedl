package com.litedl.app.engine

import java.net.URI
import org.json.JSONArray
import org.json.JSONObject

/**
 * HLS Master Playlist 中的外挂字幕轨描述（RFC 8216 `#EXT-X-MEDIA:TYPE=SUBTITLES`）。
 */
data class SubtitleTrack(
    val name: String,
    val language: String,
    val uri: String,
    val groupId: String = "",
    val isDefault: Boolean = false,
    val autoSelect: Boolean = false
) {
    fun toJson(): JSONObject = JSONObject(toMap())

    fun toMap(): Map<String, Any?> = mapOf(
        "name" to name,
        "language" to language,
        "url" to uri,
        "groupId" to groupId,
        "isDefault" to isDefault,
        "autoSelect" to autoSelect
    )

    companion object {
        fun listToJsonArray(tracks: List<SubtitleTrack>): JSONArray = JSONArray().apply {
            tracks.forEach { put(it.toJson()) }
        }

        fun listFromJsonArray(array: JSONArray?): List<SubtitleTrack> {
            if (array == null) return emptyList()
            return buildList {
                for (index in 0 until array.length()) {
                    val item = array.optJSONObject(index) ?: continue
                    val url = item.optString("url", "")
                    if (url.isBlank()) continue
                    add(
                        SubtitleTrack(
                            name = item.optString("name", ""),
                            language = item.optString("language", ""),
                            uri = url,
                            groupId = item.optString("groupId", ""),
                            isDefault = item.optBoolean("isDefault", false),
                            autoSelect = item.optBoolean("autoSelect", false)
                        )
                    )
                }
            }
        }
    }
}

/**
 * 纯 Kotlin HLS 字幕轨解析器（无 Android 框架依赖）。
 */
object HlsSubtitleParser {

    fun parseSubtitles(masterUrl: String, masterPlaylistText: String): List<SubtitleTrack> {
        if (masterPlaylistText.isBlank()) return emptyList()
        val tracks = ArrayList<SubtitleTrack>()
        for (rawLine in masterPlaylistText.lines()) {
            val line = rawLine.trim()
            if (!line.startsWith("#EXT-X-MEDIA:", ignoreCase = true)) continue
            val attrs = HlsAudioParser.parseAttributes(line.substringAfter(':'))
            if (!attrs["TYPE"].equals("SUBTITLES", ignoreCase = true)) continue
            val rawUri = attrs["URI"]?.trim().orEmpty()
            if (rawUri.isEmpty()) continue
            tracks.add(
                SubtitleTrack(
                    name = attrs["NAME"]?.trim().orEmpty(),
                    language = attrs["LANGUAGE"]?.trim().orEmpty(),
                    uri = resolveRelativeUrl(masterUrl, rawUri),
                    groupId = attrs["GROUP-ID"]?.trim().orEmpty(),
                    isDefault = attrs["DEFAULT"].equals("YES", ignoreCase = true),
                    autoSelect = attrs["AUTOSELECT"].equals("YES", ignoreCase = true)
                )
            )
        }
        return tracks
    }

    internal fun resolveRelativeUrl(baseUrl: String, relative: String): String {
        val clean = relative.trim()
        if (clean.startsWith("http://", ignoreCase = true) ||
            clean.startsWith("https://", ignoreCase = true)
        ) {
            return clean
        }
        return runCatching {
            URI(baseUrl).resolve(clean).toString()
        }.getOrDefault(clean)
    }
}
