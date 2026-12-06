package com.litedl.app.engine

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper

class TaskDatabase(context: Context) : SQLiteOpenHelper(
    context,
    DB_NAME,
    null,
    DB_VERSION
) {
    companion object {
        private const val DB_NAME = "litedl.db"
        private const val DB_VERSION = 1
        private const val TABLE_TASKS = "download_tasks"
        private const val TABLE_UNITS = "download_units"
    }

    override fun onConfigure(db: SQLiteDatabase) {
        super.onConfigure(db)
        db.setForeignKeyConstraintsEnabled(true)
        db.enableWriteAheadLogging()
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE $TABLE_TASKS (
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
            CREATE TABLE $TABLE_UNITS (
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
                PRIMARY KEY (task_id, unit_index),
                FOREIGN KEY (task_id) REFERENCES $TABLE_TASKS(id) ON DELETE CASCADE
            )
            """.trimIndent()
        )
        db.execSQL("CREATE INDEX idx_tasks_queue ON $TABLE_TASKS(queue_order, created_at)")
        db.execSQL("CREATE INDEX idx_units_status ON $TABLE_UNITS(task_id, status)")
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) = Unit

    @Synchronized
    fun nextQueueOrder(): Int {
        val db = readableDatabase
        db.rawQuery("SELECT COALESCE(MAX(queue_order), -1) + 1 FROM $TABLE_TASKS", null).use { c ->
            return if (c.moveToFirst()) c.getInt(0) else 0
        }
    }

    @Synchronized
    fun insertTaskWithUnits(task: DownloadTaskRecord, units: List<DownloadUnitRecord>) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            db.insertOrThrow(TABLE_TASKS, null, taskToContentValues(task))
            for (unit in units) {
                db.insertOrThrow(TABLE_UNITS, null, unitToContentValues(unit))
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    @Synchronized
    fun listTasks(): List<DownloadTaskRecord> {
        val db = readableDatabase
        val list = ArrayList<DownloadTaskRecord>()
        db.rawQuery(
            "SELECT * FROM $TABLE_TASKS ORDER BY queue_order ASC, created_at ASC",
            null
        ).use { c ->
            while (c.moveToNext()) {
                list.add(cursorToTask(c))
            }
        }
        return list
    }

    @Synchronized
    fun getTask(id: String): DownloadTaskRecord? {
        val db = readableDatabase
        db.rawQuery("SELECT * FROM $TABLE_TASKS WHERE id = ?", arrayOf(id)).use { c ->
            return if (c.moveToFirst()) cursorToTask(c) else null
        }
    }

    @Synchronized
    fun getUnits(taskId: String): List<DownloadUnitRecord> {
        val db = readableDatabase
        val list = ArrayList<DownloadUnitRecord>()
        db.rawQuery(
            "SELECT * FROM $TABLE_UNITS WHERE task_id = ? ORDER BY unit_index ASC",
            arrayOf(taskId)
        ).use { c ->
            while (c.moveToNext()) {
                list.add(cursorToUnit(c))
            }
        }
        return list
    }

    @Synchronized
    fun getPendingUnits(taskId: String): List<DownloadUnitRecord> {
        val db = readableDatabase
        val list = ArrayList<DownloadUnitRecord>()
        db.rawQuery(
            "SELECT * FROM $TABLE_UNITS WHERE task_id = ? AND status != ? ORDER BY unit_index ASC",
            arrayOf(taskId, UnitStatus.DONE.name)
        ).use { c ->
            while (c.moveToNext()) {
                list.add(cursorToUnit(c))
            }
        }
        return list
    }

    @Synchronized
    fun updateUnitOffset(taskId: String, unitIndex: Int, downloadedOffset: Long) {
        val db = writableDatabase
        val cv = ContentValues().apply {
            put("downloaded_offset", downloadedOffset)
        }
        db.update(
            TABLE_UNITS,
            cv,
            "task_id = ? AND unit_index = ?",
            arrayOf(taskId, unitIndex.toString())
        )
    }

    @Synchronized
    fun markUnitDone(taskId: String, unitIndex: Int, downloadedOffset: Long) {
        val db = writableDatabase
        val cv = ContentValues().apply {
            put("status", UnitStatus.DONE.name)
            put("downloaded_offset", downloadedOffset)
        }
        db.update(
            TABLE_UNITS,
            cv,
            "task_id = ? AND unit_index = ?",
            arrayOf(taskId, unitIndex.toString())
        )
    }

    @Synchronized
    fun markUnitFailed(taskId: String, unitIndex: Int, retryCount: Int) {
        val db = writableDatabase
        val cv = ContentValues().apply {
            put("status", UnitStatus.FAILED.name)
            put("retry_count", retryCount)
        }
        db.update(
            TABLE_UNITS,
            cv,
            "task_id = ? AND unit_index = ?",
            arrayOf(taskId, unitIndex.toString())
        )
    }

    @Synchronized
    fun updateTaskStatus(
        id: String,
        status: TaskStatus,
        errorMsg: String? = null,
        outputPath: String? = null
    ) {
        val db = writableDatabase
        val cv = ContentValues().apply {
            put("status", status.name)
            put("error_msg", errorMsg)
            if (outputPath != null) {
                put("output_path", outputPath)
            }
            put("updated_at", System.currentTimeMillis())
        }
        db.update(TABLE_TASKS, cv, "id = ?", arrayOf(id))
    }

    @Synchronized
    fun updateTaskProgress(
        id: String,
        downloadedBytes: Long,
        totalBytes: Long,
        completedUnits: Int,
        totalUnits: Int
    ) {
        val db = writableDatabase
        val cv = ContentValues().apply {
            put("downloaded_bytes", downloadedBytes)
            if (totalBytes > 0L) {
                put("total_bytes", totalBytes)
            }
            put("completed_units", completedUnits)
            put("total_units", totalUnits)
            put("updated_at", System.currentTimeMillis())
        }
        db.update(TABLE_TASKS, cv, "id = ?", arrayOf(id))
    }

    @Synchronized
    fun renameTask(id: String, newName: String, newOutputPath: String? = null) {
        val db = writableDatabase
        val cv = ContentValues().apply {
            put("name", newName)
            if (newOutputPath != null) {
                put("output_path", newOutputPath)
            }
            put("updated_at", System.currentTimeMillis())
        }
        db.update(TABLE_TASKS, cv, "id = ?", arrayOf(id))
    }

    @Synchronized
    fun updateTaskHeaders(id: String, headersJson: String) {
        val cv = ContentValues().apply {
            put("headers_json", headersJson)
            put("updated_at", System.currentTimeMillis())
        }
        writableDatabase.update(TABLE_TASKS, cv, "id = ?", arrayOf(id))
    }

    @Synchronized
    fun deleteTask(id: String) {
        val db = writableDatabase
        db.delete(TABLE_TASKS, "id = ?", arrayOf(id))
    }

    @Synchronized
    fun prioritizeTask(id: String) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            val minOrder = db.rawQuery(
                "SELECT COALESCE(MIN(queue_order), 0) FROM $TABLE_TASKS",
                null
            ).use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }

            val task = getTask(id)
            val cv = ContentValues().apply {
                put("queue_order", minOrder - 1)
                if (task != null && (task.status == TaskStatus.PAUSED || task.status == TaskStatus.FAILED)) {
                    put("status", TaskStatus.QUEUED.name)
                    put("error_msg", null as String?)
                }
                put("updated_at", System.currentTimeMillis())
            }
            db.update(TABLE_TASKS, cv, "id = ?", arrayOf(id))
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    @Synchronized
    fun reorderTasks(orderedIds: List<String>) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            val now = System.currentTimeMillis()
            orderedIds.forEachIndexed { index, taskId ->
                val cv = ContentValues().apply {
                    put("queue_order", index)
                    put("updated_at", now)
                }
                db.update(TABLE_TASKS, cv, "id = ?", arrayOf(taskId))
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    @Synchronized
    fun replaceTaskVariant(
        taskId: String,
        selectedVariantUrl: String,
        qualityLabel: String,
        codecLabel: String,
        totalBytes: Long,
        newUnits: List<DownloadUnitRecord>
    ) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            val cv = ContentValues().apply {
                put("selected_variant_url", selectedVariantUrl)
                put("quality_label", qualityLabel)
                put("codec_label", codecLabel)
                put("status", TaskStatus.QUEUED.name)
                put("total_bytes", totalBytes)
                put("downloaded_bytes", 0L)
                put("total_units", newUnits.size)
                put("completed_units", 0)
                put("error_msg", null as String?)
                put("updated_at", System.currentTimeMillis())
            }
            db.update(TABLE_TASKS, cv, "id = ?", arrayOf(taskId))
            db.delete(TABLE_UNITS, "task_id = ?", arrayOf(taskId))
            for (unit in newUnits) {
                db.insertOrThrow(TABLE_UNITS, null, unitToContentValues(unit))
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    private fun taskToContentValues(t: DownloadTaskRecord): ContentValues = ContentValues().apply {
        put("id", t.id)
        put("name", t.name)
        put("source_url", t.sourceUrl)
        put("source_type", t.sourceType.name)
        put("selected_variant_url", t.selectedVariantUrl)
        put("quality_label", t.qualityLabel)
        put("codec_label", t.codecLabel)
        put("variants_json", t.variantsJson)
        put("target_format", t.targetFormat.name)
        put("headers_json", t.headersJson)
        put("status", t.status.name)
        put("queue_order", t.queueOrder)
        put("total_bytes", t.totalBytes)
        put("downloaded_bytes", t.downloadedBytes)
        put("total_units", t.totalUnits)
        put("completed_units", t.completedUnits)
        put("output_path", t.outputPath)
        put("error_msg", t.errorMsg)
        put("created_at", t.createdAt)
        put("updated_at", t.updatedAt)
    }

    private fun unitToContentValues(u: DownloadUnitRecord): ContentValues = ContentValues().apply {
        put("task_id", u.taskId)
        put("unit_index", u.unitIndex)
        put("url", u.url)
        put("range_start", u.rangeStart)
        put("range_end", u.rangeEnd)
        put("downloaded_offset", u.downloadedOffset)
        put("key_url", u.keyUrl)
        put("key_iv", u.keyIv)
        put("status", u.status.name)
        put("temp_path", u.tempPath)
        put("retry_count", u.retryCount)
    }

    private fun cursorToTask(c: Cursor): DownloadTaskRecord = DownloadTaskRecord(
        id = c.getString(c.getColumnIndexOrThrow("id")),
        name = c.getString(c.getColumnIndexOrThrow("name")),
        sourceUrl = c.getString(c.getColumnIndexOrThrow("source_url")),
        sourceType = SourceType.valueOf(c.getString(c.getColumnIndexOrThrow("source_type"))),
        selectedVariantUrl = c.getString(c.getColumnIndexOrThrow("selected_variant_url")),
        qualityLabel = c.getString(c.getColumnIndexOrThrow("quality_label")),
        codecLabel = c.getString(c.getColumnIndexOrThrow("codec_label")),
        variantsJson = c.getString(c.getColumnIndexOrThrow("variants_json")),
        targetFormat = TargetFormat.valueOf(c.getString(c.getColumnIndexOrThrow("target_format"))),
        headersJson = c.getString(c.getColumnIndexOrThrow("headers_json")),
        status = TaskStatus.valueOf(c.getString(c.getColumnIndexOrThrow("status"))),
        queueOrder = c.getInt(c.getColumnIndexOrThrow("queue_order")),
        totalBytes = c.getLong(c.getColumnIndexOrThrow("total_bytes")),
        downloadedBytes = c.getLong(c.getColumnIndexOrThrow("downloaded_bytes")),
        totalUnits = c.getInt(c.getColumnIndexOrThrow("total_units")),
        completedUnits = c.getInt(c.getColumnIndexOrThrow("completed_units")),
        outputPath = c.getString(c.getColumnIndexOrThrow("output_path")),
        errorMsg = c.getString(c.getColumnIndexOrThrow("error_msg")),
        createdAt = c.getLong(c.getColumnIndexOrThrow("created_at")),
        updatedAt = c.getLong(c.getColumnIndexOrThrow("updated_at"))
    )

    private fun cursorToUnit(c: Cursor): DownloadUnitRecord = DownloadUnitRecord(
        taskId = c.getString(c.getColumnIndexOrThrow("task_id")),
        unitIndex = c.getInt(c.getColumnIndexOrThrow("unit_index")),
        url = c.getString(c.getColumnIndexOrThrow("url")),
        rangeStart = c.getLong(c.getColumnIndexOrThrow("range_start")),
        rangeEnd = c.getLong(c.getColumnIndexOrThrow("range_end")),
        downloadedOffset = c.getLong(c.getColumnIndexOrThrow("downloaded_offset")),
        keyUrl = c.getString(c.getColumnIndexOrThrow("key_url")),
        keyIv = c.getString(c.getColumnIndexOrThrow("key_iv")),
        status = UnitStatus.valueOf(c.getString(c.getColumnIndexOrThrow("status"))),
        tempPath = c.getString(c.getColumnIndexOrThrow("temp_path")),
        retryCount = c.getInt(c.getColumnIndexOrThrow("retry_count"))
    )
}
