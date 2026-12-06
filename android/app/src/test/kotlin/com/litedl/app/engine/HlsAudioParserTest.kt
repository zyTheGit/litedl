package com.litedl.app.engine

import okhttp3.OkHttpClient
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class HlsAudioParserTest {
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
    fun `parses X-style separated audio master playlist regardless of tag order`() {
        val master = """
            #EXTM3U
            #EXT-X-STREAM-INF:BANDWIDTH=2176000,RESOLUTION=1280x720,CODECS="avc1.640020",AUDIO="audio-mp4a"
            /ext_tw_video/123/pu/pl/720p.m3u8
            #EXT-X-STREAM-INF:BANDWIDTH=832000,RESOLUTION=640x360,CODECS="avc1.4d401e",AUDIO="audio-mp4a"
            /ext_tw_video/123/pu/pl/360p.m3u8
            #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio-mp4a",NAME="Audio",LANGUAGE="und",DEFAULT=YES,AUTOSELECT=YES,URI="/ext_tw_video/123/pu/pl/audio.m3u8"
        """.trimIndent()

        val variants = HlsAudioParser.parseMasterVariants(
            baseUrl = "https://video.twimg.com/ext_tw_video/123/pu/pl/master.m3u8",
            text = master,
            preferH265 = true
        ) { base, rel -> prober.resolveUrl(base, rel) }

        assertEquals(2, variants.size)
        assertTrue(variants[0].hasSeparateAudio)
        assertEquals("audio-mp4a", variants[0].audioGroupId)
        assertEquals(1, variants[0].audioTracks.size)
        assertEquals(
            "https://video.twimg.com/ext_tw_video/123/pu/pl/audio.m3u8",
            variants[0].defaultAudioTrack?.url
        )
    }

    @Test
    fun `selects audio track by DEFAULT then AUTOSELECT then first valid URI`() {
        val master = """
            #EXTM3U
            #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="g1",NAME="Japanese",LANGUAGE="ja",DEFAULT=NO,AUTOSELECT=NO,URI="ja.m3u8"
            #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="g1",NAME="Spanish",LANGUAGE="es",DEFAULT=NO,AUTOSELECT=YES,URI="es.m3u8"
            #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="g1",NAME="English",LANGUAGE="en",DEFAULT=YES,AUTOSELECT=YES,URI="en.m3u8"
            #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="g2",NAME="AutoOnly",LANGUAGE="fr",DEFAULT=NO,AUTOSELECT=YES,URI="fr.m3u8"
            #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="g2",NAME="Plain",LANGUAGE="de",DEFAULT=NO,AUTOSELECT=NO,URI="de.m3u8"
            #EXT-X-STREAM-INF:BANDWIDTH=3000000,RESOLUTION=1920x1080,CODECS="hvc1.1.6.L120.90",AUDIO="g1"
            1080.m3u8
            #EXT-X-STREAM-INF:BANDWIDTH=1500000,RESOLUTION=1280x720,CODECS="avc1.64001f",AUDIO="g2"
            720.m3u8
        """.trimIndent()

        val variants = HlsAudioParser.parseMasterVariants(
            baseUrl = "https://cdn.example.org/v/master.m3u8",
            text = master,
            preferH265 = true
        ) { base, rel -> prober.resolveUrl(base, rel) }

        assertEquals("https://cdn.example.org/v/en.m3u8", variants[0].defaultAudioTrack?.url)
        assertEquals("English · en", variants[0].defaultAudioTrack?.displayLabel)
        assertEquals("https://cdn.example.org/v/fr.m3u8", variants[1].defaultAudioTrack?.url)

        val matched = HlsAudioParser.matchPreferredAudioTrack(
            targetVariant = variants[0],
            previousAudioUrl = "https://cdn.example.org/v/fr.m3u8",
            previousAudioLabel = "AutoOnly · fr",
            allVariants = variants
        )
        assertEquals("https://cdn.example.org/v/en.m3u8", matched?.url)
    }

    @Test
    fun `omitted audio URI treats stream as muxed single track`() {
        val master = """
            #EXTM3U
            #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="muxed",NAME="Main",DEFAULT=YES,AUTOSELECT=YES
            #EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=1280x720,AUDIO="muxed"
            720.m3u8
        """.trimIndent()

        val variants = HlsAudioParser.parseMasterVariants(
            baseUrl = "https://cdn.example.org/master.m3u8",
            text = master,
            preferH265 = true
        ) { base, rel -> prober.resolveUrl(base, rel) }

        assertEquals(1, variants.size)
        assertFalse(variants[0].hasSeparateAudio)
        assertTrue(variants[0].audioTracks.isEmpty())
        assertNull(variants[0].defaultAudioTrack)
    }

    @Test
    fun `probeUrl and probeSniffSummary detect audio DRM live and encryption`() {
        val master = """
            #EXTM3U
            #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a1",NAME="Main",LANGUAGE="en",DEFAULT=YES,URI="audio.m3u8"
            #EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720,CODECS="avc1.640020",AUDIO="a1"
            video.m3u8
        """.trimIndent()
        val videoList = """
            #EXTM3U
            #EXT-X-MAP:URI="v_init.mp4"
            #EXTINF:4.0,
            v0.m4s
            #EXT-X-ENDLIST
        """.trimIndent()
        val audioDrmList = """
            #EXTM3U
            #EXT-X-KEY:METHOD=SAMPLE-AES,URI="skd://key"
            #EXTINF:4.0,
            a0.m4s
        """.trimIndent()

        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                return when (request.path) {
                    "/master.m3u8" -> MockResponse().setResponseCode(200).setBody(master)
                    "/video.m3u8" -> MockResponse().setResponseCode(200).setBody(videoList)
                    "/audio.m3u8" -> MockResponse().setResponseCode(200).setBody(audioDrmList)
                    else -> MockResponse().setResponseCode(404)
                }
            }
        }

        val url = server.url("/master.m3u8").toString()
        val probe = prober.probeUrl(url)
        assertTrue(probe.isDrm)
        assertTrue(probe.isLive)
        assertTrue(probe.variants.first().hasSeparateAudio)

        val summary = prober.probeSniffSummary(url)
        assertTrue(summary.hasSeparateAudio)
        assertTrue(summary.isDrm)
    }
}
