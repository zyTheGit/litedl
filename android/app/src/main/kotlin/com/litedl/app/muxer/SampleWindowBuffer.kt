package com.litedl.app.muxer

/**
 * 按 Media3 `TrackOutput` 契约累积样本字节的滑动窗口缓冲。
 *
 * 契约要点（见 `TrackOutput#sampleMetadata`）：`size` 与 `offset` 都相对「累计写入数据的
 * 末尾」计量，样本区间为 `[写入总量 - offset - size, 写入总量 - offset)`；而 `sampleData()`
 * 是按**输入块**粒度回调的——同一个块里可能同时含有上一个访问单元的尾部与下一个访问单元
 * 的开头（`ts/H264Reader` 每遇 AUD 才结算上一个样本，此时 AUD 字节已经写进 TrackOutput）。
 *
 * 因此「每发出一个样本就清空缓冲」会把属于下一个访问单元的字节丢掉，并让后续窗口整体前移；
 * 表现为样本首字节不再是起始码、首 4 字节被当作 NAL 长度而越界（真机侧即
 * `IllegalStateException: Top bit not zero`）。本类只在样本发出后丢弃其左侧已消费的前缀，
 * `offset` 覆盖的尾部字节必定保留给下一个样本。
 *
 * 纯 Kotlin 实现、零 Android 依赖，供 JVM 单测直接驱动。
 */
class SampleWindowBuffer(initialCapacity: Int = 64 * 1024) {

    private var data = ByteArray(initialCapacity.coerceAtLeast(1 shl 10))
    private var head = 0
    private var tail = 0

    /** 尚未被样本消费的字节数。 */
    val size: Int get() = tail - head

    fun append(from: ByteArray, off: Int, len: Int) {
        if (len <= 0) return
        ensure(len)
        from.copyInto(data, tail, off, off + len)
        tail += len
    }

    /**
     * 取出一段样本窗口并丢弃其之前的字节。
     *
     * @param size 样本字节数（相对累计末尾）
     * @param offset 样本之后仍属下一个访问单元的字节数
     * @return 样本字节副本；窗口头部已被丢弃时返回 null（调用方应跳过该样本，
     *   避免把错位字节当成合法负载写出）
     */
    fun takeSample(size: Int, offset: Int): ByteArray? {
        if (size <= 0 || offset < 0) return null
        val end = tail - offset
        val start = end - size
        if (start < head || end > tail) {
            head = end.coerceIn(head, tail)
            return null
        }
        val sample = data.copyOfRange(start, end)
        head = end
        return sample
    }

    /** 丢弃所有未消费字节（轨道结束 / 异常兜底）。 */
    fun reset() {
        head = 0
        tail = 0
    }

    private fun ensure(extra: Int) {
        if (tail + extra <= data.size) return
        val used = tail - head
        if (used + extra <= data.size) {
            data.copyInto(data, 0, head, tail)
        } else {
            var capacity = data.size
            while (capacity < used + extra) capacity = capacity shl 1
            data = data.copyInto(ByteArray(capacity), 0, head, tail)
        }
        head = 0
        tail = used
    }
}
