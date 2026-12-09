package com.litedl.app.engine

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.io.File
import java.nio.file.Files

class PhysicalFileRenamerTest {
    private lateinit var tempDir: File

    @Before
    fun setUp() {
        tempDir = Files.createTempDirectory("litedl_renamer_test").toFile()
    }

    @After
    fun tearDown() {
        tempDir.deleteRecursively()
    }

    @Test
    fun `renames local file keeping extension and sanitizing illegal chars`() {
        val original = File(tempDir, "old_video.mp4").apply { writeText("data") }

        val result = PhysicalFileRenamer.renameLocalFile(original.absolutePath, "Demo:Part/1*?")

        val expected = File(tempDir, "Demo_Part_1__.mp4")
        assertEquals(expected.absolutePath, result)
        assertFalse(original.exists())
        assertTrue(expected.exists())
        assertEquals("data", expected.readText())
    }

    @Test
    fun `avoids overwriting existing target by appending index`() {
        val existing = File(tempDir, "Episode.mkv").apply { writeText("keep") }
        val existingOne = File(tempDir, "Episode (1).mkv").apply { writeText("keep1") }
        val original = File(tempDir, "raw.mkv").apply { writeText("new") }

        val result = PhysicalFileRenamer.renameLocalFile(original.absolutePath, "Episode")

        val expected = File(tempDir, "Episode (2).mkv")
        assertEquals(expected.absolutePath, result)
        assertTrue(existing.exists())
        assertTrue(existingOne.exists())
        assertTrue(expected.exists())
        assertEquals("new", expected.readText())
    }

    @Test
    fun `returns same path when target matches current name or file is missing`() {
        val original = File(tempDir, "SameName.mp4").apply { writeText("ok") }
        assertEquals(
            original.absolutePath,
            PhysicalFileRenamer.renameLocalFile(original.absolutePath, "SameName")
        )

        val missingPath = File(tempDir, "missing.mp4").absolutePath
        assertEquals(missingPath, PhysicalFileRenamer.renameLocalFile(missingPath, "Another"))
    }

    @Test
    fun `parses hls subtitles and resolves relative uris`() {
        val master = """
            #EXTM3U
            #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="English",LANGUAGE="en",URI="audio/en.m3u8"
            #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="简体中文",LANGUAGE="zh-CN",DEFAULT=YES,AUTOSELECT=YES,URI="subs/zh.m3u8"
            #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="English",LANGUAGE="en",DEFAULT=NO,URI="/global/en.vtt.m3u8"
            #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="Japanese",LANGUAGE="ja",URI="https://cdn.example.com/subs/ja.m3u8"
            #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="Closed Captions",LANGUAGE="en"
        """.trimIndent()

        val tracks = HlsSubtitleParser.parseSubtitles(
            masterUrl = "https://media.example.com/video/123/master.m3u8",
            masterPlaylistText = master
        )

        assertEquals(3, tracks.size)

        assertEquals("简体中文", tracks[0].name)
        assertEquals("zh-CN", tracks[0].language)
        assertEquals("https://media.example.com/video/123/subs/zh.m3u8", tracks[0].uri)
        assertTrue(tracks[0].isDefault)
        assertTrue(tracks[0].autoSelect)

        assertEquals("English", tracks[1].name)
        assertEquals("en", tracks[1].language)
        assertEquals("https://media.example.com/global/en.vtt.m3u8", tracks[1].uri)

        assertEquals("Japanese", tracks[2].name)
        assertEquals("ja", tracks[2].language)
        assertEquals("https://cdn.example.com/subs/ja.m3u8", tracks[2].uri)
    }
}
