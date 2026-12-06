package com.litedl.app.engine

import android.database.sqlite.SQLiteDatabase

/**
 * `TaskDatabase` 表结构与幂等升级脚本（DB v1 → v2）。
 */
internal object TaskDatabaseSchema {
    const val DB_NAME = "litedl.db"
    const val DB_VERSION = 2
    const val TABLE_TASKS = "download_tasks"
    const val TABLE_UNITS = "download_units"

    fun createAll(db: SQLiteDatabase) {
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
                updated_at INTEGER NOT NULL,
                selected_audio_url TEXT NOT NULL DEFAULT '',
                audio_label TEXT NOT NULL DEFAULT ''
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
                track_type TEXT NOT NULL DEFAULT 'VIDEO',
                PRIMARY KEY (task_id, unit_index),
                FOREIGN KEY (task_id) REFERENCES $TABLE_TASKS(id) ON DELETE CASCADE
            )
            """.trimIndent()
        )
        db.execSQL("CREATE INDEX idx_tasks_queue ON $TABLE_TASKS(queue_order, created_at)")
        db.execSQL("CREATE INDEX idx_units_status ON $TABLE_UNITS(task_id, status)")
    }

    fun upgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        if (oldVersion < 2 && newVersion >= 2) {
            addColumnIfMissing(
                db,
                TABLE_TASKS,
                "selected_audio_url",
                "TEXT NOT NULL DEFAULT ''"
            )
            addColumnIfMissing(
                db,
                TABLE_TASKS,
                "audio_label",
                "TEXT NOT NULL DEFAULT ''"
            )
            addColumnIfMissing(
                db,
                TABLE_UNITS,
                "track_type",
                "TEXT NOT NULL DEFAULT 'VIDEO'"
            )
        }
    }

    private fun addColumnIfMissing(
        db: SQLiteDatabase,
        table: String,
        column: String,
        definition: String
    ) {
        if (hasColumn(db, table, column)) return
        db.execSQL("ALTER TABLE $table ADD COLUMN $column $definition")
    }

    private fun hasColumn(db: SQLiteDatabase, table: String, column: String): Boolean {
        db.rawQuery("PRAGMA table_info($table)", null).use { cursor ->
            val nameIdx = cursor.getColumnIndex("name")
            while (cursor.moveToNext()) {
                if (nameIdx >= 0 && cursor.getString(nameIdx).equals(column, ignoreCase = true)) {
                    return true
                }
            }
        }
        return false
    }
}
