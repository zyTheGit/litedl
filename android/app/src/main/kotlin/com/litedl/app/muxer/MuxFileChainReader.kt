package com.litedl.app.muxer

import androidx.media3.common.C
import java.io.File
import java.io.RandomAccessFile

/**
 * 多文件链式随机读取器（支持 fMP4 / MP4 / MKV 跨文件 seek，同一时刻仅持有一个打开的 FD）。
 *
 * 初始化仅读取文件长度，按需懒打开当前文件并在跨文件切换时关闭上一个句柄，
 * 避免长 fMP4 列表触发 `Too many open files (EMFILE)`。
 */
internal class MuxFileChainReader(files: List<File>) : MuxPipeline.PositionAwareReader {

    private val activeFiles: List<File> = files.filter { it.exists() && it.length() > 0L }
    private val ends: LongArray
    private val total: Long

    private var index = 0
    private var absPos = 0L
    private var openIndex = -1
    private var openRaf: RandomAccessFile? = null
    private var closed = false

    init {
        var acc = 0L
        ends = LongArray(activeFiles.size) { i ->
            acc += activeFiles[i].length()
            acc
        }
        total = acc
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length <= 0) return 0
        if (absPos >= total) return C.RESULT_END_OF_INPUT
        var got = 0
        while (got < length && index < activeFiles.size) {
            val raf = ensureOpenRaf(index)
            val fileStart = if (index == 0) 0L else ends[index - 1]
            val local = absPos - fileStart
            if (raf.filePointer != local) raf.seek(local)
            val n = try {
                raf.read(buffer, offset + got, length - got)
            } catch (_: java.io.EOFException) {
                -1
            }
            if (n > 0) {
                got += n
                absPos += n
            } else {
                closeOpenRaf()
                index++
            }
        }
        return got
    }

    override fun seek(absolute: Long) {
        require(absolute in 0..total) { "seek 越界: $absolute / $total" }
        if (absolute == total) {
            closeOpenRaf()
            index = activeFiles.size
            absPos = total
            return
        }
        var lo = 0
        var hi = ends.size - 1
        while (lo < hi) {
            val mid = (lo + hi) ushr 1
            if (ends[mid] <= absolute) lo = mid + 1 else hi = mid
        }
        index = lo
        val fileStart = if (lo == 0) 0L else ends[lo - 1]
        absPos = absolute
        ensureOpenRaf(lo).seek(absolute - fileStart)
    }

    override fun close() {
        if (closed) return
        closed = true
        closeOpenRaf()
    }

    private fun ensureOpenRaf(targetIndex: Int): RandomAccessFile {
        val current = openRaf
        if (current != null && openIndex == targetIndex) {
            return current
        }
        closeOpenRaf()
        return RandomAccessFile(activeFiles[targetIndex], "r").also {
            openRaf = it
            openIndex = targetIndex
        }
    }

    private fun closeOpenRaf() {
        runCatching { openRaf?.close() }
        openRaf = null
        openIndex = -1
    }
}
