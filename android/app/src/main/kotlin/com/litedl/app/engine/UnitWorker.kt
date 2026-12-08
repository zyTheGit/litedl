package com.litedl.app.engine

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentHashMap
import javax.crypto.Cipher
import javax.crypto.CipherInputStream
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

class UnitWorker(
    private val httpClient: OkHttpClient,
    private val rateLimiter: GlobalTokenBucket
) {
    private val keyCache = ConcurrentHashMap<String, ByteArray>()

    companion object {
        private const val BUFFER_SIZE = 32 * 1024
        private const val CHECKPOINT_INTERVAL_BYTES = 512L * 1024L
        private const val MAX_RETRIES = 3
    }

    suspend fun downloadM3u8Segment(
        unit: DownloadUnitRecord,
        headers: Map<String, String>,
        onBytesDelta: (Long) -> Unit
    ): Long {
        val segFile = File(unit.tempPath)
        segFile.parentFile?.mkdirs()
        if (segFile.exists() && segFile.length() > 0L) {
            return segFile.length()
        }

        val partFile = File(segFile.parentFile, "${segFile.nameWithoutExtension}.part")
        var lastError: IOException? = null

        for (attempt in 0 until MAX_RETRIES) {
            currentCoroutineContext().ensureActive()
            try {
                val keyBytes = unit.keyUrl?.let { fetchAesKey(unit.taskId, it, headers) }
                val req = buildRequest(unit.url, headers).get().build()
                var written = 0L
                var expectedLen = -1L

                httpClient.newCall(req).execute().use { resp ->
                    if (!resp.isSuccessful) {
                        throw IOException("分片下载失败 HTTP ${resp.code}")
                    }
                    if (keyBytes == null) {
                        expectedLen = resp.header("Content-Length")?.toLongOrNull() ?: -1L
                    }
                    val bodyStream = resp.body?.byteStream() ?: throw IOException("分片响应为空")
                    val input: InputStream = if (keyBytes != null) {
                        val ivBytes = hexToBytes(unit.keyIv ?: "0".repeat(32))
                        val cipher = Cipher.getInstance("AES/CBC/PKCS5Padding")
                        cipher.init(
                            Cipher.DECRYPT_MODE,
                            SecretKeySpec(keyBytes, "AES"),
                            IvParameterSpec(ivBytes)
                        )
                        CipherInputStream(bodyStream, cipher)
                    } else {
                        bodyStream
                    }

                    FileOutputStream(partFile).use { out ->
                        input.use { stream ->
                            val buffer = ByteArray(BUFFER_SIZE)
                            while (true) {
                                currentCoroutineContext().ensureActive()
                                val read = stream.read(buffer)
                                if (read == -1) break
                                if (read > 0) {
                                    rateLimiter.acquire(read)
                                    out.write(buffer, 0, read)
                                    written += read
                                    onBytesDelta(read.toLong())
                                }
                            }
                            out.flush()
                        }
                    }
                }

                if (written <= 0L) {
                    throw IOException("分片内容长度为 0")
                }
                if (expectedLen > 0L && written != expectedLen) {
                    throw IOException("分片下载不完整 ($written/$expectedLen)")
                }
                if (segFile.exists()) segFile.delete()
                if (!partFile.renameTo(segFile)) {
                    partFile.copyTo(segFile, overwrite = true)
                    partFile.delete()
                }
                return written
            } catch (ce: CancellationException) {
                throw ce
            } catch (ioe: IOException) {
                lastError = ioe
                partFile.delete()
                if (attempt + 1 < MAX_RETRIES) {
                    delay(400L * (attempt + 1))
                }
            }
        }
        throw lastError ?: IOException("分片下载失败")
    }

    suspend fun downloadDirectRangeUnit(
        unit: DownloadUnitRecord,
        headers: Map<String, String>,
        onBytesDelta: (Long) -> Unit,
        onOffsetCheckpoint: (Long) -> Unit
    ): Long {
        val totalExpected = (unit.rangeEnd - unit.rangeStart + 1L).coerceAtLeast(0L)
        var currentOffset = unit.downloadedOffset.coerceIn(0L, totalExpected)
        if (currentOffset >= totalExpected && totalExpected > 0L) {
            return totalExpected
        }

        val targetFile = File(unit.tempPath)
        targetFile.parentFile?.mkdirs()
        var lastError: IOException? = null

        for (attempt in 0 until MAX_RETRIES) {
            currentCoroutineContext().ensureActive()
            val startByte = unit.rangeStart + currentOffset
            try {
                val req = buildRequest(unit.url, headers)
                    .header("Range", "bytes=$startByte-${unit.rangeEnd}")
                    .get()
                    .build()

                httpClient.newCall(req).execute().use { resp ->
                    if (resp.code != 206 && !(resp.code == 200 && startByte == 0L)) {
                        throw IOException("Range 请求失败 HTTP ${resp.code}")
                    }
                    val stream = resp.body?.byteStream() ?: throw IOException("直链响应为空")
                    RandomAccessFile(targetFile, "rw").use { raf ->
                        val channel = raf.channel
                        channel.position(startByte)
                        val buffer = ByteArray(BUFFER_SIZE)
                        var bytesSinceCheckpoint = 0L

                        stream.use { input ->
                            while (true) {
                                currentCoroutineContext().ensureActive()
                                val remaining = totalExpected - currentOffset
                                if (remaining <= 0L) break
                                val toRead = minOf(buffer.size.toLong(), remaining).toInt()
                                val read = input.read(buffer, 0, toRead)
                                if (read == -1) break
                                if (read > 0) {
                                    rateLimiter.acquire(read)
                                    val bb = ByteBuffer.wrap(buffer, 0, read)
                                    while (bb.hasRemaining()) {
                                        channel.write(bb)
                                    }
                                    currentOffset += read
                                    bytesSinceCheckpoint += read
                                    onBytesDelta(read.toLong())
                                    if (bytesSinceCheckpoint >= CHECKPOINT_INTERVAL_BYTES) {
                                        onOffsetCheckpoint(currentOffset)
                                        bytesSinceCheckpoint = 0L
                                    }
                                }
                            }
                        }
                        channel.force(false)
                    }
                }
                onOffsetCheckpoint(currentOffset)
                return currentOffset
            } catch (ce: CancellationException) {
                onOffsetCheckpoint(currentOffset)
                throw ce
            } catch (ioe: IOException) {
                onOffsetCheckpoint(currentOffset)
                lastError = ioe
                if (attempt + 1 < MAX_RETRIES) {
                    delay(400L * (attempt + 1))
                }
            }
        }
        throw lastError ?: IOException("直链分块下载失败")
    }

    suspend fun downloadDirectSequential(
        unit: DownloadUnitRecord,
        headers: Map<String, String>,
        onBytesDelta: (Long) -> Unit,
        onOffsetCheckpoint: (Long) -> Unit
    ): Long {
        val targetFile = File(unit.tempPath)
        targetFile.parentFile?.mkdirs()
        var totalWritten = 0L
        var lastError: IOException? = null

        for (attempt in 0 until MAX_RETRIES) {
            currentCoroutineContext().ensureActive()
            try {
                totalWritten = 0L
                val req = buildRequest(unit.url, headers).get().build()
                httpClient.newCall(req).execute().use { resp ->
                    if (!resp.isSuccessful) {
                        throw IOException("直链下载失败 HTTP ${resp.code}")
                    }
                    val stream = resp.body?.byteStream() ?: throw IOException("直链响应为空")
                    FileOutputStream(targetFile, false).use { out ->
                        val buffer = ByteArray(BUFFER_SIZE)
                        var sinceCheckpoint = 0L
                        stream.use { input ->
                            while (true) {
                                currentCoroutineContext().ensureActive()
                                val read = input.read(buffer)
                                if (read == -1) break
                                if (read > 0) {
                                    rateLimiter.acquire(read)
                                    out.write(buffer, 0, read)
                                    totalWritten += read
                                    sinceCheckpoint += read
                                    onBytesDelta(read.toLong())
                                    if (sinceCheckpoint >= CHECKPOINT_INTERVAL_BYTES) {
                                        onOffsetCheckpoint(totalWritten)
                                        sinceCheckpoint = 0L
                                    }
                                }
                            }
                        }
                        out.flush()
                    }
                }
                onOffsetCheckpoint(totalWritten)
                return totalWritten
            } catch (ce: CancellationException) {
                throw ce
            } catch (ioe: IOException) {
                lastError = ioe
                if (attempt + 1 < MAX_RETRIES) {
                    delay(400L * (attempt + 1))
                }
            }
        }
        throw lastError ?: IOException("直链顺序下载失败")
    }

    fun clearTaskKeys(taskId: String) {
        val prefix = "$taskId|"
        keyCache.keys.removeIf { it.startsWith(prefix) }
    }

    private fun fetchAesKey(
        taskId: String,
        keyUrl: String,
        headers: Map<String, String>
    ): ByteArray {
        val cacheKey = "$taskId|$keyUrl"
        keyCache[cacheKey]?.let { return it }

        val req = buildRequest(keyUrl, headers).get().build()
        httpClient.newCall(req).execute().use { resp ->
            if (!resp.isSuccessful) {
                throw IOException("获取 AES-128 Key 失败 HTTP ${resp.code}")
            }
            val bytes = resp.body?.bytes() ?: throw IOException("AES-128 Key 为空")
            if (bytes.size != 16) {
                throw IOException("AES-128 Key 长度异常: ${bytes.size}")
            }
            keyCache[cacheKey] = bytes
            return bytes
        }
    }

    private fun buildRequest(url: String, headers: Map<String, String>): Request.Builder {
        val builder = Request.Builder().url(url)
        for ((k, v) in headers) {
            if (k.isNotBlank() && v.isNotBlank()) {
                builder.header(k.trim(), v.trim())
            }
        }
        return builder
    }

    private fun hexToBytes(hex: String): ByteArray {
        val clean = hex.trim().padStart(32, '0').takeLast(32)
        val out = ByteArray(16)
        for (i in 0 until 16) {
            val byteVal = clean.substring(i * 2, i * 2 + 2).toIntOrNull(16)
                ?: throw IOException("非法 AES-128 IV 格式")
            out[i] = byteVal.toByte()
        }
        return out
    }
}
