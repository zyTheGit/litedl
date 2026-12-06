package com.litedl.app.muxer

import java.io.ByteArrayOutputStream
import java.io.FilterInputStream
import java.io.InputStream

/**
 * MPEG-TS 同步字节（0x47）扫描器。
 *
 * 部分视频站会把 `.ts` 分片伪装成 `.png`/`.jpg`：在真正的 MPEG-TS 流前插入一段随机字节
 * （图片头等）。本工具按 TS 包长（188 字节）为步长，寻找首个「连续命中 [requiredHits] 个
 * 0x47 同步字节」的位置，供上层跳过伪装前缀。
 *
 * 典型用例：先调用 [findSyncOffset] 确认偏移；流式场景直接使用 [TsSyncOffsetInputStream]
 * 在读取时自动跳过。
 */
object TsSyncOffset {
    const val SYNC_BYTE: Int = 0x47
    const val TS_PACKET_SIZE: Int = 188

    /**
     * 在 [data] 的 [offset] 起 [length] 范围内，寻找首个满足以下条件的位置 [i]
     * （[i] 相对 [offset] 的偏移）：`data[i + k*packetSize] == 0x47` 对
     * `k = 0..requiredHits-1` 全部成立，且最后一个校验位置不越界。
     *
     * @return 命中位置相对 [offset] 的偏移；未找到返回 -1。
     */
    fun findSyncOffset(
        data: ByteArray,
        offset: Int = 0,
        length: Int = data.size,
        packetSize: Int = TS_PACKET_SIZE,
        requiredHits: Int = 3
    ): Int {
        if (requiredHits < 1 || packetSize < 1) return -1
        val end = offset + length
        if (end > data.size) return -1
        // 最后一个校验位置 = i + (requiredHits-1)*packetSize，须 < end
        val maxStart = end - packetSize * (requiredHits - 1)
        if (maxStart <= offset) return -1
        var i = offset
        while (i < maxStart) {
            if (data[i].toInt() == SYNC_BYTE) {
                var hits = 1
                var pos = i + packetSize
                while (hits < requiredHits && pos < end && data[pos].toInt() == SYNC_BYTE) {
                    hits++
                    pos += packetSize
                }
                if (hits == requiredHits) return i - offset
            }
            i++
        }
        return -1
    }

    /**
     * 去掉伪装头后返回有效 TS 数据（从 [packetSize] 步长、[requiredHits] 次命中处截取）。
     * 未找到同步字时原样返回（由调用方决定是否报错）。
     */
    fun stripFakePrefix(
        data: ByteArray,
        packetSize: Int = TS_PACKET_SIZE,
        requiredHits: Int = 3
    ): ByteArray {
        val idx = findSyncOffset(data, packetSize = packetSize, requiredHits = requiredHits)
        if (idx <= 0) return data
        return data.copyOfRange(idx, data.size)
    }
}

/**
 * 带伪装头跳过的 TS 输入流：把 [input] 包装后，读取时自动跳过开头的垃圾字节，
 * 使第一个读出的字节恰好是 [packetSize] 对齐的 `0x47` 同步字节。
 *
 * 实现方式：构造时缓冲最多 [scanLimit] 字节来定位同步点，之后先输出缓冲内容、再直读底层流，
 * 因此不会丢失任何数据，也无需两次打开文件。
 *
 * @param syncOffset 找到的同步字相对原始流的位置；未找到时为 -1（不丢数据，原样透传）。
 */
class TsSyncOffsetInputStream(
    input: InputStream,
    private val packetSize: Int = TsSyncOffset.TS_PACKET_SIZE,
    private val requiredHits: Int = 3,
    private val scanLimit: Int = 64 * 1024
) : FilterInputStream(input) {

    @JvmField
    val syncOffset: Int

    private var skipBuffer: ByteArray? = null
    private var skipPos: Int = 0

    init {
        val (offset, remainder, found) = scanForSync()
        syncOffset = if (found) offset else -1
        // 未命中同步字时 remainder 是全部预读数据，必须原样透传；置 null 会丢 64KB。
        skipBuffer = remainder
    }

    private fun scanForSync(): Triple<Int, ByteArray, Boolean> {
        val raw = ByteArrayOutputStream()
        val chunk = ByteArray(4096)
        var total = 0
        while (total < scanLimit) {
            val n = super.read(chunk, 0, chunk.size)
            if (n < 0) break
            raw.write(chunk, 0, n)
            total += n
        }
        if (total == 0) return Triple(-1, ByteArray(0), false)
        val data = raw.toByteArray()
        val idx = TsSyncOffset.findSyncOffset(
            data,
            packetSize = packetSize,
            requiredHits = requiredHits
        )
        if (idx < 0) return Triple(-1, data, false)
        return Triple(idx, data.copyOfRange(idx, data.size), true)
    }

    override fun read(): Int {
        val single = ByteArray(1)
        val n = read(single, 0, 1)
        return if (n < 0) -1 else single[0].toInt() and 0xFF
    }

    override fun read(b: ByteArray, off: Int, len: Int): Int {
        if (len <= 0) return 0
        val buf = skipBuffer
        var pos = off
        var remain = len
        if (buf != null) {
            val avail = buf.size - skipPos
            if (avail > 0) {
                val n = minOf(avail, remain)
                buf.copyInto(b, pos, skipPos, skipPos + n)
                skipPos += n
                pos += n
                remain -= n
                if (remain == 0) return n
            }
            skipBuffer = null
        }
        val n = super.read(b, pos, remain)
        return when {
            n < 0 -> if (pos > off) pos - off else -1
            else -> (pos - off) + n
        }
    }
}