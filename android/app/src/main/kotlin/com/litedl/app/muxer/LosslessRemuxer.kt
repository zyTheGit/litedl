package com.litedl.app.muxer

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import com.litedl.app.engine.DownloadTaskRecord
import com.litedl.app.engine.DownloadUnitRecord
import com.litedl.app.engine.TempDirCleaner
import com.litedl.app.engine.SourceType
import com.litedl.app.engine.TargetFormat
import com.litedl.app.engine.UnitTrackType
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream

sealed class RemuxOutcome {
    data class Success(val outputPath: String) : RemuxOutcome()
    data class Failure(val message: String) : RemuxOutcome()
}

/**
 * 零 FFmpeg 无损重封装引擎（M2 全矩阵）。
 *
 * 输入/输出矩阵（详见 docs/ARCHITECTURE.md §2.3）：
 * - M3U8(TS)    → MP4（Media3 TsExtractor → MediaMuxer）
 * - M3U8(TS)    → MKV（TsExtractor → AnnexBConverter → SimpleMkvMuxer，含 Cues）
 * - M3U8(TS)    → TS（保留 M1：解密后顺序直拼）
 * - M3U8(fMP4)  → MP4（init.mp4 + 分片零拷贝直拼，fMP4 本就是 MP4 容器）
 * - M3U8(fMP4)  → MKV（FragmentedMp4Extractor → SimpleMkvMuxer）
 * - MP4 直链    → MP4（零拷贝） / MKV（Mp4Extractor → SimpleMkvMuxer）
 * - MKV 直链    → MKV（零拷贝） / MP4（MatroskaExtractor → MediaMuxer）
 *
 * 红线：失败时绝不清空 `tempDir`（保留分片供重试/改选 TS）；仅在成功写出目标文件后清理。
 */
class LosslessRemuxer(private val context: Context) {

    private companion object {
        /** SAF 同名冲突时自动改名的最大递增序号，避免异常目录导致死循环。 */
        const val MAX_NAME_SUFFIX = 999
    }

    /** 用户通过 SAF 选择的保存目录树 URI（可空）；由 DownloadEngine 注入。 */
    private var saveDirResolver: () -> String? = { null }

    fun setSaveDirResolver(resolver: () -> String?) {
        saveDirResolver = resolver
    }

    fun exportTask(
        task: DownloadTaskRecord,
        units: List<DownloadUnitRecord>,
        tempDir: File
    ): RemuxOutcome {
        return try {
            val hasSeparateAudio = task.sourceType == SourceType.M3U8 &&
                units.any { it.trackType == UnitTrackType.AUDIO }
            val outcome = when {
                hasSeparateAudio -> exportDualTrackM3u8(task, units, tempDir)
                task.sourceType == SourceType.MP4 && task.targetFormat == TargetFormat.MP4 -> {
                    exportDirectFile(task, File(tempDir, "output.part"), "mp4", "video/mp4")
                }
                task.sourceType == SourceType.MKV && task.targetFormat == TargetFormat.MKV -> {
                    exportDirectFile(task, File(tempDir, "output.part"), "mkv", "video/x-matroska")
                }
                task.sourceType == SourceType.M3U8 && task.targetFormat == TargetFormat.TS -> {
                    exportM3u8ToTs(task, units, tempDir)
                }
                task.sourceType == SourceType.M3U8 && task.targetFormat == TargetFormat.MP4 -> {
                    if (hasInitMap(tempDir)) {
                        exportFmp4ToMp4(task, units, tempDir)
                    } else {
                        remuxTs(task, units, tempDir, target = TargetFormat.MP4)
                    }
                }
                task.sourceType == SourceType.M3U8 && task.targetFormat == TargetFormat.MKV -> {
                    if (hasInitMap(tempDir)) {
                        remuxFmp4ToMkv(task, units, tempDir)
                    } else {
                        remuxTs(task, units, tempDir, target = TargetFormat.MKV)
                    }
                }
                task.sourceType == SourceType.MP4 && task.targetFormat == TargetFormat.MKV -> {
                    remuxMp4ToMkv(task, tempDir)
                }
                task.sourceType == SourceType.MKV && task.targetFormat == TargetFormat.MP4 -> {
                    remuxMkvToMp4(task, tempDir)
                }
                else -> RemuxOutcome.Failure("不支持的输入输出组合，请更换目标格式")
            }
            // 其余路径成功清理由各自实现完成；失败时统一走外层保留 tempDir
            outcome
        } catch (_: OutOfMemoryError) {
            RemuxOutcome.Failure("内存不足，导出失败，请关闭在线试播后重试（临时分片已保留）")
        } catch (e: Exception) {
            RemuxOutcome.Failure("重封装失败：${e.message ?: "未知错误"}（临时分片已保留，可重试或改选 TS 导出）")
        }
    }

    // ------------------------------------------------------------------
    // 零拷贝 / 直拼路径
    // ------------------------------------------------------------------

    private fun exportDirectFile(
        task: DownloadTaskRecord,
        sourceFile: File,
        ext: String,
        mimeType: String
    ): RemuxOutcome {
        if (!sourceFile.exists() || sourceFile.length() <= 0L) {
            return RemuxOutcome.Failure("临时文件缺失，请重试下载")
        }
        val path = writeFileToDownloads(task.name, ext, mimeType) { outStream ->
            FileInputStream(sourceFile).use { input ->
                input.copyTo(outStream, bufferSize = 64 * 1024)
            }
        }
        sourceFile.delete()
        TempDirCleaner.deleteIfEmpty(sourceFile.parentFile)
        return RemuxOutcome.Success(path)
    }

    private fun exportDualTrackM3u8(
        task: DownloadTaskRecord,
        units: List<DownloadUnitRecord>,
        tempDir: File
    ): RemuxOutcome {
        if (task.targetFormat == TargetFormat.TS) {
            return RemuxOutcome.Failure("音画分离流不支持直接输出 TS 容器，请改选 MP4 或 MKV 格式")
        }
        return writeRemuxedOutput(task, tempDir, task.targetFormat) { outFile ->
            DualTrackMuxPipeline.remuxDualTrack(task.targetFormat, units, tempDir, outFile)
        }
    }

    private fun exportM3u8ToTs(
        task: DownloadTaskRecord,
        units: List<DownloadUnitRecord>,
        tempDir: File
    ): RemuxOutcome {
        if (hasInitMap(tempDir)) {
            return RemuxOutcome.Failure("fMP4 分片无法直接输出为 TS 容器，请改选 MP4 或 MKV 格式")
        }
        val sortedUnits = units.sortedBy { it.unitIndex }
        if (sortedUnits.isEmpty()) {
            return RemuxOutcome.Failure("分片列表为空")
        }
        val path = writeFileToDownloads(task.name, "ts", "video/mp2t") { outStream ->
            for (unit in sortedUnits) {
                val segFile = File(unit.tempPath)
                if (!segFile.exists()) {
                    throw IllegalStateException("分片 ${unit.unitIndex} 缺失")
                }
                FileInputStream(segFile).use { it.copyTo(outStream, bufferSize = 64 * 1024) }
            }
        }
        tempDir.deleteRecursively()
        return RemuxOutcome.Success(path)
    }

    /** fMP4（init.mp4 + .m4s）→ MP4：fMP4 本就是 MP4 容器，直接按序拼接（零解析）。 */
    private fun exportFmp4ToMp4(
        task: DownloadTaskRecord,
        units: List<DownloadUnitRecord>,
        tempDir: File
    ): RemuxOutcome {
        val files = buildFmp4FileList(units, tempDir)
        val path = writeFileToDownloads(task.name, "mp4", "video/mp4") { out ->
            for (f in files) {
                FileInputStream(f).use { it.copyTo(out, bufferSize = 64 * 1024) }
            }
        }
        tempDir.deleteRecursively()
        return RemuxOutcome.Success(path)
    }

    // ------------------------------------------------------------------
    // Media3 + MediaMuxer / SimpleMkvMuxer 重封装路径
    // ------------------------------------------------------------------

    private fun remuxTs(
        task: DownloadTaskRecord,
        units: List<DownloadUnitRecord>,
        tempDir: File,
        target: TargetFormat
    ): RemuxOutcome {
        val segments = units.sortedBy { it.unitIndex }.map {
            val f = File(it.tempPath)
            if (!f.exists() || f.length() <= 0L) {
                throw IllegalStateException("分片 ${it.unitIndex} 缺失")
            }
            f
        }
        return remux(task, tempDir, MuxPipeline.MuxInput.Files(MuxPipeline.MuxInput.Kind.TS, segments), target)
    }

    private fun remuxFmp4ToMkv(
        task: DownloadTaskRecord,
        units: List<DownloadUnitRecord>,
        tempDir: File
    ): RemuxOutcome {
        val files = buildFmp4FileList(units, tempDir)
        return remux(task, tempDir, MuxPipeline.MuxInput.Files(MuxPipeline.MuxInput.Kind.FMP4, files), TargetFormat.MKV)
    }

    private fun remuxMp4ToMkv(
        task: DownloadTaskRecord,
        tempDir: File
    ): RemuxOutcome {
        val src = File(tempDir, "output.part")
        require(src.exists() && src.length() > 0L) { "临时文件缺失，请重试下载" }
        return remux(task, tempDir, MuxPipeline.MuxInput.Files(MuxPipeline.MuxInput.Kind.MP4, listOf(src)), TargetFormat.MKV)
    }

    private fun remuxMkvToMp4(
        task: DownloadTaskRecord,
        tempDir: File
    ): RemuxOutcome {
        val src = File(tempDir, "output.part")
        require(src.exists() && src.length() > 0L) { "临时文件缺失，请重试下载" }
        return remux(task, tempDir, MuxPipeline.MuxInput.Files(MuxPipeline.MuxInput.Kind.MKV, listOf(src)), TargetFormat.MP4)
    }

    /**
     * 统一重封装入口：先生成目标临时文件（MediaMuxer/SimpleMkvMuxer 需要可寻址输出），
     * 再流式复制到 MediaStore / 下载目录；成功后才清理 tempDir。
     */
    private fun remux(
        task: DownloadTaskRecord,
        tempDir: File,
        input: MuxPipeline.MuxInput,
        target: TargetFormat
    ): RemuxOutcome = writeRemuxedOutput(task, tempDir, target) { outFile ->
        when (target) {
            TargetFormat.MP4 -> MuxPipeline.remuxToMp4(input, outFile)
            TargetFormat.MKV -> MuxPipeline.remuxToMkv(input, outFile)
            TargetFormat.TS -> throw IllegalArgumentException("TS 目标不走重封装管线")
        }
    }

    private fun writeRemuxedOutput(
        task: DownloadTaskRecord,
        tempDir: File,
        target: TargetFormat,
        writer: (File) -> Unit
    ): RemuxOutcome {
        val (ext, mime) = when (target) {
            TargetFormat.MP4 -> "mp4" to "video/mp4"
            TargetFormat.MKV -> "mkv" to "video/x-matroska"
            TargetFormat.TS -> "ts" to "video/mp2t"
        }
        val outFile = File(tempDir, "output_remux.tmp")
        if (outFile.exists()) outFile.delete()
        try {
            writer(outFile)
            if (!outFile.exists() || outFile.length() <= 0L) {
                throw IllegalStateException("重封装输出为空")
            }
            val path = writeFileToDownloads(task.name, ext, mime) { out ->
                FileInputStream(outFile).use { it.copyTo(out, bufferSize = 64 * 1024) }
            }
            tempDir.deleteRecursively()
            return RemuxOutcome.Success(path)
        } catch (e: Exception) {
            outFile.delete()
            throw e
        }
    }

    // ------------------------------------------------------------------
    // 工具
    // ------------------------------------------------------------------

    private fun hasInitMap(tempDir: File): Boolean {
        val f = File(tempDir, "init.mp4")
        return f.exists() && f.length() > 0L
    }

    private fun buildFmp4FileList(
        units: List<DownloadUnitRecord>,
        tempDir: File
    ): List<File> {
        val list = ArrayList<File>()
        val initFile = File(tempDir, "init.mp4")
        if (initFile.exists() && initFile.length() > 0L) list.add(initFile)
        val sorted = units.sortedBy { it.unitIndex }
        if (sorted.isEmpty()) throw IllegalStateException("分片列表为空")
        for (unit in sorted) {
            val seg = File(unit.tempPath)
            if (!seg.exists() || seg.length() <= 0L) {
                throw IllegalStateException("分片 ${unit.unitIndex} 缺失")
            }
            list.add(seg)
        }
        return list
    }

    private fun writeFileToDownloads(
        baseName: String,
        ext: String,
        mimeType: String,
        writer: (java.io.OutputStream) -> Unit
    ): String {
        val safeBase = baseName.replace(Regex("""[\\/:*?"<>|]"""), "_").trim().ifBlank { "LiteDL_Video" }

        // 优先写入用户通过 SAF 选择的目录；失败或未配置时回退默认 Download/LiteDL/
        val saveDirUri = saveDirResolver()
        if (!saveDirUri.isNullOrBlank()) {
            val writeResult = try {
                writeToTree(saveDirUri, safeBase, ext, mimeType, writer)
            } catch (e: Exception) {
                null
            }
            if (writeResult != null) return writeResult
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = context.contentResolver
            val fileName = "$safeBase.$ext"
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/LiteDL")
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("无法创建 MediaStore 目标文件")
            try {
                resolver.openOutputStream(uri)?.use { out ->
                    writer(out)
                    out.flush()
                } ?: throw IllegalStateException("无法写入 MediaStore 输出流")

                val doneValues = ContentValues().apply {
                    put(MediaStore.Downloads.IS_PENDING, 0)
                }
                resolver.update(uri, doneValues, null, null)
                return uri.toString()
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
        } else {
            val baseDir = context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: context.filesDir
            val outDir = File(baseDir, "LiteDL").apply { mkdirs() }
            var candidate = File(outDir, "$safeBase.$ext")
            var suffix = 1
            while (candidate.exists()) {
                candidate = File(outDir, "${safeBase}_$suffix.$ext")
                suffix++
            }
            FileOutputStream(candidate).use { out ->
                writer(out)
                out.flush()
            }
            return candidate.absolutePath
        }
    }

    /**
     * 通过 SAF 目录树 URI 写入单个文件：在所选目录下创建新文档并返回其 content:// URI。
     * 与 MediaStore 回退分支保持一致——同名冲突自动改名（`名称 (n).扩展名`），绝不覆盖既有文件。
     * 失败抛异常由调用方回退默认目录。
     */
    private fun writeToTree(
        treeUri: String,
        safeBase: String,
        ext: String,
        mimeType: String,
        writer: (java.io.OutputStream) -> Unit
    ): String {
        val docUri = createUniqueDocument(Uri.parse(treeUri), safeBase, ext, mimeType)
        context.contentResolver.openOutputStream(docUri, "w")?.use { out ->
            writer(out)
            out.flush()
        } ?: throw IllegalStateException("无法写入所选目录")
        return docUri.toString()
    }

    /**
     * 在目标目录树中创建不与既有文件冲突的文档：依次尝试 `名称.扩展名`、
     * `名称 (1).扩展名`…… 直到找到未占用的名称，交由 DocumentsContract 创建。
     */
    private fun createUniqueDocument(
        tree: Uri,
        safeBase: String,
        ext: String,
        mimeType: String
    ): Uri {
        val resolver = context.contentResolver
        var suffix = 0
        while (suffix <= MAX_NAME_SUFFIX) {
            val name = if (suffix == 0) "$safeBase.$ext" else "$safeBase ($suffix).$ext"
            if (findTreeChild(tree, name) == null) {
                // createDocument 的 parent 必须是 document URI（tree URI 会抛 IllegalArgumentException）。
                val parent = DocumentsContract.buildDocumentUriUsingTree(
                    tree,
                    DocumentsContract.getTreeDocumentId(tree)
                )
                return DocumentsContract.createDocument(resolver, parent, mimeType, name)
                    ?: throw IllegalStateException("无法在所选目录创建文件")
            }
            suffix++
        }
        throw IllegalStateException("所选目录同名文件过多：$safeBase.$ext")
    }

    private fun findTreeChild(tree: Uri, displayName: String): Uri? {
        val resolver = context.contentResolver
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(
            tree,
            DocumentsContract.getTreeDocumentId(tree)
        )
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME
        )
        val displayNameLower = displayName.lowercase()
        resolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
            while (cursor.moveToNext()) {
                val id = cursor.getString(
                    cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                )
                val name = cursor.getString(
                    cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                )
                if (name != null && name.lowercase() == displayNameLower) {
                    return DocumentsContract.buildDocumentUriUsingTree(tree, id)
                }
            }
        }
        return null
    }
}