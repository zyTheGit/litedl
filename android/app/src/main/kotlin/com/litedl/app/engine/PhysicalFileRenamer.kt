package com.litedl.app.engine

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import java.io.File

/**
 * 物理输出文件安全重命名辅助器，兼容普通文件路径与 MediaStore / SAF `content://` URI。
 */
object PhysicalFileRenamer {

    fun renameOutput(context: Context, outputPath: String?, newBaseName: String): String? {
        if (outputPath.isNullOrBlank()) return outputPath
        return if (outputPath.startsWith("content://", ignoreCase = true)) {
            renameContentUri(context, outputPath, newBaseName)
        } else {
            renameLocalFile(outputPath, newBaseName)
        }
    }

    internal fun renameLocalFile(outputPath: String, newBaseName: String): String {
        val file = File(outputPath)
        if (!file.exists()) return outputPath
        val parent = file.parentFile ?: return outputPath
        val safeBase = sanitizeBaseName(newBaseName)
        val ext = file.extension
        val suffix = if (ext.isNotEmpty()) ".$ext" else ""
        val primaryName = "$safeBase$suffix"
        if (file.name == primaryName) return outputPath

        var target = File(parent, primaryName)
        var counter = 1
        while (target.exists()) {
            target = File(parent, "$safeBase ($counter)$suffix")
            counter++
        }
        return runCatching {
            if (file.renameTo(target)) target.absolutePath else outputPath
        }.getOrDefault(outputPath)
    }

    private fun renameContentUri(context: Context, outputPath: String, newBaseName: String): String {
        return try {
            val uri = Uri.parse(outputPath)
            val resolver = context.contentResolver
            val currentName = queryDisplayName(context, uri)
            val ext = currentName?.substringAfterLast('.', "")?.takeIf {
                it.isNotEmpty() && currentName.contains('.')
            }.orEmpty()
            val safeBase = sanitizeBaseName(newBaseName)
            val displayName = if (ext.isNotEmpty()) "$safeBase.$ext" else safeBase

            if (DocumentsContract.isDocumentUri(context, uri)) {
                val renamed = DocumentsContract.renameDocument(resolver, uri, displayName)
                renamed?.toString() ?: outputPath
            } else {
                val cv = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                }
                resolver.update(uri, cv, null, null)
                outputPath
            }
        } catch (_: Throwable) {
            outputPath
        }
    }

    private fun queryDisplayName(context: Context, uri: Uri): String? {
        return runCatching {
            context.contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
        }.getOrNull()
    }

    internal fun sanitizeBaseName(name: String): String {
        val cleaned = name
            .replace(Regex("""[\\/:*?"<>|\r\n\t]"""), "_")
            .trim()
            .trim('.')
            .trim()
        return if (cleaned.isBlank()) "LiteDL_Video" else cleaned.take(80)
    }
}
