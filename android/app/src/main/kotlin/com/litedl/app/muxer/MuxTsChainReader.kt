package com.litedl.app.muxer

import androidx.media3.common.C
import java.io.File
import java.io.InputStream

/**
 * TS 分片链读取器：按需逐个打开文件，每个分片独立包一层 [TsSyncOffsetInputStream]。
 *
 * 相较原实现（一次性 inputStream() 打开全部分片 + 只在最外层包一层同步流）解决两处缺陷：
 * 1. 同一时刻只持有一个 FD，>1000 片的长 M3U8 不再触发 EMFILE；
 * 2. 每片各自的伪装 PNG/JPG 头都能被跳过，而非只有第 0 片。
 *
 * TS 源只读向前：extractor 请求回跳时抛异常（与原 InputStreamPositionReader 一致）。
 */
internal class MuxTsChainReader(
    private val files: List<File>,
    private val packetSize: Int = TsSyncOffset.TS_PACKET_SIZE,
    private val requiredHits: Int = 3,
    private val scanLimit: Int = 64 * 1024
) : MuxPipeline.PositionAwareReader {
    private var index = 0
    private var current: TsSyncOffsetInputStream? = null

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length <= 0) return 0
        while (index < files.size) {
            val stream = current ?: openCurrent() ?: run {
                index++
                continue
            }
            val n = try {
                stream.read(buffer, offset, length)
            } catch (e: java.io.EOFException) {
                -1
            }
            if (n > 0) return n
            closeCurrent()
            index++
        }
        return C.RESULT_END_OF_INPUT
    }

    private fun openCurrent(): TsSyncOffsetInputStream? {
        val file = files.getOrNull(index) ?: return null
        if (!file.exists() || file.length() == 0L) return null
        return TsSyncOffsetInputStream(
            file.inputStream(),
            packetSize = packetSize,
            requiredHits = requiredHits,
            scanLimit = scanLimit
        ).also { current = it }
    }

    private fun closeCurrent() {
        runCatching { current?.close() }
        current = null
    }

    override fun seek(absolute: Long) {
        throw IllegalStateException("TS 流不支持回跳（仅前向读取）")
    }

    override fun close() {
        closeCurrent()
    }
}

/** TS 分片之外的单流前向读取器（保留给单文件或显式输入流场景）。 */
internal class SingleStreamReader(
    private val input: InputStream
) : MuxPipeline.PositionAwareReader {
    override fun read(buffer: ByteArray, offset: Int, length: Int): Int =
        try {
            val n = input.read(buffer, offset, length)
            if (n < 0) C.RESULT_END_OF_INPUT else n
        } catch (e: java.io.EOFException) {
            C.RESULT_END_OF_INPUT
        }

    override fun seek(absolute: Long) {
        throw IllegalStateException("前向流不支持回跳")
    }

    override fun close() {
        runCatching { input.close() }
    }
}
