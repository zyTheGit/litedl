package com.litedl.app.engine

data class ScheduleDecision(
    val toStart: List<String>,
    val toPreempt: List<String>
)

/**
 * Pure scheduling and range-splitting policy, isolated from Android framework dependencies.
 */
object SchedulerPolicy {
    private const val MIN_CHUNK_BYTES = 1L * 1024L * 1024L
    private const val MAX_CHUNK_BYTES = 4L * 1024L * 1024L

    fun computeSchedule(
        tasks: List<DownloadTaskRecord>,
        maxConcurrentTasks: Int
    ): ScheduleDecision {
        val slots = maxConcurrentTasks.coerceIn(1, 5)
        val candidates = tasks
            .filter { it.status == TaskStatus.DOWNLOADING || it.status == TaskStatus.QUEUED }
            .sortedWith(compareBy<DownloadTaskRecord> { it.queueOrder }.thenBy { it.createdAt })

        val desiredRunningIds = candidates.take(slots).map { it.id }.toSet()

        val toStart = ArrayList<String>()
        val toPreempt = ArrayList<String>()

        for (task in candidates) {
            val shouldRun = task.id in desiredRunningIds
            if (shouldRun && task.status == TaskStatus.QUEUED) {
                toStart.add(task.id)
            } else if (!shouldRun && task.status == TaskStatus.DOWNLOADING) {
                toPreempt.add(task.id)
            }
        }

        return ScheduleDecision(toStart = toStart, toPreempt = toPreempt)
    }

    fun computeRangeChunks(totalBytes: Long): List<LongRange> {
        if (totalBytes <= 0L) return emptyList()
        val chunkSize = (totalBytes / 64L).coerceIn(MIN_CHUNK_BYTES, MAX_CHUNK_BYTES)
        val ranges = ArrayList<LongRange>()
        var start = 0L
        while (start < totalBytes) {
            val end = (start + chunkSize - 1L).coerceAtMost(totalBytes - 1L)
            ranges.add(start..end)
            start = end + 1L
        }
        return ranges
    }
}
