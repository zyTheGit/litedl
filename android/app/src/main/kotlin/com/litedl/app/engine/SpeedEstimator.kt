package com.litedl.app.engine

import java.util.concurrent.ConcurrentHashMap

/**
 * 基于滑动时间窗口 + EWMA 指数平滑的任务下载速率计算器（纯 Kotlin，可单测）。
 *
 * 解决短周期（300ms）裸算瞬时速率导致突发收包时 0 KB/s ↔ 20 MB/s 剧烈跳变的问题。
 */
internal class SpeedEstimator(
    private val clockMs: () -> Long = { System.nanoTime() / 1_000_000L }
) {
    companion object {
        const val WINDOW_MS = 2500L
        const val MIN_EFFECTIVE_WINDOW_MS = 1000L
        const val STALL_ZERO_MS = 2500L
        const val SMOOTH_ALPHA = 0.4
    }

    private data class Sample(val timestampMs: Long, val bytes: Long)

    private class TaskWindow(firstTickAtMs: Long) {
        val samples = ArrayDeque<Sample>()
        var firstTickAtMs: Long = firstTickAtMs
        var lastByteAtMs: Long = 0L
        var smoothedBps: Long = 0L
    }

    private val windows = ConcurrentHashMap<String, TaskWindow>()

    fun recordAndCompute(taskId: String, deltaBytes: Long): Long {
        val now = clockMs()
        val state = windows.computeIfAbsent(taskId) { TaskWindow(now) }
        synchronized(state) {
            if (deltaBytes > 0L) {
                state.samples.addLast(Sample(now, deltaBytes))
                state.lastByteAtMs = now
            }
            while (state.samples.isNotEmpty() && now - state.samples.first().timestampMs > WINDOW_MS) {
                state.samples.removeFirst()
            }
            if (state.samples.isEmpty() ||
                (state.lastByteAtMs > 0L && now - state.lastByteAtMs >= STALL_ZERO_MS)
            ) {
                state.smoothedBps = 0L
                return 0L
            }
            var windowBytes = 0L
            for (s in state.samples) {
                windowBytes += s.bytes
            }
            val effectiveMs = (now - state.firstTickAtMs)
                .coerceIn(MIN_EFFECTIVE_WINDOW_MS, WINDOW_MS)
            val rawBps = (windowBytes * 1000L) / effectiveMs
            val smoothed = if (state.smoothedBps <= 0L) {
                rawBps
            } else {
                ((state.smoothedBps * (1.0 - SMOOTH_ALPHA)) + (rawBps * SMOOTH_ALPHA)).toLong()
            }
            state.smoothedBps = smoothed
            return smoothed
        }
    }

    fun remove(taskId: String) {
        windows.remove(taskId)
    }
}
