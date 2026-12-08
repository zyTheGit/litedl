package com.litedl.app.engine

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.litedl.app.MainActivity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

class DownloadService : Service() {

    companion object {
        private const val CHANNEL_ID = "litedl_downloads"
        private const val NOTIFICATION_ID = 1001
        private const val ACTION_SYNC = "com.litedl.app.action.SYNC"
        private const val ACTION_PAUSE_ALL = "com.litedl.app.action.PAUSE_ALL"
        private const val ACTION_RESUME_ALL = "com.litedl.app.action.RESUME_ALL"
        private const val THROTTLE_MS = 500L

        @Volatile
        private var isRunning = false

        fun startOrUpdate(context: Context) {
            val intent = Intent(context, DownloadService::class.java).apply {
                action = ACTION_SYNC
            }
            runCatching {
                if (isRunning) {
                    context.startService(intent)
                } else {
                    ContextCompat.startForegroundService(context, intent)
                }
            }.onFailure {
                if (isRunning) {
                    isRunning = false
                    runCatching { ContextCompat.startForegroundService(context, intent) }
                }
            }
        }

        fun stop(context: Context) {
            if (!isRunning) return
            runCatching { context.stopService(Intent(context, DownloadService::class.java)) }
        }
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var lastNotifyMs = 0L
    private var inForeground = false
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        ensureNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val engine = DownloadEngine.getInstance(applicationContext)
        when (intent?.action) {
            ACTION_PAUSE_ALL -> {
                scope.launch {
                    engine.pauseAllActive()
                    stopForegroundAndSelf()
                }
                return START_NOT_STICKY
            }
            ACTION_RESUME_ALL -> {
                scope.launch {
                    engine.resumeAllPaused()
                    updateNotification(engine, force = true)
                }
                return START_STICKY
            }
        }

        val summary = engine.getForegroundSummary()
        if (summary == null) {
            stopForegroundAndSelf()
            return START_NOT_STICKY
        }

        updateNotification(engine, force = !inForeground)
        return START_STICKY
    }

    override fun onDestroy() {
        isRunning = false
        inForeground = false
        releaseWakeLock()
        scope.cancel()
        super.onDestroy()
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        val engine = DownloadEngine.getInstance(applicationContext)
        scope.launch {
            engine.pauseAllActive()
            stopForegroundAndSelf()
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun updateNotification(engine: DownloadEngine, force: Boolean) {
        val now = System.currentTimeMillis()
        if (!force && now - lastNotifyMs < THROTTLE_MS) return
        lastNotifyMs = now

        val summary = engine.getForegroundSummary()
        if (summary == null) {
            stopForegroundAndSelf()
            return
        }

        val notification = buildNotification(summary)
        acquireWakeLock()
        if (!inForeground) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            inForeground = true
        } else {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIFICATION_ID, notification)
        }
    }

    private fun stopForegroundAndSelf() {
        isRunning = false
        inForeground = false
        releaseWakeLock()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    private fun buildNotification(summary: ForegroundSummary): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPending = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val pauseIntent = Intent(this, DownloadService::class.java).apply {
            action = ACTION_PAUSE_ALL
        }
        val pausePending = PendingIntent.getService(
            this,
            1,
            pauseIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val resumeIntent = Intent(this, DownloadService::class.java).apply {
            action = ACTION_RESUME_ALL
        }
        val resumePending = PendingIntent.getService(
            this,
            2,
            resumeIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val speedText = formatSpeed(summary.totalSpeedBytesPerSec)
        val statusText = if (summary.isMerging) {
            "正在无损导出..."
        } else if (summary.activeCount > 1) {
            "${summary.activeCount} 个任务进行中 · ${summary.progressPercent}% · $speedText"
        } else {
            "${summary.progressPercent}% · $speedText"
        }

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(summary.title)
            .setContentText(statusText)
            .setProgress(100, summary.progressPercent, summary.isMerging)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(contentPending)
            .addAction(0, "暂停全部", pausePending)
            .addAction(0, "继续", resumePending)
            .build()
    }

    private fun acquireWakeLock() {
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
        val lock = wakeLock ?: pm.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "LiteDL:DownloadWakeLock"
        ).apply {
            setReferenceCounted(false)
            wakeLock = this
        }
        if (!lock.isHeld) {
            runCatching { lock.acquire(10 * 60 * 1000L) }
        }
    }

    private fun releaseWakeLock() {
        val lock = wakeLock ?: return
        if (lock.isHeld) {
            runCatching { lock.release() }
        }
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channel = NotificationChannel(
                CHANNEL_ID,
                "LiteDL 下载进度",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "展示后台视频下载进度与快捷控制"
                setShowBadge(false)
            }
            nm.createNotificationChannel(channel)
        }
    }

    private fun formatSpeed(bytesPerSec: Long): String {
        return when {
            bytesPerSec >= 1024L * 1024L -> String.format("%.1f MB/s", bytesPerSec / (1024.0 * 1024.0))
            bytesPerSec >= 1024L -> String.format("%.0f KB/s", bytesPerSec / 1024.0)
            else -> "$bytesPerSec B/s"
        }
    }
}
