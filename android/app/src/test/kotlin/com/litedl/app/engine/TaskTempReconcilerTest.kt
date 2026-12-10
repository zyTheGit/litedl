package com.litedl.app.engine

import android.content.Context
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.io.File

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [33])
class TaskTempReconcilerTest {

    private fun makeDirectTask(id: String, totalBytes: Long = 1024L) = DownloadTaskRecord(
        id = id,
        name = "DirectVideo",
        sourceUrl = "https://example.org/video.mp4",
        sourceType = SourceType.MP4,
        selectedVariantUrl = "https://example.org/video.mp4",
        qualityLabel = "1080p",
        codecLabel = "H.264",
        variantsJson = "[]",
        targetFormat = TargetFormat.MP4,
        headersJson = "{}",
        status = TaskStatus.FAILED,
        queueOrder = 0,
        totalBytes = totalBytes,
        downloadedBytes = totalBytes,
        totalUnits = 1,
        completedUnits = 1,
        outputPath = null,
        errorMsg = "临时文件缺失",
        createdAt = 1000L,
        updatedAt = 1000L
    )

    private fun makeM3u8Task(id: String, playlistUrl: String) = DownloadTaskRecord(
        id = id,
        name = "HlsVideo",
        sourceUrl = playlistUrl,
        sourceType = SourceType.M3U8,
        selectedVariantUrl = playlistUrl,
        qualityLabel = "1080p",
        codecLabel = "H.264",
        variantsJson = "[]",
        targetFormat = TargetFormat.MP4,
        headersJson = "{}",
        status = TaskStatus.FAILED,
        queueOrder = 1,
        totalBytes = 0L,
        downloadedBytes = 300L,
        totalUnits = 3,
        completedUnits = 3,
        outputPath = null,
        errorMsg = "分片缺失",
        createdAt = 1000L,
        updatedAt = 1000L
    )

    @Test
    fun `direct task resets units to pending when output part was cleared`() {
        val context: Context = RuntimeEnvironment.getApplication()
        context.deleteDatabase(TaskDatabaseSchema.DB_NAME)
        val db = TaskDatabase(context)
        val tempDir = File(context.cacheDir, "reconcile_direct").apply {
            deleteRecursively()
            mkdirs()
        }
        val client = OkHttpClient()
        val unitBuilder = HlsUnitBuilder(SourceProber(client), client)

        try {
            val task = makeDirectTask("direct-1")
            val partPath = File(tempDir, "output.part").absolutePath
            val units = listOf(
                DownloadUnitRecord("direct-1", 0, task.sourceUrl, 0L, 1023L, 1024L, null, null, UnitStatus.DONE, partPath, 0)
            )
            db.insertTaskWithUnits(task, units)

            // 模拟清除缓存后 output.part 丢失
            val reconciled = TaskTempReconciler.reconcileBeforeRun(task, units, tempDir, emptyMap(), db, unitBuilder)
            assertEquals(1, reconciled.size)
            assertEquals(UnitStatus.PENDING, reconciled[0].status)
            assertEquals(0L, reconciled[0].downloadedOffset)

            val savedTask = db.getTask("direct-1")!!
            assertEquals(0L, savedTask.downloadedBytes)
            assertEquals(0, savedTask.completedUnits)
        } finally {
            tempDir.deleteRecursively()
            db.close()
        }
    }

    @Test
    fun `m3u8 partial cache loss resets only missing segments`() {
        val context: Context = RuntimeEnvironment.getApplication()
        context.deleteDatabase(TaskDatabaseSchema.DB_NAME)
        val db = TaskDatabase(context)
        val tempDir = File(context.cacheDir, "reconcile_partial").apply {
            deleteRecursively()
            mkdirs()
        }
        val client = OkHttpClient()
        val unitBuilder = HlsUnitBuilder(SourceProber(client), client)

        try {
            val seg0 = File(tempDir, "0.seg").apply { writeBytes(ByteArray(100) { 1 }) }
            val seg1 = File(tempDir, "1.seg") // 缺失
            val seg2 = File(tempDir, "2.seg").apply { writeBytes(ByteArray(200) { 2 }) }
            val task = makeM3u8Task("hls-partial", "https://example.org/play.m3u8")
            val units = listOf(
                DownloadUnitRecord("hls-partial", 0, "https://example.org/0.ts", 0, -1, 100, null, null, UnitStatus.DONE, seg0.absolutePath, 0),
                DownloadUnitRecord("hls-partial", 1, "https://example.org/1.ts", 0, -1, 100, null, null, UnitStatus.DONE, seg1.absolutePath, 0),
                DownloadUnitRecord("hls-partial", 2, "https://example.org/2.ts", 0, -1, 200, null, null, UnitStatus.DONE, seg2.absolutePath, 0)
            )
            db.insertTaskWithUnits(task, units)

            val reconciled = TaskTempReconciler.reconcileBeforeRun(task, units, tempDir, emptyMap(), db, unitBuilder)
            assertEquals(UnitStatus.DONE, reconciled[0].status)
            assertEquals(UnitStatus.PENDING, reconciled[1].status)
            assertEquals(0L, reconciled[1].downloadedOffset)
            assertEquals(UnitStatus.DONE, reconciled[2].status)

            val savedTask = db.getTask("hls-partial")!!
            assertEquals(2, savedTask.completedUnits)
            assertEquals(300L, savedTask.downloadedBytes)
        } finally {
            tempDir.deleteRecursively()
            db.close()
        }
    }

    @Test
    fun `m3u8 full cache wipe rebuilds playlist units including fmp4 init map`() {
        val server = MockWebServer()
        server.enqueue(
            MockResponse().setBody(
                """
                #EXTM3U
                #EXT-X-VERSION:7
                #EXT-X-MAP:URI="init.mp4"
                #EXTINF:4.0,
                seg0.m4s
                #EXTINF:4.0,
                seg1.m4s
                #EXT-X-ENDLIST
                """.trimIndent()
            )
        )
        server.enqueue(MockResponse().setBody("ftyp_init_bytes"))
        server.start()

        val context: Context = RuntimeEnvironment.getApplication()
        context.deleteDatabase(TaskDatabaseSchema.DB_NAME)
        val db = TaskDatabase(context)
        val tempDir = File(context.cacheDir, "reconcile_wipe")
        tempDir.deleteRecursively()
        val client = OkHttpClient()
        val unitBuilder = HlsUnitBuilder(SourceProber(client), client)

        try {
            val playlistUrl = server.url("/stream/index.m3u8").toString()
            val task = makeM3u8Task("hls-wipe", playlistUrl)
            val staleUnits = listOf(
                DownloadUnitRecord("hls-wipe", 0, "https://expired.invalid/0.m4s", 0, -1, 150, null, null, UnitStatus.DONE, File(tempDir, "0.seg").absolutePath, 0),
                DownloadUnitRecord("hls-wipe", 1, "https://expired.invalid/1.m4s", 0, -1, 150, null, null, UnitStatus.DONE, File(tempDir, "1.seg").absolutePath, 0)
            )
            db.insertTaskWithUnits(task, staleUnits)

            val reconciled = TaskTempReconciler.reconcileBeforeRun(task, staleUnits, tempDir, emptyMap(), db, unitBuilder)
            assertEquals(2, reconciled.size)
            assertTrue(reconciled.all { it.status == UnitStatus.PENDING })
            assertTrue(reconciled[0].url.endsWith("/stream/seg0.m4s"))
            assertTrue(File(tempDir, "init.mp4").exists())
        } finally {
            server.shutdown()
            tempDir.deleteRecursively()
            db.close()
        }
    }
}
