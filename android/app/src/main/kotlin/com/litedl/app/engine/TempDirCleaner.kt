package com.litedl.app.engine

import java.io.File

/**
 * 临时分片目录清理器：清理直链导出后的空目录，以及启动时残留的孤儿任务目录。
 */
object TempDirCleaner {
    fun deleteIfEmpty(dir: File?) {
        if (dir == null || !dir.isDirectory) return
        if (dir.list()?.isEmpty() == true) {
            dir.delete()
        }
    }

    fun pruneOrphanDirs(rootDir: File, knownTaskIds: Set<String>) {
        if (!rootDir.isDirectory) return
        val children = rootDir.listFiles() ?: return
        for (child in children) {
            if (child.isDirectory && child.name !in knownTaskIds) {
                child.deleteRecursively()
            }
        }
    }
}
