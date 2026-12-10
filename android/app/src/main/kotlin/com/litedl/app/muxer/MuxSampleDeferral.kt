package com.litedl.app.muxer

/**
 * 一条被暂存、待所有轨道就绪后再写入 sink 的样本。
 *
 * Media3 的 `ExtractorOutput.endTracks()` **早于**各轨 `format()` 到达：
 * TsExtractor 解析完 PMT 就回调 endTracks，而音视频 format 要等首个 ADTS 头 / SPS
 * 才发出。若首个音频样本一到就启动 muxer，稍后到达的视频轨 `addTrack` 会抛
 * IllegalStateException（MKV 侧表现为「未知轨道号 N」并整轨丢失）。
 */
internal data class DeferredSample(
    val trackId: Int,
    val data: ByteArray,
    val timeUs: Long,
    val keyframe: Boolean
)

/**
 * 轨道就绪前的样本暂存器（纯 Kotlin，可 JVM 单测）。
 *
 * 就绪判据：**已声明的轨道全部定轨**（`format()` 被接受或被判不支持），
 * 而非 endTracks 是否回调。用法：
 * 1. `ExtractorOutput.track()` 每次调用 → [expectTrack]；
 * 2. 每个 `format()` 结束（含被拒绝的轨道）→ [onFormatResolved]；
 * 3. 样本先 [offer]（返回 true 表示已暂存，不得写 sink）；
 * 4. 就绪后 [markTracksReady] 按到达顺序回放；`finish()` 时用 [releaseAll] 兜底。
 */
internal class MuxSampleDeferral(
    private val maxDeferredBytes: Long = DEFAULT_MAX_DEFERRED_BYTES
) {
    companion object {
        const val DEFAULT_MAX_DEFERRED_BYTES = 8L * 1024L * 1024L
    }

    private val pending = ArrayList<DeferredSample>()
    private var declaredTracks = 0
    private var resolvedTracks = 0
    private var deferredBytes = 0L
    private var overflowed = false

    val isReady: Boolean get() = overflowed || (declaredTracks > 0 && resolvedTracks >= declaredTracks)

    /** 轨道被声明（`ExtractorOutput.track()`）。 */
    fun expectTrack() {
        declaredTracks++
    }

    /** 某条已声明轨道已完成定轨（无论是否受支持）。 */
    fun onFormatResolved() {
        resolvedTracks++
    }

    /** 暂存一条样本；就绪或超出缓冲上限时返回 false，调用方应直接写入 sink。 */
    fun offer(sample: DeferredSample): Boolean {
        if (isReady) return false
        if (resolvedTracks > 0 && deferredBytes + sample.data.size > maxDeferredBytes) {
            overflowed = true
            return false
        }
        pending.add(sample)
        deferredBytes += sample.data.size
        return true
    }

    /** 就绪时交出暂存样本（按到达顺序）；未就绪返回空列表。 */
    fun markTracksReady(): List<DeferredSample> {
        if (!isReady) return emptyList()
        deferredBytes = 0L
        return pending.toList().also { pending.clear() }
    }

    /** 收尾兜底：不再等待，全部交出。 */
    fun releaseAll(): List<DeferredSample> {
        deferredBytes = 0L
        return pending.toList().also { pending.clear() }
    }
}
