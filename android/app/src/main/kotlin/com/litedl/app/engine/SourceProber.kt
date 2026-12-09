package com.litedl.app.engine

import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.IOException
import java.net.URLDecoder
import java.nio.charset.StandardCharsets

class SourceProber(
    private val httpClient: OkHttpClient
) {
    fun probeUrl(
        url: String,
        headers: Map<String, String> = emptyMap(),
        preferH265: Boolean = true
    ): ProbeResult {
        val trimmed = url.trim()
        require(trimmed.startsWith("http://", ignoreCase = true) || trimmed.startsWith("https://", ignoreCase = true)) {
            "仅支持 http/https 视频链接"
        }

        val guessedType = guessSourceTypeFromUrl(trimmed)
        if (guessedType == SourceType.M3U8) {
            return probeM3u8(trimmed, headers, preferH265)
        }

        // Probe direct link first; if server actually serves an M3U8 playlist without extension, switch to M3U8.
        val headInfo = probeDirectHeadOrRange(trimmed, headers)
        val contentType = headInfo.contentType.lowercase()
        if (contentType.contains("mpegurl") || contentType.contains("m3u8")) {
            return probeM3u8(headInfo.finalUrl, headers, preferH265)
        }

        val resolvedType = resolveDirectSourceType(headInfo, headers)

        val suggestedName = sanitizeBaseName(
            headInfo.dispositionFileName ?: extractFileNameFromUrl(headInfo.finalUrl)
        )
        val singleVariant = VideoVariant(
            url = headInfo.finalUrl,
            qualityLabel = "原画直链",
            codecLabel = "UNKNOWN",
            bandwidth = 0L,
            estimatedBytes = headInfo.totalBytes
        )

        return ProbeResult(
            sourceUrl = headInfo.finalUrl,
            sourceType = resolvedType,
            isLive = false,
            isDrm = false,
            durationSec = 0.0,
            totalBytes = headInfo.totalBytes,
            supportsRange = headInfo.supportsRange,
            suggestedName = suggestedName,
            isFmp4 = false,
            variants = listOf(singleVariant)
        )
    }

    fun probeSniffSummary(
        url: String,
        headers: Map<String, String> = emptyMap(),
        preferH265: Boolean = true
    ): SniffSummary {
        val result = probeUrl(url, headers, preferH265)
        val top = result.variants.firstOrNull()
        val isEncrypted = if (result.sourceType == SourceType.M3U8 && top != null && !result.isDrm) {
            val videoEncrypted = runCatching {
                fetchMediaPlaylist(top.url, headers).segments.any { !it.keyUrl.isNullOrBlank() }
            }.getOrDefault(false)
            val audioEncrypted = top.defaultAudioTrack?.let { audio ->
                runCatching {
                    fetchMediaPlaylist(audio.url, headers).segments.any { !it.keyUrl.isNullOrBlank() }
                }.getOrDefault(false)
            } ?: false
            videoEncrypted || audioEncrypted
        } else {
            false
        }
        return SniffSummary(
            sourceUrl = result.sourceUrl,
            sourceType = result.sourceType,
            isLive = result.isLive,
            isDrm = result.isDrm,
            durationSec = result.durationSec,
            totalBytes = result.totalBytes,
            supportsRange = result.supportsRange,
            qualityLabel = top?.qualityLabel ?: "原画",
            codecLabel = top?.codecLabel ?: "UNKNOWN",
            multiVariant = result.variants.size > 1,
            isEncrypted = isEncrypted,
            hasSeparateAudio = top?.hasSeparateAudio == true
        )
    }

    fun fetchMediaPlaylist(
        url: String,
        headers: Map<String, String> = emptyMap()
    ): MediaPlaylist {
        val (finalUrl, body) = fetchText(url, headers)
        return parseMediaPlaylistText(finalUrl, body)
    }

    private fun probeM3u8(
        url: String,
        headers: Map<String, String>,
        preferH265: Boolean
    ): ProbeResult {
        val (finalUrl, text) = fetchText(url, headers)
        if (!text.trimStart().startsWith("#EXTM3U", ignoreCase = true)) {
            throw IOException("链接不是有效的 HLS 播放列表")
        }
        val suggestedName = sanitizeBaseName(extractFileNameFromUrl(finalUrl))

        if (isMasterPlaylist(text)) {
            val subtitleTracks = HlsSubtitleParser.parseSubtitles(finalUrl, text)
            val variants = parseMasterVariants(finalUrl, text, preferH265).map { variant ->
                variant.copy(
                    subtitleTracks = subtitleTracks.filter { it.groupId == variant.subtitleGroupId }
                )
            }
            if (variants.isEmpty()) throw IOException("HLS 主清单中没有可用码流")
            val firstVariant = variants.firstOrNull()
            var isLive = false
            var isDrm = false
            var isFmp4 = false
            var durationSec = 0.0

            if (firstVariant != null) {
                val media = runCatching { fetchMediaPlaylist(firstVariant.url, headers) }.getOrNull()
                if (media != null) {
                    isLive = media.isLive
                    isDrm = media.isDrm
                    isFmp4 = media.isFmp4
                    durationSec = media.totalDurationSec
                }
                firstVariant.defaultAudioTrack?.let { audioTrack ->
                    val audioMedia = runCatching { fetchMediaPlaylist(audioTrack.url, headers) }.getOrNull()
                    if (audioMedia != null) {
                        isLive = isLive || audioMedia.isLive
                        isDrm = isDrm || audioMedia.isDrm
                        if (durationSec <= 0.0) durationSec = audioMedia.totalDurationSec
                    }
                }
            }

            val enrichedVariants = if (durationSec > 0.0) {
                variants.map { v ->
                    if (v.estimatedBytes <= 0L && v.bandwidth > 0L) {
                        v.copy(estimatedBytes = ((v.bandwidth * durationSec) / 8.0).toLong())
                    } else {
                        v
                    }
                }
            } else {
                variants
            }

            return ProbeResult(
                sourceUrl = finalUrl,
                sourceType = SourceType.M3U8,
                isLive = isLive,
                isDrm = isDrm,
                durationSec = durationSec,
                totalBytes = enrichedVariants.firstOrNull()?.estimatedBytes ?: 0L,
                supportsRange = true,
                suggestedName = suggestedName,
                isFmp4 = isFmp4,
                variants = enrichedVariants
            )
        }

        val media = parseMediaPlaylistText(finalUrl, text)
        if (media.segments.isEmpty()) throw IOException("HLS 清单中没有可下载分片")
        val singleVariant = VideoVariant(
            url = finalUrl,
            qualityLabel = "默认画质",
            codecLabel = "UNKNOWN"
        )
        return ProbeResult(
            sourceUrl = finalUrl,
            sourceType = SourceType.M3U8,
            isLive = media.isLive,
            isDrm = media.isDrm,
            durationSec = media.totalDurationSec,
            totalBytes = 0L,
            supportsRange = true,
            suggestedName = suggestedName,
            isFmp4 = media.isFmp4,
            variants = listOf(singleVariant)
        )
    }

    internal fun parseMasterVariants(
        baseUrl: String,
        text: String,
        preferH265: Boolean
    ): List<VideoVariant> = HlsAudioParser.parseMasterVariants(baseUrl, text, preferH265, ::resolveUrl)

    internal fun parseMediaPlaylistText(baseUrl: String, text: String): MediaPlaylist {
        val lines = text.lines()
        var mediaSequence = 0L
        var currentKeyUrl: String? = null
        var currentKeyIvHex: String? = null
        var initMapUrl: String? = null
        var isFmp4 = false
        var isDrm = false
        var isVod = false
        var pendingDuration = 0.0
        var totalDuration = 0.0
        val segments = ArrayList<MediaSegment>()
        var segIndex = 0

        for (rawLine in lines) {
            val line = rawLine.trim()
            if (line.isEmpty()) continue

            when {
                line.startsWith("#EXT-X-MEDIA-SEQUENCE:", ignoreCase = true) -> {
                    mediaSequence = line.substringAfter(':').trim().toLongOrNull() ?: 0L
                }
                line.startsWith("#EXT-X-PLAYLIST-TYPE:", ignoreCase = true) -> {
                    if (line.substringAfter(':').trim().equals("VOD", ignoreCase = true)) {
                        isVod = true
                    }
                }
                line.startsWith("#EXT-X-ENDLIST", ignoreCase = true) -> {
                    isVod = true
                }
                line.startsWith("#EXT-X-MAP:", ignoreCase = true) -> {
                    val attrs = parseAttributes(line.substringAfter(':'))
                    val uri = attrs["URI"]
                    if (!uri.isNullOrBlank()) {
                        initMapUrl = resolveUrl(baseUrl, uri)
                        isFmp4 = true
                    }
                }
                line.startsWith("#EXT-X-KEY:", ignoreCase = true) -> {
                    val attrs = parseAttributes(line.substringAfter(':'))
                    val method = attrs["METHOD"]?.uppercase() ?: "NONE"
                    val keyFormat = attrs["KEYFORMAT"]?.lowercase() ?: ""
                    when {
                        method == "NONE" -> {
                            currentKeyUrl = null
                            currentKeyIvHex = null
                        }
                        method == "AES-128" && !keyFormat.contains("widevine") && !keyFormat.contains("fairplay") -> {
                            val uri = attrs["URI"]
                            currentKeyUrl = if (!uri.isNullOrBlank()) resolveUrl(baseUrl, uri) else null
                            currentKeyIvHex = attrs["IV"]?.removePrefix("0x")?.removePrefix("0X")?.padStart(32, '0')
                        }
                        else -> {
                            isDrm = true
                        }
                    }
                }
                line.startsWith("#EXTINF:", ignoreCase = true) -> {
                    val durPart = line.substringAfter(':').substringBefore(',').trim()
                    pendingDuration = durPart.toDoubleOrNull() ?: 0.0
                }
                !line.startsWith("#") -> {
                    val segUrl = resolveUrl(baseUrl, line)
                    if (segUrl.lowercase().contains(".m4s")) {
                        isFmp4 = true
                    }
                    val resolvedIv = if (currentKeyUrl != null) {
                        currentKeyIvHex ?: sequenceToIvHex(mediaSequence + segIndex)
                    } else {
                        null
                    }
                    segments.add(
                        MediaSegment(
                            index = segIndex,
                            url = segUrl,
                            durationSec = pendingDuration,
                            keyUrl = currentKeyUrl,
                            keyIvHex = resolvedIv
                        )
                    )
                    totalDuration += pendingDuration
                    pendingDuration = 0.0
                    segIndex++
                }
            }
        }

        return MediaPlaylist(
            segments = segments,
            initMapUrl = initMapUrl,
            isLive = !isVod,
            isDrm = isDrm,
            isFmp4 = isFmp4,
            totalDurationSec = totalDuration
        )
    }

    private data class DirectHeadInfo(
        val finalUrl: String,
        val totalBytes: Long,
        val supportsRange: Boolean,
        val contentType: String,
        val dispositionFileName: String?
    )

    private fun probeDirectHeadOrRange(
        url: String,
        headers: Map<String, String>
    ): DirectHeadInfo {
        val headReq = buildRequest(url, headers).head().build()
        httpClient.newCall(headReq).execute().use { resp ->
            if (resp.isSuccessful) {
                val length = resp.header("Content-Length")?.toLongOrNull() ?: -1L
                val acceptRanges = resp.header("Accept-Ranges")
                val supportsRange = acceptRanges?.contains("bytes", ignoreCase = true) == true
                val contentType = resp.header("Content-Type") ?: ""
                val disposition = parseContentDispositionFileName(resp.header("Content-Disposition"))
                if (length > 0L) {
                    return DirectHeadInfo(
                        finalUrl = resp.request.url.toString(),
                        totalBytes = length,
                        supportsRange = supportsRange,
                        contentType = contentType,
                        dispositionFileName = disposition
                    )
                }
            } else if (resp.code != 405 && resp.code != 501 && resp.code != 403) {
                throw IOException("探测失败，HTTP ${resp.code}")
            }
        }

        val rangeReq = buildRequest(url, headers)
            .addHeader("Range", "bytes=0-0")
            .get()
            .build()
        httpClient.newCall(rangeReq).execute().use { resp ->
            if (!resp.isSuccessful && resp.code != 206) {
                throw IOException("探测失败，HTTP ${resp.code}")
            }
            val contentRange = resp.header("Content-Range")
            val totalFromRange = parseTotalFromContentRange(contentRange)
            val contentLength = resp.header("Content-Length")?.toLongOrNull() ?: 0L
            val totalBytes = when {
                totalFromRange > 0L -> totalFromRange
                resp.code == 200 && contentLength > 0L -> contentLength
                else -> 0L
            }
            val supportsRange = resp.code == 206 ||
                resp.header("Accept-Ranges")?.contains("bytes", ignoreCase = true) == true
            return DirectHeadInfo(
                finalUrl = resp.request.url.toString(),
                totalBytes = totalBytes,
                supportsRange = supportsRange,
                contentType = resp.header("Content-Type") ?: "",
                dispositionFileName = parseContentDispositionFileName(resp.header("Content-Disposition"))
            )
        }
    }

    /// 直链类型判定：明确非视频的 Content-Type 直接拒绝；缺失/通用类型时抽样魔数，
    /// 结合 URL 后缀兜底，避免把网页、音频、图片当成视频下载。
    private fun resolveDirectSourceType(
        info: DirectHeadInfo,
        headers: Map<String, String>
    ): SourceType {
        val contentType = info.contentType.substringBefore(';').trim().lowercase()
        // 通用/文本类型不足以判定，交给抽样魔数；其余非视频类型直接拒绝。
        val generic = contentType.isEmpty() ||
            contentType == "application/octet-stream" ||
            contentType == "binary/octet-stream" ||
            contentType == "text/plain"
        if (!generic && (isClearlyNonVideo(contentType) || !isKnownVideoType(contentType))) {
            throw IOException("链接不是视频文件（Content-Type: $contentType）")
        }
        if (!generic) {
            return when {
                contentType.contains("matroska") ||
                    guessSourceTypeFromUrl(info.finalUrl) == SourceType.MKV -> SourceType.MKV
                else -> SourceType.MP4
            }
        }
        val sample = sampleHeadBytes(info.finalUrl, headers)
        if (sample != null && looksLikeTextPayload(sample)) {
            throw IOException("链接返回了网页或文本内容，已跳过")
        }
        if (sample == null || !looksLikeVideoBytes(sample)) {
            if (!hasVideoExtension(info.finalUrl)) throw IOException("无法确认该链接是视频文件，已跳过")
        } else if (isMatroskaBytes(sample)) {
            return SourceType.MKV
        }
        return guessSourceTypeFromUrl(info.finalUrl)
    }

    private fun isClearlyNonVideo(contentType: String): Boolean =
        contentType.startsWith("text/") ||
            contentType.startsWith("image/") ||
            contentType.startsWith("audio/") ||
            contentType.startsWith("multipart/") ||
            contentType.startsWith("font/") ||
            contentType.startsWith("application/json") ||
            contentType.startsWith("application/javascript") ||
            contentType.startsWith("application/xml") ||
            contentType.startsWith("application/xhtml") ||
            contentType == "application/pdf" ||
            contentType == "application/zip"

    private fun isKnownVideoType(contentType: String): Boolean =
        contentType.startsWith("video/") ||
            contentType == "application/mp4" ||
            contentType == "application/x-matroska" ||
            contentType == "application/vnd.rn-realmedia"

    private fun hasVideoExtension(url: String): Boolean {
        val path = url.substringBefore('?').substringBefore('#').lowercase()
        val ext = path.substringAfterLast('.', "")
        return ext in setOf("mp4", "m4v", "mov", "mkv", "webm", "flv", "ts", "avi")
    }

    /// 只读取 32 字节头部；服务端忽略 Range 返回整文件时也不会把内容读进内存。
    private fun sampleHeadBytes(url: String, headers: Map<String, String>): ByteArray? {
        val req = buildRequest(url, headers)
            .addHeader("Range", "bytes=0-31")
            .get()
            .build()
        return runCatching {
            httpClient.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful && resp.code != 206) return@use null
                val input = resp.body?.byteStream() ?: return@use null
                val buffer = ByteArray(32)
                var read = 0
                while (read < buffer.size) {
                    val n = input.read(buffer, read, buffer.size - read)
                    if (n <= 0) break
                    read += n
                }
                if (read <= 0) null else buffer.copyOf(read)
            }
        }.getOrNull()
    }

    private fun looksLikeVideoBytes(bytes: ByteArray): Boolean {
        if (bytes.isEmpty()) return false
        val isFtyp = bytes.size >= 8 &&
            bytes[4] == 'f'.code.toByte() && bytes[5] == 't'.code.toByte() &&
            bytes[6] == 'y'.code.toByte() && bytes[7] == 'p'.code.toByte()
        val isFlv = bytes.size >= 3 &&
            bytes[0] == 'F'.code.toByte() && bytes[1] == 'L'.code.toByte() &&
            bytes[2] == 'V'.code.toByte()
        val isTs = bytes[0] == 0x47.toByte() &&
            (bytes.size < 2 || (bytes[1].toInt() and 0x80) == 0)
        val isAvi = bytes.size >= 12 &&
            bytes[0] == 'R'.code.toByte() && bytes[1] == 'I'.code.toByte() &&
            bytes[2] == 'F'.code.toByte() && bytes[3] == 'F'.code.toByte() &&
            bytes[8] == 'A'.code.toByte() && bytes[9] == 'V'.code.toByte() &&
            bytes[10] == 'I'.code.toByte()
        return isFtyp || isFlv || isTs || isAvi || isMatroskaBytes(bytes)
    }

    private fun isMatroskaBytes(bytes: ByteArray): Boolean = bytes.size >= 4 &&
        bytes[0] == 0x1A.toByte() && bytes[1] == 0x45.toByte() &&
        bytes[2] == 0xDF.toByte() && bytes[3] == 0xA3.toByte()

    private fun looksLikeTextPayload(bytes: ByteArray): Boolean {
        val first = bytes.firstOrNull { !it.toInt().toChar().isWhitespace() } ?: return false
        val ch = first.toInt().toChar()
        return ch == '<' || ch == '{' || ch == '['
    }

    private fun fetchText(url: String, headers: Map<String, String>): Pair<String, String> {
        val req = buildRequest(url, headers).get().build()
        httpClient.newCall(req).execute().use { resp ->
            if (!resp.isSuccessful) {
                throw IOException("请求清单失败，HTTP ${resp.code}")
            }
            val body = resp.body?.string() ?: throw IOException("响应内容为空")
            return resp.request.url.toString() to body
        }
    }

    private fun buildRequest(url: String, headers: Map<String, String>): Request.Builder {
        val builder = Request.Builder().url(url)
        for ((k, v) in headers) {
            if (k.isNotBlank() && v.isNotBlank()) {
                builder.header(k.trim(), v.trim())
            }
        }
        return builder
    }

    private fun isMasterPlaylist(text: String): Boolean =
        text.contains("#EXT-X-STREAM-INF", ignoreCase = true)

    internal fun resolveUrl(baseUrl: String, relative: String): String {
        val clean = relative.trim()
        if (clean.startsWith("http://", ignoreCase = true) ||
            clean.startsWith("https://", ignoreCase = true)
        ) {
            return clean
        }
        val base = baseUrl.toHttpUrlOrNull() ?: return clean
        return base.resolve(clean)?.toString() ?: clean
    }

    internal fun detectCodecLabel(codecs: String): String {
        val lower = codecs.lowercase()
        return when {
            lower.contains("hvc1") || lower.contains("hev1") || lower.contains("hevc") -> "H.265"
            lower.contains("avc1") || lower.contains("h264") -> "H.264"
            else -> "UNKNOWN"
        }
    }

    internal fun sequenceToIvHex(sequence: Long): String {
        val hex = sequence.toULong().toString(16).padStart(32, '0')
        return hex.takeLast(32)
    }

    private fun parseAttributes(attrText: String): Map<String, String> =
        HlsAudioParser.parseAttributes(attrText)

    private fun parseTotalFromContentRange(header: String?): Long {
        if (header.isNullOrBlank()) return -1L
        val slash = header.substringAfterLast('/', "").trim()
        return slash.toLongOrNull() ?: -1L
    }

    private fun parseContentDispositionFileName(header: String?): String? {
        if (header.isNullOrBlank()) return null
        val utf8Match = Regex("""filename\*\s*=\s*UTF-8''([^;]+)""", RegexOption.IGNORE_CASE).find(header)
        if (utf8Match != null) {
            return runCatching {
                URLDecoder.decode(utf8Match.groupValues[1].trim().trim('"'), StandardCharsets.UTF_8.name())
            }.getOrNull()
        }
        val plainMatch = Regex("""filename\s*=\s*"?([^";]+)"?""", RegexOption.IGNORE_CASE).find(header)
        return plainMatch?.groupValues?.getOrNull(1)?.trim()
    }

    private fun guessSourceTypeFromUrl(url: String): SourceType {
        val lowerPath = url.substringBefore('?').substringBefore('#').lowercase()
        return when {
            lowerPath.endsWith(".m3u8") || lowerPath.contains(".m3u8") -> SourceType.M3U8
            lowerPath.endsWith(".mkv") -> SourceType.MKV
            else -> SourceType.MP4
        }
    }

    private fun extractFileNameFromUrl(url: String): String {
        val path = url.substringBefore('?').substringBefore('#')
        val last = path.substringAfterLast('/', "").trim()
        val decoded = runCatching {
            URLDecoder.decode(last, StandardCharsets.UTF_8.name())
        }.getOrDefault(last)
        val withoutExt = decoded.substringBeforeLast('.', decoded)
        return if (withoutExt.isBlank() || withoutExt.equals("index", true) || withoutExt.equals("playlist", true) || withoutExt.equals("master", true)) {
            "视频_${System.currentTimeMillis() % 100000}"
        } else {
            withoutExt
        }
    }

    private fun sanitizeBaseName(name: String): String {
        val withoutExt = name.substringBeforeLast('.', name)
        val cleaned = withoutExt.replace(Regex("""[\\/:*?"<>|]"""), "_").trim()
        return if (cleaned.isBlank()) "LiteDL_Video" else cleaned.take(80)
    }
}
