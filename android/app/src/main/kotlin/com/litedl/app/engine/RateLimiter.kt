package com.litedl.app.engine

import kotlinx.coroutines.delay
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

/**
 * Shared global token bucket rate limiter across all active download threads.
 * Limit <= 0 bypasses locking completely. Updates apply instantaneously.
 */
class GlobalTokenBucket(
    initialBytesPerSec: Long = 0L,
    private val nanoClock: () -> Long = { System.nanoTime() }
) {
    private val limitBytesPerSec = AtomicLong(initialBytesPerSec.coerceAtLeast(0L))
    private val lock = Any()

    private var availableTokens: Double = 0.0
    private var lastRefillNanos: Long = nanoClock()

    companion object {
        private const val REFILL_QUANTUM_MS = 25L
        private const val MIN_BURST_BYTES = 16_384.0
    }

    fun currentLimit(): Long = limitBytesPerSec.get()

    fun updateLimit(bytesPerSec: Long) {
        val sanitized = bytesPerSec.coerceAtLeast(0L)
        synchronized(lock) {
            limitBytesPerSec.set(sanitized)
            if (sanitized > 0L) {
                val cap = burstCapacity(sanitized)
                availableTokens = min(availableTokens, cap)
            } else {
                availableTokens = 0.0
            }
            lastRefillNanos = nanoClock()
        }
    }

    /**
     * Suspends until [bytes] tokens are available under the current global limit.
     * Never blocks OS threads; releases the monitor before suspending.
     */
    suspend fun acquire(bytes: Int) {
        if (bytes <= 0) return

        while (true) {
            val limit = limitBytesPerSec.get()
            if (limit <= 0L) return

            val waitMs: Long = synchronized(lock) {
                val liveLimit = limitBytesPerSec.get()
                if (liveLimit <= 0L) {
                    0L
                } else {
                    val now = nanoClock()
                    val elapsedSec = ((now - lastRefillNanos).coerceAtLeast(0L)) / 1_000_000_000.0
                    lastRefillNanos = now
                    val cap = burstCapacity(liveLimit)
                    availableTokens = min(cap, availableTokens + elapsedSec * liveLimit)

                    if (availableTokens >= 0.0) {
                        availableTokens -= bytes.toDouble()
                        0L
                    } else {
                        val deficit = -availableTokens
                        val neededMs = ceil((deficit / liveLimit) * 1000.0).toLong()
                        max(REFILL_QUANTUM_MS, min(neededMs, 250L))
                    }
                }
            }

            if (waitMs <= 0L) return
            delay(waitMs)
        }
    }

    private fun burstCapacity(limit: Long): Double = max(MIN_BURST_BYTES, limit * 0.25)
}
