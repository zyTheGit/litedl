package com.litedl.app.engine

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [33])
class TaskDatabaseMigrationTest {

    private class LegacyV1Helper(context: Context) :
        SQLiteOpenHelper(context, TaskDatabaseSchema.DB_NAME, null, 1) {
        override fun onCreate(db: SQLiteDatabase) {
            db.execSQL(
                """
                CREATE TABLE download_tasks (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    source_url TEXT NOT NULL,
                    source_type TEXT NOT NULL,
                    selected_variant_url TEXT NOT NULL,
                    quality_label TEXT NOT NULL,
                    codec_label TEXT NOT NULL,
                    variants_json TEXT NOT NULL,
                    target_format TEXT NOT NULL,
                    headers_json TEXT NOT NULL,
                    status TEXT NOT NULL,
                    queue_order INTEGER NOT NULL,
                    total_bytes INTEGER NOT NULL DEFAULT 0,
                    downloaded_bytes INTEGER NOT NULL DEFAULT 0,
                    total_units INTEGER NOT NULL DEFAULT 0,
                    completed_units INTEGER NOT NULL DEFAULT 0,
                    output_path TEXT,
                    error_msg TEXT,
                    created_at INTEGER NOT NULL,
                    updated_at INTEGER NOT NULL
                )
                """.trimIndent()
            )
            db.execSQL(
                """
                CREATE TABLE download_units (
                    task_id TEXT NOT NULL,
                    unit_index INTEGER NOT NULL,
                    url TEXT NOT NULL,
                    range_start INTEGER NOT NULL DEFAULT 0,
                    range_end INTEGER NOT NULL DEFAULT -1,
                    downloaded_offset INTEGER NOT NULL DEFAULT 0,
                    key_url TEXT,
                    key_iv TEXT,
                    status TEXT NOT NULL,
                    temp_path TEXT NOT NULL,
                    retry_count INTEGER NOT NULL DEFAULT 0,
                    PRIMARY KEY (task_id, unit_index)
                )
                """.trimIndent()
            )
            db.execSQL(
                """
                INSERT INTO download_tasks VALUES (
                    'legacy-1', 'LegacyVideo', 'https://example.org/a.m3u8', 'M3U8',
                    'https://example.org/v.m3u8', '1080p', 'H.264', '[]', 'MP4', '{}',
                    'PAUSED', 0, 1024, 512, 2, 1, NULL, NULL, 1000, 1000
                )
                """.trimIndent()
            )
            db.execSQL(
                """
                INSERT INTO download_units VALUES (
                    'legacy-1', 0, 'https://example.org/0.ts', 0, -1, 512, NULL, NULL,
                    'DONE', '/tmp/0.seg', 0
                )
                """.trimIndent()
            )
        }

        override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) = Unit
    }

    @Test
    fun `upgrades v1 database to v2 preserving legacy tasks and supporting dual-track units`() {
        val context: Context = RuntimeEnvironment.getApplication()
        context.deleteDatabase(TaskDatabaseSchema.DB_NAME)

        LegacyV1Helper(context).use { legacy ->
            legacy.writableDatabase.close()
        }

        val db = TaskDatabase(context)
        try {
            val legacyTask = db.getTask("legacy-1")
            assertNotNull(legacyTask)
            assertEquals("", legacyTask!!.selectedAudioUrl)
            assertEquals("", legacyTask.audioLabel)

            val legacyUnits = db.getUnits("legacy-1")
            assertEquals(1, legacyUnits.size)
            assertEquals(UnitTrackType.VIDEO, legacyUnits[0].trackType)

            val dualTask = DownloadTaskRecord(
                id = "dual-1",
                name = "X_Video",
                sourceUrl = "https://video.twimg.com/master.m3u8",
                sourceType = SourceType.M3U8,
                selectedVariantUrl = "https://video.twimg.com/720.m3u8",
                qualityLabel = "720p",
                codecLabel = "H.264",
                variantsJson = "[]",
                targetFormat = TargetFormat.MP4,
                headersJson = "{}",
                status = TaskStatus.QUEUED,
                queueOrder = 1,
                totalBytes = 2048L,
                downloadedBytes = 0L,
                totalUnits = 2,
                completedUnits = 0,
                outputPath = null,
                errorMsg = null,
                createdAt = 2000L,
                updatedAt = 2000L,
                selectedAudioUrl = "https://video.twimg.com/audio.m3u8",
                audioLabel = "Audio · en"
            )
            val dualUnits = listOf(
                DownloadUnitRecord("dual-1", 0, "https://video.twimg.com/v0.m4s", 0, -1, 0, null, null, UnitStatus.PENDING, "/tmp/v_0.seg", 0, UnitTrackType.VIDEO),
                DownloadUnitRecord("dual-1", 1, "https://video.twimg.com/a0.m4s", 0, -1, 0, null, null, UnitStatus.PENDING, "/tmp/a_0.seg", 0, UnitTrackType.AUDIO)
            )
            db.insertTaskWithUnits(dualTask, dualUnits)

            val loaded = db.getTask("dual-1")!!
            assertEquals("https://video.twimg.com/audio.m3u8", loaded.selectedAudioUrl)
            assertEquals("Audio · en", loaded.audioLabel)
            val units = db.getUnits("dual-1")
            assertEquals(UnitTrackType.VIDEO, units[0].trackType)
            assertEquals(UnitTrackType.AUDIO, units[1].trackType)
        } finally {
            db.close()
        }
    }
}
