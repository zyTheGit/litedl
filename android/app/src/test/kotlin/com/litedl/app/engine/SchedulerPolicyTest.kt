package com.litedl.app.engine

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SchedulerPolicyTest {

    private fun fakeTask(
        id: String,
        status: TaskStatus,
        order: Int
    ) = DownloadTaskRecord(
        id = id,
        name = id,
        sourceUrl = "https://example.org/$id.mp4",
        sourceType = SourceType.MP4,
        selectedVariantUrl = "https://example.org/$id.mp4",
        qualityLabel = "1080p",
        codecLabel = "H.265",
        variantsJson = "[]",
        targetFormat = TargetFormat.MP4,
        headersJson = "{}",
        status = status,
        queueOrder = order,
        totalBytes = 1000L,
        downloadedBytes = 0L,
        totalUnits = 1,
        completedUnits = 0,
        outputPath = null,
        errorMsg = null,
        createdAt = order.toLong(),
        updatedAt = order.toLong()
    )

    @Test
    fun `prioritizing queued task preempts lowest priority running task`() {
        val tasks = listOf(
            fakeTask("t3_prioritized", TaskStatus.QUEUED, order = -1),
            fakeTask("t1_running", TaskStatus.DOWNLOADING, order = 0),
            fakeTask("t2_running", TaskStatus.DOWNLOADING, order = 1),
            fakeTask("t4_paused", TaskStatus.PAUSED, order = -5)
        )

        val decision = SchedulerPolicy.computeSchedule(tasks, maxConcurrentTasks = 2)
        assertEquals(listOf("t3_prioritized"), decision.toStart)
        assertEquals(listOf("t2_running"), decision.toPreempt)
    }

    @Test
    fun `computeRangeChunks clamps chunk sizes between 1MB and 4MB`() {
        val smallTotal = 3L * 1024L * 1024L // 3 MB -> chunkSize clamped to 1 MB
        val smallRanges = SchedulerPolicy.computeRangeChunks(smallTotal)
        assertEquals(3, smallRanges.size)
        assertEquals(0L..(1024L * 1024L - 1L), smallRanges[0])
        assertEquals((2L * 1024L * 1024L)..(smallTotal - 1L), smallRanges[2])

        val largeTotal = 512L * 1024L * 1024L // 512 MB -> 512/64 = 8 MB -> clamped to 4 MB
        val largeRanges = SchedulerPolicy.computeRangeChunks(largeTotal)
        assertEquals(128, largeRanges.size)
        assertEquals(0L, largeRanges.first().first)
        assertEquals(largeTotal - 1L, largeRanges.last().last)
        assertTrue(largeRanges.all { (it.last - it.first + 1L) <= 4L * 1024L * 1024L })
    }
}
