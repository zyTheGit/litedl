package com.litedl.app.engine

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SpeedEstimatorTest {

    @Test
    fun `bursty downloads do not oscillate between zero and spikes`() {
        var nowMs = 1_000L
        val estimator = SpeedEstimator { nowMs }
        val speeds = ArrayList<Long>()

        // 模拟 3 秒内每 ~900ms 突发收到 6MB，其余 300ms 采样窗口为 0 字节
        val deltas = listOf(
            6_000_000L, 0L, 0L,
            6_000_000L, 0L, 0L,
            6_000_000L, 0L, 0L
        )
        for (delta in deltas) {
            nowMs += 300L
            speeds.add(estimator.recordAndCompute("task-1", delta))
        }

        // 不应在任何正常突发间隙归零，也不应飙升到 20MB/s
        assertTrue("速率不应归零: $speeds", speeds.all { it > 1_000_000L })
        assertTrue("速率不应虚高飙升: $speeds", speeds.all { it < 12_000_000L })
    }

    @Test
    fun `sustained stall drops speed cleanly to zero`() {
        var nowMs = 1_000L
        val estimator = SpeedEstimator { nowMs }

        nowMs += 300L
        assertTrue(estimator.recordAndCompute("task-2", 1_024_000L) > 0L)

        // 超过 2.5s 无新增字节，应平稳回落为 0
        nowMs += 2_600L
        assertEquals(0L, estimator.recordAndCompute("task-2", 0L))
    }

    @Test
    fun `slow tick interval does not inflate speed`() {
        var nowMs = 1_000L
        val estimator = SpeedEstimator { nowMs }
        // 首次采样建立时间基线，随后经历 1.5s 慢周期才收到 3MB
        assertEquals(0L, estimator.recordAndCompute("task-3", 0L))

        nowMs += 1_500L
        val bps = estimator.recordAndCompute("task-3", 3_000_000L)
        assertEquals(2_000_000L, bps)
    }
}
