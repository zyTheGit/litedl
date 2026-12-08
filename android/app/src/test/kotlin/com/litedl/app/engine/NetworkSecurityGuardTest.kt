package com.litedl.app.engine

import java.io.File
import java.io.IOException
import java.net.InetAddress
import kotlin.io.path.createTempDirectory
import okhttp3.HttpUrl.Companion.toHttpUrl
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class NetworkSecurityGuardTest {

    @Test
    fun `blocks loopback site-local link-local and cgnat addresses when direct`() {
        val blocked = listOf(
            InetAddress.getByName("127.0.0.1"),
            InetAddress.getByName("10.0.0.1"),
            InetAddress.getByName("172.16.5.10"),
            InetAddress.getByName("192.168.1.1"),
            InetAddress.getByName("169.254.169.254"),
            InetAddress.getByName("100.64.0.1"),
            InetAddress.getByName("::1")
        )
        for (addr in blocked) {
            assertTrue("Expected blocked: $addr", NetworkSecurityGuard.isBlockedAddress(addr))
        }
        assertFalse(NetworkSecurityGuard.isBlockedAddress(InetAddress.getByName("8.8.8.8")))
    }

    @Test(expected = IOException::class)
    fun `ensureSafeTarget rejects localhost without proxy`() {
        NetworkSecurityGuard.ensureSafeTarget("http://localhost:8080/video.mp4".toHttpUrl(), hasProxy = false)
    }

    @Test
    fun `ensureSafeTarget allows target when proxy is enabled`() {
        NetworkSecurityGuard.ensureSafeTarget("http://127.0.0.1:8080/video.mp4".toHttpUrl(), hasProxy = true)
    }

    @Test
    fun `stripSensitiveHeadersJson removes cookie and authorization case-insensitively`() {
        val raw = """{"Cookie":"a=1","Authorization":"Bearer x","Referer":"https://example.com"}"""
        val cleaned = NetworkSecurityGuard.stripSensitiveHeadersJson(raw)
        assertFalse(cleaned.contains("Cookie", ignoreCase = true))
        assertFalse(cleaned.contains("Authorization", ignoreCase = true))
        assertTrue(cleaned.contains("Referer"))
    }

    @Test
    fun `TempDirCleaner prunes orphan dirs and empty dirs`() {
        val root = createTempDirectory("litedl_test").toFile()
        try {
            val keepDir = File(root, "task_keep").apply { mkdirs() }
            File(keepDir, "seg_0.ts").writeText("ok")
            val orphanDir = File(root, "task_orphan").apply { mkdirs() }
            File(orphanDir, "seg_0.ts").writeText("stale")

            TempDirCleaner.pruneOrphanDirs(root, setOf("task_keep"))
            assertTrue(keepDir.exists())
            assertFalse(orphanDir.exists())

            val emptyDir = File(root, "empty_dir").apply { mkdirs() }
            TempDirCleaner.deleteIfEmpty(emptyDir)
            assertFalse(emptyDir.exists())
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun `DynamicPermitPool wakes queued waiters and respects runtime limit increase`() = runBlocking {
        val pool = DynamicPermitPool(1)
        val firstEntered = CompletableDeferred<Unit>()
        val releaseFirst = CompletableDeferred<Unit>()

        val job1 = async {
            pool.withPermit {
                firstEntered.complete(Unit)
                releaseFirst.await()
                "one"
            }
        }
        firstEntered.await()

        val job2 = async { pool.withPermit { "two" } }
        val job3 = async { pool.withPermit { "three" } }

        // Expanding limit from 1 to 3 wakes queued callers immediately.
        pool.updateLimit(3)
        assertEquals("two", job2.await())
        assertEquals("three", job3.await())

        releaseFirst.complete(Unit)
        assertEquals("one", job1.await())
    }
}
