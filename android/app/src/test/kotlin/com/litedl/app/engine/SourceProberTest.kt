package com.litedl.app.engine

import okhttp3.OkHttpClient
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.io.IOException

class SourceProberTest {
    private lateinit var server: MockWebServer
    private lateinit var prober: SourceProber

    @Before
    fun setUp() {
        server = MockWebServer()
        server.start()
        prober = SourceProber(OkHttpClient())
    }

    @After
    fun tearDown() {
        server.shutdown()
    }

    @Test
    fun `master playlist prioritizes H265 within same resolution when preferH265 is true`() {
        val masterBody = """
            #EXTM3U
            #EXT-X-STREAM-INF:BANDWIDTH=5200000,RESOLUTION=1920x1080,CODECS="avc1.640028,mp4a.40.2"
            1080_avc.m3u8
            #EXT-X-STREAM-INF:BANDWIDTH=3800000,RESOLUTION=1920x1080,CODECS="hvc1.1.6.L120.90,mp4a.40.2"
            sub/1080_hevc.m3u8
            #EXT-X-STREAM-INF:BANDWIDTH=2100000,RESOLUTION=1280x720,CODECS="hev1.1.6.L93.B0"
            /root/720_hevc.m3u8
        """.trimIndent()

        val mediaVod = """
            #EXTM3U
            #EXT-X-TARGETDURATION:6
            #EXTINF:6.0,
            seg0.ts
            #EXTINF:4.5,
            seg1.ts
            #EXT-X-ENDLIST
        """.trimIndent()

        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                return when (request.path) {
                    "/hls/master.m3u8" -> MockResponse().setResponseCode(200).setBody(masterBody)
                    "/hls/sub/1080_hevc.m3u8", "/hls/1080_avc.m3u8" ->
                        MockResponse().setResponseCode(200).setBody(mediaVod)
                    else -> MockResponse().setResponseCode(404)
                }
            }
        }

        val url = server.url("/hls/master.m3u8").toString()
        val preferResult = prober.probeUrl(url, preferH265 = true)
        assertEquals(SourceType.M3U8, preferResult.sourceType)
        assertFalse(preferResult.isLive)
        assertFalse(preferResult.isDrm)
        assertEquals(10.5, preferResult.durationSec, 0.01)
        assertEquals(3, preferResult.variants.size)
        assertEquals("H.265", preferResult.variants[0].codecLabel)
        assertEquals("1080p", preferResult.variants[0].qualityLabel)
        assertTrue(preferResult.variants[0].url.endsWith("/hls/sub/1080_hevc.m3u8"))
        assertEquals("H.264", preferResult.variants[1].codecLabel)
        assertTrue(preferResult.variants[2].url.endsWith("/root/720_hevc.m3u8"))

        val bandwidthOrder = prober.probeUrl(url, preferH265 = false)
        assertEquals("H.264", bandwidthOrder.variants[0].codecLabel)
    }

    @Test
    fun `media playlist parses AES-128 explicit and default big-endian IV and fMP4 map`() {
        val playlistText = """
            #EXTM3U
            #EXT-X-MEDIA-SEQUENCE:10
            #EXT-X-MAP:URI="init.mp4"
            #EXT-X-KEY:METHOD=AES-128,URI="key.bin"
            #EXTINF:5.0,
            seg10.m4s
            #EXT-X-KEY:METHOD=AES-128,URI="key2.bin",IV=0x000000000000000000000000000000ff
            #EXTINF:5.0,
            seg11.m4s
            #EXT-X-ENDLIST
        """.trimIndent()

        val parsed = prober.parseMediaPlaylistText("https://cdn.example.org/v1/list.m3u8", playlistText)
        assertTrue(parsed.isFmp4)
        assertFalse(parsed.isLive)
        assertFalse(parsed.isDrm)
        assertEquals("https://cdn.example.org/v1/init.mp4", parsed.initMapUrl)
        assertEquals(2, parsed.segments.size)
        assertEquals("0000000000000000000000000000000a", parsed.segments[0].keyIvHex)
        assertEquals("000000000000000000000000000000ff", parsed.segments[1].keyIvHex)
    }

    @Test
    fun `media playlist flags SAMPLE-AES as DRM and missing ENDLIST as live`() {
        val drmText = """
            #EXTM3U
            #EXT-X-KEY:METHOD=SAMPLE-AES,URI="skd://fairplay"
            #EXTINF:4.0,
            seg0.ts
        """.trimIndent()

        val parsed = prober.parseMediaPlaylistText("https://cdn.example.org/live.m3u8", drmText)
        assertTrue(parsed.isDrm)
        assertTrue(parsed.isLive)
    }

    @Test
    fun `direct MP4 falls back from 405 HEAD to GET Range bytes=0-0`() {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                return when (request.method) {
                    "HEAD" -> MockResponse().setResponseCode(405)
                    "GET" -> {
                        assertEquals("bytes=0-0", request.getHeader("Range"))
                        assertEquals("https://ref.example.org/", request.getHeader("Referer"))
                        MockResponse()
                            .setResponseCode(206)
                            .setHeader("Content-Range", "bytes 0-0/10485760")
                            .setHeader("Accept-Ranges", "bytes")
                            .setHeader("Content-Type", "video/mp4")
                            .setHeader("Content-Disposition", "attachment; filename=\"demo_clip.mp4\"")
                            .setBody("0")
                    }
                    else -> MockResponse().setResponseCode(400)
                }
            }
        }

        val result = prober.probeUrl(
            server.url("/files/video.mp4").toString(),
            headers = mapOf("Referer" to "https://ref.example.org/")
        )
        assertEquals(SourceType.MP4, result.sourceType)
        assertEquals(10485760L, result.totalBytes)
        assertTrue(result.supportsRange)
        assertEquals("demo_clip", result.suggestedName)
    }

    @Test
    fun `direct html page and audio file are rejected`() {
        fun getOnly(contentType: String, payload: String) = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse =
                if (request.method == "HEAD") MockResponse().setResponseCode(405)
                else MockResponse().setResponseCode(200)
                    .setHeader("Content-Type", contentType)
                    .setBody(payload)
        }

        server.dispatcher = getOnly("text/html; charset=utf-8", "<html>登录后观看</html>")
        assertTrue(expectProbeFailure(server.url("/watch/123").toString())
            .message!!.contains("Content-Type"))

        server.dispatcher = getOnly("audio/mpeg", "ID3")
        assertTrue(expectProbeFailure(server.url("/song.mp3").toString())
            .message!!.contains("Content-Type"))
    }

    @Test
    fun `invalid HLS playlists are rejected`() {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse =
                when (request.path) {
                    "/fake.m3u8" -> MockResponse().setResponseCode(200)
                        .setHeader("Content-Type", "text/html")
                        .setBody("<html>404 page</html>")
                    "/empty.m3u8" -> MockResponse().setResponseCode(200)
                        .setBody("#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXT-X-ENDLIST")
                    "/no-variant.m3u8" -> MockResponse().setResponseCode(200)
                        .setBody("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000")
                    else -> MockResponse().setResponseCode(404)
                }
        }

        assertTrue(expectProbeFailure(server.url("/fake.m3u8").toString())
            .message!!.contains("HLS"))
        assertTrue(expectProbeFailure(server.url("/empty.m3u8").toString())
            .message!!.contains("分片"))
        assertTrue(expectProbeFailure(server.url("/no-variant.m3u8").toString())
            .message!!.contains("码流"))
    }

    @Test
    fun `octet stream is accepted only when body magic looks like video`() {
        fun bodyResponse(payload: String) = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse =
                if (request.method == "HEAD") MockResponse().setResponseCode(405)
                else MockResponse().setResponseCode(200)
                    .setHeader("Content-Type", "application/octet-stream")
                    .setBody(payload)
        }

        server.dispatcher = bodyResponse("\u0000\u0000\u0000\u0018ftypisomisomiso2avc1mp41")
        val mp4 = prober.probeUrl(server.url("/stream/play").toString())
        assertEquals(SourceType.MP4, mp4.sourceType)

        server.dispatcher = bodyResponse("<html>need login</html>")
        assertTrue(expectProbeFailure(server.url("/stream/play").toString())
            .message!!.contains("网页"))

        server.dispatcher = bodyResponse("plain-bytes-without-signature")
        assertTrue(expectProbeFailure(server.url("/stream/play").toString())
            .message!!.contains("无法确认"))
    }

    @Test
    fun `octet stream with mkv magic is resolved as MKV`() {
        val ebml = byteArrayOf(0x1A, 0x45, 0xDF.toByte(), 0xA3.toByte()) +
            ByteArray(28) { 0 }
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse =
                if (request.method == "HEAD") MockResponse().setResponseCode(405)
                else MockResponse().setResponseCode(200)
                    .setHeader("Content-Type", "application/octet-stream")
                    .setBody(okio.Buffer().write(ebml))
        }
        val result = prober.probeUrl(server.url("/stream/play").toString())
        assertEquals(SourceType.MKV, result.sourceType)
    }

    private fun expectProbeFailure(url: String): IOException {
        try {
            prober.probeUrl(url)
        } catch (e: IOException) {
            return e
        }
        throw AssertionError("expected IOException for $url")
    }
}
