package com.litedl.app

import java.io.File

/**
 * WebView 磁盘缓存目录统计与残余清理工具。
 *
 * 仅作用于 WebView HTTP / Code Cache 与缓存目录，不动 Cookies、Local Storage 或下载文件。
 */
internal class WebViewCacheStore(
    private val cacheDir: File,
    private val dataRoot: File?,
) {
    private fun cacheDirs(): List<File> = listOfNotNull(
        File(cacheDir, "WebView"),
        File(cacheDir, "org.chromium.android_webview"),
        dataRoot?.let { File(it, "app_webview/Default/HTTP Cache") },
        dataRoot?.let { File(it, "app_webview/Default/Code Cache") },
    )

    fun measureBytes(): Long = cacheDirs().sumOf { dirSize(it) }

    fun clearResidualFiles(): Long {
        for (dir in cacheDirs()) {
            if (!dir.exists()) continue
            dir.walkBottomUp().forEach { entry ->
                if (entry == dir) return@forEach
                runCatching { entry.delete() }
            }
        }
        return measureBytes()
    }

    private fun dirSize(dir: File): Long {
        if (!dir.exists()) return 0L
        return dir.walkTopDown().filter { it.isFile }.sumOf { it.length() }
    }
}
