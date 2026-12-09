package com.litedl.app

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WebViewCacheStoreTest {
    @Test
    fun `measureBytes sums all webview cache dirs and clearResidualFiles wipes them without touching cookies`() {
        val root = Files.createTempDirectory("litedl_cache_test").toFile()
        try {
            val cacheDir = File(root, "cache").apply { mkdirs() }
            val webViewCache = File(cacheDir, "WebView/Cache").apply { mkdirs() }
            val chromiumCache = File(cacheDir, "org.chromium.android_webview/Shader").apply { mkdirs() }
            val httpCache = File(root, "app_webview/Default/HTTP Cache").apply { mkdirs() }
            val codeCache = File(root, "app_webview/Default/Code Cache/js").apply { mkdirs() }
            val cookiesFile = File(root, "app_webview/Default/Cookies").apply {
                parentFile?.mkdirs()
                writeBytes(ByteArray(256))
            }
            val userFile = File(root, "files/keep.txt").apply {
                parentFile?.mkdirs()
                writeBytes(ByteArray(512))
            }

            File(webViewCache, "a.bin").writeBytes(ByteArray(100))
            File(chromiumCache, "b.bin").writeBytes(ByteArray(200))
            File(httpCache, "c.bin").writeBytes(ByteArray(300))
            File(codeCache, "d.bin").writeBytes(ByteArray(400))

            val store = WebViewCacheStore(cacheDir = cacheDir, dataRoot = root)
            assertEquals(1000L, store.measureBytes())

            val remaining = store.clearResidualFiles()
            assertEquals(0L, remaining)
            assertEquals(0L, store.measureBytes())
            assertFalse(File(webViewCache, "a.bin").exists())
            assertFalse(File(codeCache, "d.bin").exists())
            assertTrue(cookiesFile.exists())
            assertTrue(userFile.exists())
        } finally {
            root.deleteRecursively()
        }
    }
}
