package com.litedl.app.engine

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertTrue
import org.junit.Test

class RateLimiterTest {

    @Test
    fun `zero limit bypasses immediately`() = runBlocking {
        val limiter = GlobalTokenBucket(0L)
        val startMs = System.currentTimeMillis()
        repeat(100) {
            limiter.acquire(64 * 1024)
        }
        val elapsed = System.currentTimeMillis() - startMs
        assertTrue("Expected fast bypass, took ${elapsed}ms", elapsed < 100L)
    }

    @Test
    fun `steady state throughput stays within plus or minus 15 percent of configured limit`() = runBlocking {
        val targetBytesPerSec = 400_000L // ~400 KB/s
        val limiter = GlobalTokenBucket(targetBytesPerSec)

        // Warm up coroutine scheduler and settle bucket to ~0 tokens
        limiter.acquire(8192)
        limiter.acquire(1)

        val chunkBytes = 8192
        val totalChunks = 50 // ~409,600 bytes -> ~1.024s at 400 KB/s
        val startNs = System.nanoTime()
        repeat(totalChunks) {
            limiter.acquire(chunkBytes)
        }
        val elapsedSec = (System.nanoTime() - startNs) / 1_000_000_000.0
        val measuredRate = (totalChunks * chunkBytes) / elapsedSec

        val lower = targetBytesPerSec * 0.85
        val upper = targetBytesPerSec * 1.15
        assertTrue(
            "Measured rate $measuredRate B/s outside [$lower, $upper] (elapsed=${elapsedSec}s)",
            measuredRate in lower..upper
        )
    }

    @Test
    fun `live updateLimit to zero unblocks immediately`() = runBlocking {
        val limiter = GlobalTokenBucket(1024L)
        limiter.acquire(16 * 1024)
        limiter.updateLimit(0L)
        val startMs = System.currentTimeMillis()
        limiter.acquire(128 * 1024)
        val elapsed = System.currentTimeMillis() - startMs
        assertTrue("Expected immediate return after updateLimit(0), took ${elapsed}ms", elapsed < 100L)
    }
}
