package com.litedl.app.engine

import java.io.File

/**
 * 任务启动/重试前对本地临时分片与数据库状态进行对账。
 *
 * 当用户或系统清理过缓存目录后，数据库中仍标记 DONE 的分片实际已从磁盘消失；
 * 若不在此重置为 PENDING（或重建 M3U8 清单），Engine 会直接跳过下载进入导出并反复报错。
 */
internal object TaskTempReconciler {

    fun reconcileBeforeRun(
        task: DownloadTaskRecord,
        units: List<DownloadUnitRecord>,
        tempDir: File,
        headers: Map<String, String>,
        db: TaskDatabase,
        unitBuilder: HlsUnitBuilder
    ): List<DownloadUnitRecord> {
        val tempDirExisted = tempDir.exists()
        tempDir.mkdirs()

        if (task.sourceType != SourceType.M3U8) {
            return reconcileDirect(task, units, tempDir, db)
        }
        return reconcileM3u8(task, units, tempDir, tempDirExisted, headers, db, unitBuilder)
    }

    private fun reconcileDirect(
        task: DownloadTaskRecord,
        units: List<DownloadUnitRecord>,
        tempDir: File,
        db: TaskDatabase
    ): List<DownloadUnitRecord> {
        val partFile = File(tempDir, "output.part")
        val missingOrInvalid = !partFile.exists() ||
            partFile.length() == 0L ||
            (task.totalBytes > 0L && partFile.length() != task.totalBytes)
        val hasRecordedProgress = units.any { it.status == UnitStatus.DONE || it.downloadedOffset > 0L }
        if (missingOrInvalid && hasRecordedProgress) {
            db.resetUnitsToPending(
                taskId = task.id,
                unitIndices = null,
                downloadedBytes = 0L,
                totalBytes = task.totalBytes,
                completedUnits = 0,
                totalUnits = units.size
            )
            return db.getUnits(task.id)
        }
        return units
    }

    private fun reconcileM3u8(
        task: DownloadTaskRecord,
        units: List<DownloadUnitRecord>,
        tempDir: File,
        tempDirExisted: Boolean,
        headers: Map<String, String>,
        db: TaskDatabase,
        unitBuilder: HlsUnitBuilder
    ): List<DownloadUnitRecord> {
        val missingDone = units.filter { it.status == UnitStatus.DONE && !hasNonEmptyFile(it.tempPath) }
        val anyExistingFile = units.any { hasNonEmptyFile(it.tempPath) }

        if (!anyExistingFile && (missingDone.isNotEmpty() || !tempDirExisted)) {
            val rebuilt = runCatching {
                unitBuilder.buildUnits(
                    taskId = task.id,
                    sourceType = SourceType.M3U8,
                    selectedVariantUrl = task.selectedVariantUrl,
                    selectedAudioUrl = task.selectedAudioUrl,
                    totalBytes = task.totalBytes,
                    supportsRange = true,
                    headers = headers,
                    tempDir = tempDir
                )
            }.getOrNull()
            if (rebuilt != null && rebuilt.isNotEmpty()) {
                db.replaceTaskUnits(task.id, rebuilt)
                return rebuilt
            }
            if (missingDone.isNotEmpty()) {
                db.resetUnitsToPending(
                    taskId = task.id,
                    unitIndices = missingDone.map { it.unitIndex },
                    downloadedBytes = 0L,
                    totalBytes = task.totalBytes,
                    completedUnits = 0,
                    totalUnits = units.size
                )
                return db.getUnits(task.id)
            }
            return units
        }

        if (missingDone.isNotEmpty()) {
            val missingSet = missingDone.map { it.unitIndex }.toSet()
            val validDone = units.filter { it.status == UnitStatus.DONE && it.unitIndex !in missingSet }
            db.resetUnitsToPending(
                taskId = task.id,
                unitIndices = missingSet,
                downloadedBytes = validDone.sumOf { it.downloadedOffset },
                totalBytes = task.totalBytes,
                completedUnits = validDone.size,
                totalUnits = units.size
            )
            return db.getUnits(task.id)
        }
        return units
    }

    private fun hasNonEmptyFile(path: String): Boolean {
        if (path.isBlank()) return false
        val file = File(path)
        return file.exists() && file.length() > 0L
    }
}
