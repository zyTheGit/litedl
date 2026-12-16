package com.litedl.app.engine

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.os.Build
import androidx.core.app.NotificationCompat
import com.litedl.app.MainActivity

/** Posts a separate completion alert so it remains available after the foreground service stops. */
internal object DownloadCompletionNotifier {
    private const val REQUEST_CODE_OPEN_APP = 101

    fun notify(context: Context, taskName: String, config: EngineConfig) {
        runCatching {
            val channelId = "litedl_complete_${if (config.completionSound) 1 else 0}_${if (config.completionVibration) 1 else 0}"
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel = NotificationChannel(
                    channelId,
                    "下载完成提醒",
                    NotificationManager.IMPORTANCE_DEFAULT
                ).apply {
                    description = "LiteDL 下载任务完成时的提示"
                    setSound(
                        if (config.completionSound) android.provider.Settings.System.DEFAULT_NOTIFICATION_URI else null,
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    enableVibration(config.completionVibration)
                    vibrationPattern = if (config.completionVibration) longArrayOf(0, 180, 90, 180) else null
                }
                manager.createNotificationChannel(channel)
            }

            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val contentPending = PendingIntent.getActivity(
                context,
                REQUEST_CODE_OPEN_APP,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val notification = NotificationCompat.Builder(context, channelId)
                .setSmallIcon(android.R.drawable.stat_sys_download_done)
                .setContentTitle("下载完成")
                .setContentText(taskName)
                .setContentIntent(contentPending)
                .setAutoCancel(true)
                .setOnlyAlertOnce(true)
                .apply {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                        setSound(if (config.completionSound) android.provider.Settings.System.DEFAULT_NOTIFICATION_URI else null)
                        setVibrate(if (config.completionVibration) longArrayOf(0, 180, 90, 180) else longArrayOf(0))
                    }
                }
                .build()
            manager.notify((System.currentTimeMillis() and 0x7fffffff).toInt(), notification)
        }
    }
}
