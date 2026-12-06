package com.litedl.app.engine

import okhttp3.OkHttpClient
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okio.Buffer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.io.File
import kotlin.io.path.createTempDirectory

class HlsUnitBuilderTest {
    private lateinit var server: MockWebServer
    private lateinit var tempDir: File
    private lateinit var builder: HlsUnitBuilder

    @Before
    fun setUp() {
        server = MockWebServer()
        server.start()
        tempDir = createTempDirectory("hls-unit-test").toFile()
        val client = OkHttpClient()
        builder = HlsUnitBuilder(SourceProber(client), client)
    }

    @After
    fun tearDown() {
        server.shutdown()
        tempDir.deleteRecursively()
    }

    @Test
    fun `builds isolated video and audio fMP4 units and downloads separate init maps`() {
        val videoPlaylist = """
            #EXTM3U
            #EXT-X-MAP:URI="/v_init.mp4"
            #EXT-X-KEY:METHOD=AES-128,URI="/v.key"
            #EXTINF:3.0,
            /v0.m4s
            #EXTINF:3.0,
            /v1.m4s
            #EXT-X-ENDLIST
        """.trimIndent()
        val audioPlaylist = """
            #EXTM3U
            #EXT-X-MAP:URI="/a_init.mp4"
            #EXT-X-KEY:METHOD=AES-128,URI="/a.key"
            #EXTINF:3.0,
            /a0.m4s
            #EXT-X-ENDLIST
        """.trimIndent()

        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                return when (request.path) {
                    "/video.m3u8" -> MockResponse().setResponseCode(200).setBody(videoPlaylist)
                    "/audio.m3u8" -> MockResponse().setResponseCode(200).setBody(audioPlaylist)
                    "/v_init.mp4" -> MockResponse().setResponseCode(200)
                        .setBody(Buffer().write("VINIT".toByteArray()))
                    "/a_init.mp4" -> MockResponse().setResponseCode(200)
                        .setBody(Buffer().write("AINIT".toByteArray()))
                    else -> MockResponse().setResponseCode(404)
                }
            }
        }

        val units = builder.buildUnits(
            taskId = "task-1",
            sourceType = SourceType.M3U8,
            selectedVariantUrl = server.url("/video.m3u8").toString(),
            selectedAudioUrl = server.url("/audio.m3u8").toString(),
            totalBytes = 0L,
            supportsRange = true,
            headers = emptyMap(),
            tempDir = tempDir
        )

        assertEquals(3, units.size)
        assertEquals(UnitTrackType.VIDEO, units[0].trackType)
        assertEquals(UnitTrackType.VIDEO, units[1].trackType)
        assertEquals(UnitTrackType.AUDIO, units[2].trackType)
        assertEquals(0, units[0].unitIndex)
        assertEquals(1, units[1].unitIndex)
        assertEquals(2, units[2].unitIndex)
        assertTrue(File(units[0].tempPath).name == "v_0.seg")
        assertTrue(File(units[2].tempPath).name == "a_0.seg")
        assertEquals("VINIT", File(tempDir, "init.mp4").readText())
        assertEquals("AINIT", File(tempDir, "audio_init.mp4").readText())
        assertTrue(units[0].keyUrl!!.endsWith("/v.key"))
        assertTrue(units[2].keyUrl!!.endsWith("/a.key"))
    }

    @Test
    fun `fails loudly when audio playlist returns 404 instead of dropping audio`() {
        val videoPlaylist = """
            #EXTM3U
            #EXTINF:4.0,
            /v0.ts
            #EXT-X-ENDLIST
        """.trimIndent()

        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                return when (request.path) {
                    "/video.m3u8" -> MockResponse().setResponseCode(200).setBody(videoPlaylist)
                    else -> MockResponse().setResponseCode(404)
                }
            }
        }

        var failedMessage = ""
        try {
            builder.buildUnits(
                taskId = "task-2",
                sourceType = SourceType.M3U8,
                selectedVariantUrl = server.url("/video.m3u8").toString(),
                selectedAudioUrl = server.url("/missing_audio.m3u8").toString(),
                totalBytes = 0L,
                supportsRange = true,
                headers = emptyMap(),
                tempDir = tempDir
            )
        } catch (e: IllegalStateException) {
            failedMessage = e.message.orEmpty()
        }
        assertTrue(failedMessage.contains("音频轨清单获取失败"))
    }
}
