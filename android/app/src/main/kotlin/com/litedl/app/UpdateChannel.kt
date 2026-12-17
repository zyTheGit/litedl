package com.litedl.app

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.security.MessageDigest

/**
 * 应用更新桥：版本信息、设备 ABI、缓存目录、安装权限、SHA-256 校验、调起系统安装器与更新通知。
 *
 * 安全边界：安装只会在用户于界面点击「升级 / 安装」后由 Dart 侧调用触发，
 * 最终仍由系统安装器展示确认页；本类不尝试静默安装，也不绕过安装权限。
 */
class UpdateChannel(
    private val activity: MainActivity,
    flutterEngine: FlutterEngine
) {
    companion object {
        private const val CHANNEL = "com.litedl.app/updates"
        private const val UPDATE_NOTIFICATION_CHANNEL_ID = "litedl_app_update"
        private const val UPDATE_NOTIFICATION_ID = 0x1D1
        private const val REQ_NOTIFICATION = 4006
        private const val APK_MIME = "application/vnd.android.package-archive"
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    @Suppress("unused")
    private val channel =
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).apply {
            setMethodCallHandler { call, result -> handle(call, result) }
        }

    fun dispose() {
        scope.cancel()
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "getCurrentVersion" -> result.success(currentVersion())
                "getSupportedAbis" -> result.success(Build.SUPPORTED_ABIS.toList())
                "getUpdateCacheDir" -> result.success(updateDir().absolutePath)
                "hasInstallPermission" -> result.success(canInstall())
                "openUnknownSourcesSettings" -> {
                    openUnknownSourcesSettings()
                    result.success(null)
                }
                "installApk" -> result.success(installApk(call.argument<String>("path").orEmpty()))
                "notifyUpdateAvailable" -> {
                    notifyUpdate(
                        versionName = call.argument<String>("versionName").orEmpty(),
                        text = call.argument<String>("text").orEmpty()
                    )
                    result.success(null)
                }
                "verifySha256" -> verifySha256Async(
                    path = call.argument<String>("path").orEmpty(),
                    expected = call.argument<String>("sha256").orEmpty(),
                    result = result
                )
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("UPDATE_ERROR", e.message ?: "更新操作失败", null)
        }
    }

    private fun currentVersion(): Map<String, Any> {
        val info = activity.packageManager.getPackageInfo(activity.packageName, 0)
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }
        return mapOf(
            "versionName" to (info.versionName ?: ""),
            "versionCode" to code.toInt()
        )
    }

    private fun updateDir(): File =
        File(activity.cacheDir, "updates").apply { if (!exists()) mkdirs() }

    private fun canInstall(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            activity.packageManager.canRequestPackageInstalls()
        } else {
            true
        }

    private fun openUnknownSourcesSettings() {
        val packageUri = Uri.parse("package:${activity.packageName}")
        val candidates = buildList {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                add(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, packageUri))
            }
            add(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, packageUri))
        }
        for (intent in candidates) {
            if (intent.resolveActivity(activity.packageManager) == null) continue
            if (runCatching { activity.startActivity(intent) }.isSuccess) return
        }
        throw IllegalStateException("无法打开安装未知来源应用设置")
    }

    private fun installApk(path: String): String {
        if (!canInstall()) return "NEED_PERMISSION"
        val file = File(path)
        if (!file.isFile) throw IllegalStateException("安装包不存在，请重新下载")
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.fileprovider", file)
        val viewIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, APK_MIME)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        if (startInstaller(viewIntent)) return "STARTED"
        // 兼容旧系统安装器：ACTION_INSTALL_PACKAGE 在新 SDK 标记废弃但仍可用作回退。
        @Suppress("DEPRECATION")
        val legacyIntent = Intent(Intent.ACTION_INSTALL_PACKAGE).apply {
            data = uri
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        if (startInstaller(legacyIntent)) return "STARTED"
        throw IllegalStateException("未找到可用的系统安装器")
    }

    private fun startInstaller(intent: Intent): Boolean =
        runCatching { activity.startActivity(intent) }.isSuccess

    private fun verifySha256Async(
        path: String,
        expected: String,
        result: MethodChannel.Result
    ) {
        scope.launch {
            val matched = withContext(Dispatchers.IO) {
                runCatching { ApkChecksum.matches(File(path), expected) }.getOrDefault(false)
            }
            result.success(matched)
        }
    }

    private fun notifyUpdate(versionName: String, text: String) {
        requestNotificationPermissionIfNeeded()
        val manager = activity.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        ensureNotificationChannel(manager)
        val openIntent = Intent(activity, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPending = PendingIntent.getActivity(
            activity,
            UPDATE_NOTIFICATION_ID,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val title = if (versionName.isBlank()) "发现新版本" else "发现新版本 v$versionName"
        val body = text.ifBlank { "点击查看更新内容并升级" }
        val notification = NotificationCompat.Builder(activity, UPDATE_NOTIFICATION_CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setContentIntent(contentPending)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .build()
        runCatching { manager.notify(UPDATE_NOTIFICATION_ID, notification) }
    }

    private fun ensureNotificationChannel(manager: NotificationManager) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        if (manager.getNotificationChannel(UPDATE_NOTIFICATION_CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            UPDATE_NOTIFICATION_CHANNEL_ID,
            "应用更新提醒",
            NotificationManager.IMPORTANCE_DEFAULT
        ).apply {
            description = "发现 LiteDL 新版本时的提醒"
        }
        manager.createNotificationChannel(channel)
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        val granted = ContextCompat.checkSelfPermission(
            activity,
            Manifest.permission.POST_NOTIFICATIONS
        ) == PackageManager.PERMISSION_GRANTED
        if (!granted) {
            scope.launch {
                ActivityCompat.requestPermissions(
                    activity,
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    REQ_NOTIFICATION
                )
            }
        }
    }
}

/** 安装包完整性校验（纯 JVM，可单测）。 */
internal object ApkChecksum {
    fun sha256Hex(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    fun matches(file: File, expectedSha256: String): Boolean {
        val expected = expectedSha256.trim()
        if (expected.isEmpty() || !file.isFile) return false
        return sha256Hex(file).equals(expected, ignoreCase = true)
    }
}
