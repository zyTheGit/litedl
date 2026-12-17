package com.litedl.app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.os.StatFs
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.litedl.app.engine.DownloadEngine
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val METHOD_CHANNEL = "com.litedl.app/engine"
        private const val EVENT_CHANNEL = "com.litedl.app/engine/events"
        private const val REQ_POST_NOTIFICATIONS = 4001
        private const val REQ_PICK_SAVE_DIR = 4002
        private const val REQ_OPEN_TEXT_DOCUMENT = 4003
        private const val REQ_SAVE_TEXT_DOCUMENT = 4004
        private const val REQ_PICK_SEARCH_ICON = 4005
        private const val MAX_SEARCH_ICON_BYTES = 5 * 1024 * 1024
    }

    private val mainScope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var eventListener: ((List<Map<String, Any?>>) -> Unit)? = null
    private var pendingSaveDirResult: MethodChannel.Result? = null
    private var pendingTextDocumentResult: MethodChannel.Result? = null
    private var pendingTextDocumentContent: String? = null
    private var pendingSearchIconResult: MethodChannel.Result? = null
    private val appLockHelper by lazy { AppLockHelper(this) }
    private val webViewCacheStore by lazy { WebViewCacheStore(cacheDir, filesDir.parentFile) }
    private var updateChannel: UpdateChannel? = null

    /**
     * SAF 目录选择：允许用户选择自定义保存目录并持久化授权。
     * 应用锁接入后基类改为 FlutterFragmentActivity，此处仍沿用
     * startActivityForResult 以保持既有目录选择逻辑不变。
     */
    /**
     * 已保存的目录树 URI 是否仍有持久化写权限。
     * 用户撤销授权、目录被删或存储移除后为 false，调用方据此回退默认目录。
     */
    private fun hasPersistedWriteAccess(uriString: String): Boolean {
        if (uriString.isEmpty()) return false
        val target = runCatching { Uri.parse(uriString) }.getOrNull() ?: return false
        return contentResolver.persistedUriPermissions.any {
            it.isWritePermission && it.uri == target
        }
    }

    private fun launchSaveDirectoryPicker() {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
            )
        }
        mainScope.launch {
            runCatching { startActivityForResult(intent, REQ_PICK_SAVE_DIR) }
                .onFailure { e ->
                    pendingSaveDirResult?.error(
                        "SAF_UNAVAILABLE",
                        e.message ?: "无法打开目录选择器",
                        null
                    )
                    pendingSaveDirResult = null
                }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQ_OPEN_TEXT_DOCUMENT || requestCode == REQ_SAVE_TEXT_DOCUMENT) {
            handleTextDocumentResult(requestCode, resultCode, data)
            return
        }
        if (requestCode == REQ_PICK_SEARCH_ICON) {
            handleSearchEngineIconResult(resultCode, data)
            return
        }
        if (requestCode != REQ_PICK_SAVE_DIR) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val pending = pendingSaveDirResult
        pendingSaveDirResult = null
        val uri = data?.data
        if (resultCode == RESULT_OK && uri != null) {
            runCatching {
                contentResolver.takePersistableUriPermission(
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                )
            }
            pending?.success(uri.toString())
        } else {
            pending?.success(null)
        }
    }

    private fun handleTextDocumentResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?
    ) {
        val pending = pendingTextDocumentResult
        val content = pendingTextDocumentContent
        pendingTextDocumentResult = null
        pendingTextDocumentContent = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null || pending == null) {
            pending?.success(null)
            return
        }
        mainScope.launch {
            runCatching {
                withContext(Dispatchers.IO) {
                    if (requestCode == REQ_OPEN_TEXT_DOCUMENT) {
                        val text = contentResolver.openInputStream(uri)
                            ?.bufferedReader(Charsets.UTF_8)
                            ?.use { it.readText() }
                            ?: throw IllegalStateException("无法读取所选文件")
                        val name = contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                            val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                            if (cursor.moveToFirst() && index >= 0) cursor.getString(index) else ""
                        }.orEmpty()
                        mapOf("name" to name, "content" to text)
                    } else {
                        contentResolver.openOutputStream(uri, "wt")
                            ?.bufferedWriter(Charsets.UTF_8)
                            ?.use { it.write(content.orEmpty()) }
                            ?: throw IllegalStateException("无法写入所选文件")
                        true
                    }
                }
            }.onSuccess { pending.success(it) }
                .onFailure { pending.error("TEXT_DOCUMENT_ERROR", it.message ?: "文件操作失败", null) }
        }
    }

    private fun launchTextDocumentPicker(
        save: Boolean,
        fileName: String?,
        content: String?,
        result: MethodChannel.Result
    ) {
        pendingTextDocumentResult?.error("TEXT_DOCUMENT_SUPERSEDED", "文件操作被新的请求取代", null)
        pendingTextDocumentResult = result
        pendingTextDocumentContent = content
        val requestCode = if (save) REQ_SAVE_TEXT_DOCUMENT else REQ_OPEN_TEXT_DOCUMENT
        val intent = Intent(if (save) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            if (save) {
                type = if (fileName?.endsWith(".json", ignoreCase = true) == true) {
                    "application/json"
                } else {
                    "text/*"
                }
                putExtra(Intent.EXTRA_TITLE, fileName ?: "LiteDL-export.txt")
            } else {
                type = "*/*"
                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/*"))
            }
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        }
        runCatching { startActivityForResult(intent, requestCode) }
            .onFailure {
                pendingTextDocumentResult = null
                pendingTextDocumentContent = null
                result.error("TEXT_DOCUMENT_UNAVAILABLE", it.message ?: "无法打开文件选择器", null)
            }
    }

    private fun launchSearchEngineIconPicker(result: MethodChannel.Result) {
        pendingSearchIconResult?.error("ICON_PICK_SUPERSEDED", "图标选择被新的请求取代", null)
        pendingSearchIconResult = result
        val openDocument = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "image/*"
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val started = runCatching {
            startActivityForResult(openDocument, REQ_PICK_SEARCH_ICON)
        }.isSuccess || runCatching {
            val getContent = Intent(Intent.ACTION_GET_CONTENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/*"
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivityForResult(getContent, REQ_PICK_SEARCH_ICON)
        }.isSuccess
        if (!started) {
            pendingSearchIconResult = null
            result.error("ICON_PICKER_UNAVAILABLE", "无法打开图片选择器", null)
        }
    }

    private fun handleSearchEngineIconResult(resultCode: Int, data: Intent?) {
        val pending = pendingSearchIconResult
        pendingSearchIconResult = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null || pending == null) {
            pending?.success(null)
            return
        }
        mainScope.launch {
            runCatching {
                withContext(Dispatchers.IO) { importSearchEngineIcon(uri) }
            }.onSuccess { pending.success(it) }
                .onFailure { pending.error("ICON_IMPORT_ERROR", it.message ?: "读取图标失败", null) }
        }
    }

    /** 将用户选择的图片复制到应用私有目录并清理旧图标，返回本地绝对路径。 */
    private fun importSearchEngineIcon(uri: Uri): String {
        val mime = contentResolver.getType(uri).orEmpty().lowercase()
        if (mime.isNotEmpty() && !mime.startsWith("image/")) {
            throw IllegalStateException("仅支持图片文件")
        }
        val ext = when {
            mime.contains("png") -> "png"
            mime.contains("webp") -> "webp"
            mime.contains("gif") -> "gif"
            mime.contains("jpeg") || mime.contains("jpg") -> "jpg"
            else -> "img"
        }
        val dir = File(filesDir, "search_engine_icons")
        if (!dir.exists() && !dir.mkdirs()) {
            throw IllegalStateException("无法创建图标目录")
        }
        val outFile = File(dir, "icon_${System.currentTimeMillis()}.$ext")
        val input = contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("无法读取所选图片")
        try {
            input.use { src ->
                outFile.outputStream().use { dst ->
                    val buffer = ByteArray(8 * 1024)
                    var total = 0
                    while (true) {
                        val read = src.read(buffer)
                        if (read < 0) break
                        total += read
                        if (total > MAX_SEARCH_ICON_BYTES) {
                            throw IllegalStateException("图片不能超过 5MB")
                        }
                        dst.write(buffer, 0, read)
                    }
                    if (total == 0) throw IllegalStateException("所选图片为空")
                }
            }
        } catch (e: Exception) {
            outFile.delete()
            throw e
        }
        dir.listFiles()?.forEach { file -> if (file != outFile) file.delete() }
        return outFile.absolutePath
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val engine = DownloadEngine.getInstance(applicationContext)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                handleMethodCall(engine, call, result)
            }

        PlayerControlChannel(this, flutterEngine)
        updateChannel = UpdateChannel(this, flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    if (events == null) return
                    val listener: (List<Map<String, Any?>>) -> Unit = { snapshot ->
                        mainScope.launch {
                            events.success(snapshot)
                        }
                    }
                    eventListener = listener
                    engine.registerListener(listener)
                }

                override fun onCancel(arguments: Any?) {
                    eventListener?.let { engine.unregisterListener(it) }
                    eventListener = null
                }
            })
    }

    override fun onDestroy() {
        eventListener?.let { DownloadEngine.getInstance(applicationContext).unregisterListener(it) }
        eventListener = null
        pendingTextDocumentResult?.error("ACTIVITY_DESTROYED", "文件操作已中断", null)
        pendingTextDocumentResult = null
        pendingTextDocumentContent = null
        pendingSearchIconResult?.error("ACTIVITY_DESTROYED", "图标选择已中断", null)
        pendingSearchIconResult = null
        // 页面销毁时结束未完成的验证回调，避免 Dart Future 永久挂起。
        appLockHelper.settle(false)
        updateChannel?.dispose()
        updateChannel = null
        mainScope.cancel()
        super.onDestroy()
    }

    /** 内置浏览器网页缓存清理后等待 Chromium 异步刷盘，再同步清除残余磁盘文件。 */
    private suspend fun clearBrowserCacheAndWait(): Long {
        var last = webViewCacheStore.measureBytes()
        for (i in 0 until 4) {
            if (last == 0L) return 0L
            delay(100)
            val current = webViewCacheStore.measureBytes()
            if (current == 0L) return 0L
            if (current == last) break
            last = current
        }
        return webViewCacheStore.clearResidualFiles()
    }

    private fun openBatteryOptimizationSettingsFromActivity() {
        val pm = getSystemService(PowerManager::class.java)
        val alreadyIgnoring = pm?.isIgnoringBatteryOptimizations(packageName) == true
        val candidates = buildList {
            if (!alreadyIgnoring) {
                add(
                    Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                        data = Uri.parse("package:$packageName")
                    }
                )
            }
            add(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
            add(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.parse("package:$packageName")
                }
            )
        }
        for (intent in candidates) {
            if (intent.resolveActivity(packageManager) != null) {
                val started = runCatching { startActivity(intent) }.isSuccess
                if (started) return
            }
        }
        throw IllegalStateException("无法打开电池优化设置")
    }

    private fun handleMethodCall(
        engine: DownloadEngine,
        call: MethodCall,
        result: MethodChannel.Result
    ) {
        mainScope.launch {
            if (call.method == "openTextDocument" || call.method == "saveTextDocument") {
                launchTextDocumentPicker(
                    save = call.method == "saveTextDocument",
                    fileName = call.argument<String>("fileName"),
                    content = call.argument<String>("content"),
                    result = result
                )
                return@launch
            }
            if (call.method == "pickSearchEngineIcon") {
                launchSearchEngineIconPicker(result)
                return@launch
            }
            // SAF 目录选择需等待用户操作，单独处理（完成后回调 result）
            if (call.method == "pickSaveDirectory") {
                // 防重入：先结清上一个未完成回调，避免其 Dart Future 永久挂起。
                pendingSaveDirResult?.let { previous ->
                    runCatching {
                        previous.error("SAF_SUPERSEDED", "目录选择被新的请求取代", null)
                    }
                }
                pendingSaveDirResult = result
                launchSaveDirectoryPicker()
                return@launch
            }
            if (call.method == "authenticateAppLock") {
                // 系统验证弹层为异步 UI，需在设置 pending 后直接返回。
                appLockHelper.authenticate(result)
                return@launch
            }
            if (call.method == "setSecureScreen") {
                val enabled = call.argument<Boolean>("enabled") ?: false
                appLockHelper.setSecureScreen(enabled)
                result.success(null)
                return@launch
            }
            if (call.method == "openBatteryOptimizationSettings") {
                runCatching { openBatteryOptimizationSettingsFromActivity() }
                    .onSuccess { result.success(null) }
                    .onFailure { e ->
                        result.error("BATTERY_SETTINGS_UNAVAILABLE", e.message ?: "无法打开电池优化设置", null)
                    }
                return@launch
            }
            try {
                val response: Any? = withContext(Dispatchers.IO) {
                    when (call.method) {
                        "hasSaveDirAccess" -> {
                            hasPersistedWriteAccess(
                                call.argument<String>("saveDirUri").orEmpty()
                            )
                        }
                        "probeUrl" -> {
                            val url = call.argument<String>("url").orEmpty()
                            val headers = extractHeaders(call.argument("headers"))
                            engine.probeUrl(url, headers).toMap()
                        }
                        "probeSniffSummary" -> {
                            val url = call.argument<String>("url").orEmpty()
                            val headers = extractHeaders(call.argument("headers"))
                            engine.probeSniffSummary(url, headers).toMap()
                        }
                        "createTask" -> {
                            requestNotificationPermissionIfNeeded()
                            @Suppress("UNCHECKED_CAST")
                            val payload = (call.arguments as? Map<String, Any?>).orEmpty()
                            engine.createTask(payload)
                        }
                        "pauseTask" -> {
                            val id = call.argument<String>("id").orEmpty()
                            engine.pauseTask(id)
                            null
                        }
                        "resumeTask" -> {
                            requestNotificationPermissionIfNeeded()
                            val id = call.argument<String>("id").orEmpty()
                            engine.resumeTask(id)
                            null
                        }
                        "pauseAllTasks" -> {
                            engine.pauseAllActive()
                            null
                        }
                        "resumeAllTasks" -> {
                            requestNotificationPermissionIfNeeded()
                            engine.resumeAllPaused()
                            null
                        }
                        "retryTask" -> {
                            requestNotificationPermissionIfNeeded()
                            val id = call.argument<String>("id").orEmpty()
                            engine.retryTask(id)
                            null
                        }
                        "prioritizeTask" -> {
                            requestNotificationPermissionIfNeeded()
                            val id = call.argument<String>("id").orEmpty()
                            engine.prioritizeTask(id)
                            null
                        }
                        "reorderTasks" -> {
                            val ids = call.argument<List<String>>("orderedIds").orEmpty()
                            engine.reorderTasks(ids)
                            null
                        }
                        "deleteTask" -> {
                            val id = call.argument<String>("id").orEmpty()
                            val deleteLocal = call.argument<Boolean>("deleteLocalFile") ?: false
                            engine.deleteTask(id, deleteLocal)
                            null
                        }
                        "renameTask" -> {
                            val id = call.argument<String>("id").orEmpty()
                            val newName = call.argument<String>("newName").orEmpty()
                            engine.renameTask(id, newName)
                            null
                        }
                        "switchQuality" -> {
                            val id = call.argument<String>("id").orEmpty()
                            val variantUrl = call.argument<String>("variantUrl").orEmpty()
                            val selectedAudioUrl = call.argument<String>("selectedAudioUrl")
                            engine.switchQuality(id, variantUrl, selectedAudioUrl)
                            null
                        }
                        "listTasks" -> engine.listTasks()
                        "updateConfig" -> {
                            engine.updateConfig(
                                maxThreads = call.argument<Int>("maxThreads") ?: 8,
                                maxConcurrentTasks = call.argument<Int>("maxConcurrentTasks") ?: 2,
                                maxBytesPerSec = (call.argument<Number>("maxBytesPerSec"))?.toLong() ?: 0L,
                                wifiOnly = call.argument<Boolean>("wifiOnly") ?: true,
                                preferH265 = call.argument<Boolean>("preferH265") ?: true,
                                completionVibration = call.argument<Boolean>("completionVibration") ?: true,
                                completionSound = call.argument<Boolean>("completionSound") ?: true,
                                saveDirUri = call.argument<String>("saveDirUri"),
                                proxyMode = call.argument<String>("proxyMode") ?: "NONE",
                                proxyHost = call.argument<String>("proxyHost") ?: "",
                                proxyPort = call.argument<Int>("proxyPort") ?: 0
                            )
                            null
                        }
                        "checkPermissionsAndBattery" -> engine.checkPermissionsAndBattery()
                        "openExternalPlayer" -> {
                            val path = call.argument<String>("outputPath").orEmpty()
                            engine.openExternalPlayer(path)
                            null
                        }
                        "shareFile" -> {
                            val path = call.argument<String>("outputPath").orEmpty()
                            engine.shareFile(path)
                            null
                        }
                        "checkFilesExist" -> {
                            val paths = call.argument<List<String>>("paths").orEmpty()
                            paths.associateWith { pathExists(it) }
                        }
                        "getBrowserCacheSize" -> webViewCacheStore.measureBytes()
                        "clearBrowserCache" -> clearBrowserCacheAndWait()
                        "getAvailableStorageBytes" -> StatFs(cacheDir.absolutePath).availableBytes
                        "getAppLockCapability" -> appLockHelper.capability()
                        else -> throw NotImplementedError("Unsupported method: ${call.method}")
                    }
                }
                result.success(response)
            } catch (e: NotImplementedError) {
                result.notImplemented()
            } catch (e: Exception) {
                result.error("ENGINE_ERROR", e.message ?: "操作失败", null)
            }
        }
    }

    /**
     * 已完成任务的输出文件是否仍存在。
     * content:// 走 ContentResolver 查询计数（MediaStore / SAF 文档），普通路径用 File.isFile。
     * 查询异常按不存在处理，交给上层标记「文件已丢失」。
     */
    private fun pathExists(path: String): Boolean {
        if (path.isEmpty()) return false
        return runCatching {
            if (path.startsWith("content://")) {
                contentResolver.query(Uri.parse(path), null, null, null, null)
                    ?.use { it.count > 0 } ?: false
            } else {
                File(path).isFile
            }
        }.getOrDefault(false)
    }

    private fun extractHeaders(raw: Map<*, *>?): Map<String, String> {
        if (raw == null) return emptyMap()
        val out = LinkedHashMap<String, String>()
        for ((k, v) in raw) {
            val ks = k?.toString()?.trim()
            val vs = v?.toString()?.trim()
            if (!ks.isNullOrEmpty() && !vs.isNullOrEmpty()) {
                out[ks] = vs
            }
        }
        return out
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                mainScope.launch {
                    ActivityCompat.requestPermissions(
                        this@MainActivity,
                        arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                        REQ_POST_NOTIFICATIONS
                    )
                }
            }
        }
    }
}
