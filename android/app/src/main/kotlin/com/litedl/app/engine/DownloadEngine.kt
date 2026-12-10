package com.litedl.app.engine

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.litedl.app.muxer.LosslessRemuxer
import com.litedl.app.muxer.RemuxOutcome
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import okhttp3.ConnectionPool
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.net.ProxySelector
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong

class DownloadEngine private constructor(private val appContext: Context) {

    companion object {
        @Volatile
        private var instance: DownloadEngine? = null

        fun getInstance(context: Context): DownloadEngine {
            return instance ?: synchronized(this) {
                instance ?: DownloadEngine(context.applicationContext).also { instance = it }
            }
        }

        private const val PREFS_NAME = "litedl_engine_prefs"
        private const val KEY_MAX_THREADS = "max_threads"
        private const val KEY_MAX_CONCURRENT = "max_concurrent_tasks"
        private const val KEY_MAX_BYTES_PER_SEC = "max_bytes_per_sec"
        private const val KEY_WIFI_ONLY = "wifi_only"
        private const val KEY_PREFER_H265 = "prefer_h265"
        private const val KEY_COMPLETION_VIBRATION = "completion_vibration"
        private const val KEY_COMPLETION_SOUND = "completion_sound"
        private const val KEY_SAVE_DIR_URI = "save_dir_uri"
        private const val KEY_PROXY_MODE = "proxy_mode"
        private const val KEY_PROXY_HOST = "proxy_host"
        private const val KEY_PROXY_PORT = "proxy_port"
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val proxySelector = DynamicProxySelector(ProxySelector.getDefault())

    val httpClient: OkHttpClient = OkHttpClient.Builder()
        .connectionPool(ConnectionPool(32, 5, TimeUnit.MINUTES))
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .followRedirects(false)
        .followSslRedirects(false)
        .addInterceptor(SafeRedirectInterceptor(hasProxy = {
            config.proxyMode != "NONE" && config.proxyHost.isNotBlank() && config.proxyPort > 0
        }))
        .proxySelector(proxySelector)
        .build()

    val db = TaskDatabase(appContext)
    val prober = SourceProber(httpClient)
    val rateLimiter = GlobalTokenBucket()
    val remuxer = LosslessRemuxer(appContext).apply {
        setSaveDirResolver { config.saveDirUri }
    }
    private val worker = UnitWorker(httpClient, rateLimiter)
    private val unitBuilder = HlsUnitBuilder(prober, httpClient)

    private var config: EngineConfig = loadConfig().also {
        rateLimiter.updateLimit(it.maxBytesPerSec)
        applyProxyConfig(it)
        ProxySelector.setDefault(proxySelector)
    }
    private val permitPool = DynamicPermitPool(config.maxThreads)
    @Suppress("unused")
    private val networkWatcher = NetworkChangeWatcher(appContext) {
        httpClient.connectionPool.evictAll()
        scope.launch { schedule() }
    }

    private val activeJobs = ConcurrentHashMap<String, Job>()
    private val liveBytesAccum = ConcurrentHashMap<String, AtomicLong>()
    private val liveTaskSpeeds = ConcurrentHashMap<String, Long>()
    private val speedEstimator = SpeedEstimator()
    private val listeners = ConcurrentHashMap.newKeySet<(List<Map<String, Any?>>) -> Unit>()
    private val scheduleMutex = Mutex()

    @Volatile
    private var snapshotJob: Job? = null

    init {
        // Recover tasks left DOWNLOADING/MERGING from unexpected process death cleanly.
        scope.launch {
            val tasks = db.listTasks()
            TempDirCleaner.pruneOrphanDirs(
                File(appContext.cacheDir, "litedl_temp"),
                tasks.map { it.id }.toSet()
            )
            var recovered = false
            for (task in tasks) {
                if (task.status == TaskStatus.DOWNLOADING) {
                    db.updateTaskStatus(task.id, TaskStatus.QUEUED)
                    recovered = true
                } else if (task.status == TaskStatus.MERGING) {
                    db.updateTaskStatus(task.id, TaskStatus.FAILED, errorMsg = "上次导出意外中断，请点击重试")
                }
            }
            if (recovered) {
                schedule()
            }
        }
    }

    fun registerListener(listener: (List<Map<String, Any?>>) -> Unit) {
        listeners.add(listener)
        ensureSnapshotLoop()
        listener(buildSnapshotMaps())
    }

    fun unregisterListener(listener: (List<Map<String, Any?>>) -> Unit) {
        listeners.remove(listener)
    }

    fun getConfig(): EngineConfig = config

    fun updateConfig(
        maxThreads: Int,
        maxConcurrentTasks: Int,
        maxBytesPerSec: Long,
        wifiOnly: Boolean,
        preferH265: Boolean,
        completionVibration: Boolean = config.completionVibration,
        completionSound: Boolean = config.completionSound,
        saveDirUri: String?,
        proxyMode: String = config.proxyMode,
        proxyHost: String = config.proxyHost,
        proxyPort: Int = config.proxyPort
    ) {
        val next = EngineConfig(
            maxThreads = maxThreads,
            maxConcurrentTasks = maxConcurrentTasks,
            maxBytesPerSec = maxBytesPerSec,
            wifiOnly = wifiOnly,
            preferH265 = preferH265,
            completionVibration = completionVibration,
            completionSound = completionSound,
            saveDirUri = saveDirUri,
            proxyMode = proxyMode,
            proxyHost = proxyHost,
            proxyPort = proxyPort
        ).clamped()
        val proxyChanged = next.proxyMode != config.proxyMode ||
            next.proxyHost != config.proxyHost ||
            next.proxyPort != config.proxyPort
        config = next
        saveConfig(next)

        rateLimiter.updateLimit(next.maxBytesPerSec)
        permitPool.updateLimit(next.maxThreads)
        if (proxyChanged) {
            applyProxyConfig(next)
            httpClient.connectionPool.evictAll()
        }
        scope.launch { schedule() }
    }

    fun probeUrl(url: String, headers: Map<String, String>): ProbeResult =
        prober.probeUrl(url, headers, config.preferH265)

    fun probeSniffSummary(url: String, headers: Map<String, String>): SniffSummary =
        prober.probeSniffSummary(url, headers, config.preferH265)

    fun listTasks(): List<Map<String, Any?>> = buildSnapshotMaps()

    suspend fun createTask(payload: Map<String, Any?>): Map<String, Any?> {
        val url = (payload["sourceUrl"] as? String)?.trim().orEmpty()
        require(url.isNotEmpty()) { "视频链接不能为空" }

        @Suppress("UNCHECKED_CAST")
        val rawHeaders = (payload["headers"] as? Map<String, Any?>).orEmpty()
        val headers = rawHeaders.entries
            .mapNotNull { (k, v) ->
                val sv = v?.toString()?.trim()
                if (k.isNotBlank() && !sv.isNullOrBlank()) k to sv else null
            }
            .toMap()

        val probe = prober.probeUrl(url, headers, config.preferH265)
        if (probe.isDrm) {
            throw IllegalStateException("暂不支持 DRM 受保护视频")
        }
        if (probe.isLive) {
            throw IllegalStateException("暂不支持无限直播流下载")
        }

        val selectedVariantUrl = (payload["selectedVariantUrl"] as? String)?.takeIf { it.isNotBlank() }
            ?: probe.variants.firstOrNull()?.url
            ?: probe.sourceUrl

        val selectedVariant = probe.variants.firstOrNull { it.url == selectedVariantUrl }
            ?: probe.variants.firstOrNull()

        val name = (payload["name"] as? String)?.trim()?.takeIf { it.isNotBlank() }
            ?: probe.suggestedName

        val formatStr = (payload["targetFormat"] as? String)?.uppercase() ?: TargetFormat.MP4.name
        val targetFormat = runCatching { TargetFormat.valueOf(formatStr) }.getOrDefault(TargetFormat.MP4)
        if (probe.sourceType != SourceType.M3U8 && targetFormat == TargetFormat.TS) {
            throw IllegalArgumentException("直链视频不支持 TS 输出格式")
        }

        val audioTrack = if (probe.sourceType == SourceType.M3U8) {
            HlsAudioParser.resolveAudioTrack(selectedVariant, payload["selectedAudioUrl"] as? String)
        } else {
            null
        }
        val selectedAudioUrl = audioTrack?.url.orEmpty()
        val audioLabel = audioTrack?.displayLabel.orEmpty()
        if (selectedAudioUrl.isNotEmpty() && targetFormat == TargetFormat.TS) {
            throw IllegalArgumentException("音画分离流不支持 TS 输出格式，请选择 MP4 或 MKV")
        }

        val taskId = UUID.randomUUID().toString()
        val tempDir = taskTempDir(taskId).apply { mkdirs() }
        val units = unitBuilder.buildUnits(
            taskId = taskId,
            sourceType = probe.sourceType,
            selectedVariantUrl = selectedVariantUrl,
            selectedAudioUrl = selectedAudioUrl,
            totalBytes = probe.totalBytes,
            supportsRange = probe.supportsRange,
            headers = headers,
            tempDir = tempDir
        )

        val now = System.currentTimeMillis()
        val task = DownloadTaskRecord(
            id = taskId,
            name = name,
            sourceUrl = probe.sourceUrl,
            sourceType = probe.sourceType,
            selectedVariantUrl = selectedVariantUrl,
            qualityLabel = selectedVariant?.qualityLabel ?: "原画",
            codecLabel = selectedVariant?.codecLabel ?: "UNKNOWN",
            variantsJson = VideoVariant.listToJsonString(probe.variants),
            targetFormat = targetFormat,
            headersJson = JsonHeaders.toJsonString(headers),
            status = TaskStatus.QUEUED,
            queueOrder = db.nextQueueOrder(),
            totalBytes = if (probe.sourceType == SourceType.M3U8) selectedVariant?.estimatedBytes ?: 0L else probe.totalBytes,
            downloadedBytes = 0L,
            totalUnits = units.size,
            completedUnits = 0,
            outputPath = null,
            errorMsg = null,
            createdAt = now,
            updatedAt = now,
            selectedAudioUrl = selectedAudioUrl,
            audioLabel = audioLabel
        )

        db.insertTaskWithUnits(task, units)
        schedule()
        emitSnapshotNow(); return (db.getTask(taskId) ?: task).toMap()
    }

    suspend fun pauseTask(id: String) {
        activeJobs.remove(id)?.cancel()
        liveTaskSpeeds.remove(id); speedEstimator.remove(id)
        db.updateTaskStatus(id, TaskStatus.PAUSED)
        schedule()
        emitSnapshotNow()
    }

    suspend fun pauseAllActive() {
        val tasks = db.listTasks()
        for (task in tasks) {
            if (task.status == TaskStatus.DOWNLOADING || task.status == TaskStatus.QUEUED) {
                activeJobs.remove(task.id)?.cancel()
                liveTaskSpeeds.remove(task.id); speedEstimator.remove(task.id)
                db.updateTaskStatus(task.id, TaskStatus.PAUSED)
            }
        }
        syncForegroundService()
        emitSnapshotNow()
    }

    suspend fun resumeAllPaused() {
        val tasks = db.listTasks()
        for (task in tasks) {
            if (task.status == TaskStatus.PAUSED) {
                db.updateTaskStatus(task.id, TaskStatus.QUEUED)
            }
        }
        schedule()
        emitSnapshotNow()
    }

    suspend fun resumeTask(id: String) {
        val task = db.getTask(id) ?: return
        if (task.status == TaskStatus.PAUSED || task.status == TaskStatus.FAILED) {
            db.updateTaskStatus(id, TaskStatus.QUEUED, errorMsg = null)
            schedule(); emitSnapshotNow()
        }
    }

    suspend fun retryTask(id: String) {
        val task = db.getTask(id) ?: return
        if (task.status == TaskStatus.FAILED || task.status == TaskStatus.PAUSED) {
            db.updateTaskStatus(id, TaskStatus.QUEUED, errorMsg = null)
            schedule(); emitSnapshotNow()
        }
    }

    suspend fun prioritizeTask(id: String) {
        db.prioritizeTask(id); schedule(); emitSnapshotNow()
    }

    suspend fun reorderTasks(orderedIds: List<String>) {
        db.reorderTasks(orderedIds); schedule(); emitSnapshotNow()
    }

    suspend fun deleteTask(id: String, deleteLocalFile: Boolean) {
        val task = db.getTask(id)
        activeJobs.remove(id)?.cancel()
        liveTaskSpeeds.remove(id); speedEstimator.remove(id)
        liveBytesAccum.remove(id)
        worker.clearTaskKeys(id)
        db.deleteTask(id)
        taskTempDir(id).deleteRecursively()

        if (deleteLocalFile && task?.outputPath != null) {
            runCatching {
                val path = task.outputPath
                if (path.startsWith("content://")) {
                    appContext.contentResolver.delete(Uri.parse(path), null, null)
                } else {
                    File(path).delete()
                }
            }
        }
        schedule()
        emitSnapshotNow()
    }

    fun renameTask(id: String, newName: String) {
        val cleaned = newName.trim()
        if (cleaned.isEmpty()) return
        val task = db.getTask(id)
        val newOutputPath = if (task?.status == TaskStatus.COMPLETED && !task.outputPath.isNullOrBlank()) {
            PhysicalFileRenamer.renameOutput(appContext, task.outputPath, cleaned)
        } else {
            null
        }
        db.renameTask(id, cleaned, newOutputPath)
        emitSnapshotNow()
    }

    suspend fun switchQuality(
        id: String,
        variantUrl: String,
        selectedAudioUrl: String? = null
    ) {
        val task = db.getTask(id) ?: throw IllegalArgumentException("任务不存在")
        if (task.sourceType != SourceType.M3U8) {
            throw IllegalStateException("仅多码率 M3U8 支持切换画质")
        }
        val variants = VideoVariant.listFromJsonString(task.variantsJson)
        val targetVariant = variants.firstOrNull { it.url == variantUrl }
            ?: throw IllegalArgumentException("未找到目标画质变体")

        val resolvedAudio = if (!selectedAudioUrl.isNullOrBlank()) {
            HlsAudioParser.resolveAudioTrack(targetVariant, selectedAudioUrl)
        } else {
            HlsAudioParser.matchPreferredAudioTrack(
                targetVariant = targetVariant,
                previousAudioUrl = task.selectedAudioUrl,
                previousAudioLabel = task.audioLabel,
                allVariants = variants
            )
        }
        val nextAudioUrl = resolvedAudio?.url.orEmpty()
        val nextAudioLabel = resolvedAudio?.displayLabel.orEmpty()
        if (nextAudioUrl.isNotEmpty() && task.targetFormat == TargetFormat.TS) {
            throw IllegalStateException("音画分离流不支持 TS 输出格式，无法切换至该画质")
        }

        activeJobs.remove(id)?.cancel()
        liveTaskSpeeds.remove(id); speedEstimator.remove(id)
        liveBytesAccum.remove(id)
        worker.clearTaskKeys(id)

        val headers = JsonHeaders.fromJsonString(task.headersJson)
        val tempDir = taskTempDir(id)
        tempDir.deleteRecursively()
        tempDir.mkdirs()

        val units = unitBuilder.buildUnits(
            taskId = id,
            sourceType = SourceType.M3U8,
            selectedVariantUrl = targetVariant.url,
            selectedAudioUrl = nextAudioUrl,
            totalBytes = targetVariant.estimatedBytes,
            supportsRange = true,
            headers = headers,
            tempDir = tempDir
        )

        db.replaceTaskVariant(
            taskId = id,
            selectedVariantUrl = targetVariant.url,
            qualityLabel = targetVariant.qualityLabel,
            codecLabel = targetVariant.codecLabel,
            totalBytes = targetVariant.estimatedBytes,
            newUnits = units,
            selectedAudioUrl = nextAudioUrl,
            audioLabel = nextAudioLabel
        )
        schedule()
        emitSnapshotNow()
    }

    fun checkPermissionsAndBattery(): Map<String, Any?> {
        val notifGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(
                appContext,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }

        val pm = appContext.getSystemService(Context.POWER_SERVICE) as PowerManager
        val batteryIgnored = pm.isIgnoringBatteryOptimizations(appContext.packageName)

        return mapOf(
            "notificationsGranted" to notifGranted,
            "batteryOptimizationIgnored" to batteryIgnored,
            "isWifiConnected" to isWifiConnected()
        )
    }

    fun openBatteryOptimizationSettings() {
        val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
            data = Uri.parse("package:${appContext.packageName}")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        runCatching { appContext.startActivity(intent) }.onFailure {
            val fallback = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            appContext.startActivity(fallback)
        }
    }

    fun openExternalPlayer(outputPath: String) {
        val uri = resolvePlayableUri(outputPath)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "video/*")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        if (intent.resolveActivity(appContext.packageManager) == null) {
            throw IllegalStateException("未找到可用的外部视频播放器")
        }
        appContext.startActivity(intent)
    }

    fun shareFile(outputPath: String) {
        val uri = resolvePlayableUri(outputPath)
        val shareIntent = Intent(Intent.ACTION_SEND).apply {
            type = "video/*"
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val chooser = Intent.createChooser(shareIntent, "分享视频").apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        if (chooser.resolveActivity(appContext.packageManager) == null) {
            throw IllegalStateException("当前设备不支持分享视频")
        }
        appContext.startActivity(chooser)
    }

    private fun resolvePlayableUri(outputPath: String): Uri {
        return if (outputPath.startsWith("content://")) {
            Uri.parse(outputPath)
        } else {
            val file = File(outputPath)
            FileProvider.getUriForFile(appContext, "${appContext.packageName}.fileprovider", file)
        }
    }

    private suspend fun schedule() = scheduleMutex.withLock {
        val allTasks = db.listTasks()
        if (config.wifiOnly && !isWifiConnected()) {
            for (t in allTasks) {
                if (t.status == TaskStatus.DOWNLOADING) {
                    activeJobs.remove(t.id)?.cancel()
                    liveTaskSpeeds.remove(t.id); speedEstimator.remove(t.id)
                    db.updateTaskStatus(t.id, TaskStatus.QUEUED, errorMsg = "等待 Wi-Fi 网络")
                }
            }
            syncForegroundService()
            return@withLock
        }

        val decision = SchedulerPolicy.computeSchedule(allTasks, config.maxConcurrentTasks)
        for (preemptId in decision.toPreempt) {
            activeJobs.remove(preemptId)?.cancel()
            liveTaskSpeeds.remove(preemptId); speedEstimator.remove(preemptId)
            db.updateTaskStatus(preemptId, TaskStatus.QUEUED)
        }
        for (startId in decision.toStart) {
            if (activeJobs.containsKey(startId)) continue
            db.updateTaskStatus(startId, TaskStatus.DOWNLOADING, errorMsg = null)
            startTaskJob(startId)
        }
        syncForegroundService()
    }

    private fun startTaskJob(taskId: String) {
        // LAZY + 先入表后启动：协程体一定能看到自己的 activeJobs 记录。
        val job = scope.launch(start = CoroutineStart.LAZY) {
            val self = this.coroutineContext[Job]
            try {
                runTask(taskId)
            } catch (_: CancellationException) {
                // Task paused or preempted; preserve checkpoints cleanly.
            } catch (_: OutOfMemoryError) {
                if (self != null && activeJobs[taskId] === self) {
                    db.updateTaskStatus(taskId, TaskStatus.FAILED, errorMsg = "内存不足，下载或导出中断，请重试")
                }
            } catch (e: Exception) {
                if (self != null && activeJobs[taskId] === self) {
                    db.updateTaskStatus(taskId, TaskStatus.FAILED, errorMsg = e.message ?: "下载失败")
                }
            } finally {
                // 只有仍占着任务位的协程才有权收尾：pause 后 cancel 生效前就 resume 时，
                // 旧协程可能晚于新协程结束，无条件清表会把新任务摘出 activeJobs，
                // 导致继续下载但速率恒为 0，还会被 schedule 重复排一次。
                if (self != null && activeJobs.remove(taskId, self)) {
                    liveTaskSpeeds.remove(taskId); speedEstimator.remove(taskId)
                    liveBytesAccum.remove(taskId)
                    worker.clearTaskKeys(taskId)
                    schedule()
                    emitSnapshotNow()
                }
            }
        }
        activeJobs[taskId] = job
        job.start()
    }

    private suspend fun runTask(taskId: String) {
        val task = db.getTask(taskId) ?: return
        val headers = JsonHeaders.fromJsonString(task.headersJson)
        val tempDir = taskTempDir(taskId)
        val units = TaskTempReconciler.reconcileBeforeRun(task, db.getUnits(taskId), tempDir, headers, db, unitBuilder)
        // Semaphore acquisition is FIFO. Submit M3U8 units in playlist order so the
        // earliest playable media reaches disk first when thread slots are limited.
        val pending = units.filter { it.status != UnitStatus.DONE }
            .let { if (task.sourceType == SourceType.M3U8) it.sortedBy(DownloadUnitRecord::unitIndex) else it }

        if (task.sourceType != SourceType.M3U8 && task.totalBytes > 0L) {
            val outFile = File(tempDir, "output.part")
            if (!outFile.exists() || outFile.length() != task.totalBytes) {
                RandomAccessFile(outFile, "rw").use { raf ->
                    raf.setLength(task.totalBytes)
                }
            }
        }

        val downloadedCounter = AtomicLong(calculateInitialDownloadedBytes(task, units))
        val completedUnitCounter = AtomicInteger(units.count { it.status == UnitStatus.DONE })
        val speedAccum = liveBytesAccum.getOrPut(taskId) { AtomicLong(0L) }

        if (pending.isNotEmpty()) {
            coroutineScope {
                pending.map { unit ->
                    async(Dispatchers.IO) {
                        permitPool.withPermit {
                            val written = when {
                                task.sourceType == SourceType.M3U8 -> {
                                    worker.downloadM3u8Segment(unit, headers) { delta ->
                                        speedAccum.addAndGet(delta)
                                        downloadedCounter.addAndGet(delta)
                                    }
                                }
                                unit.rangeEnd >= unit.rangeStart -> {
                                    worker.downloadDirectRangeUnit(
                                        unit = unit,
                                        headers = headers,
                                        onBytesDelta = { delta ->
                                            speedAccum.addAndGet(delta)
                                            downloadedCounter.addAndGet(delta)
                                        },
                                        onOffsetCheckpoint = { offset ->
                                            db.checkpointUnitAndTask(
                                                taskId = taskId,
                                                unitIndex = unit.unitIndex,
                                                offset = offset,
                                                downloadedBytes = downloadedCounter.get(),
                                                totalBytes = task.totalBytes,
                                                completedUnits = completedUnitCounter.get(),
                                                totalUnits = units.size
                                            )
                                        }
                                    )
                                }
                                else -> {
                                    worker.downloadDirectSequential(
                                        unit = unit,
                                        headers = headers,
                                        onBytesDelta = { delta ->
                                            speedAccum.addAndGet(delta)
                                            downloadedCounter.addAndGet(delta)
                                        },
                                        onOffsetCheckpoint = { offset ->
                                            db.checkpointUnitAndTask(
                                                taskId = taskId,
                                                unitIndex = unit.unitIndex,
                                                offset = offset,
                                                downloadedBytes = downloadedCounter.get(),
                                                totalBytes = task.totalBytes,
                                                completedUnits = completedUnitCounter.get(),
                                                totalUnits = units.size
                                            )
                                        }
                                    )
                                }
                            }
                            db.markUnitDone(taskId, unit.unitIndex, written)
                            val doneCount = completedUnitCounter.incrementAndGet()
                            db.updateTaskProgress(
                                id = taskId,
                                downloadedBytes = downloadedCounter.get(),
                                totalBytes = task.totalBytes,
                                completedUnits = doneCount,
                                totalUnits = units.size
                            )
                        }
                    }
                }.awaitAll()
            }
        }

        // Remux / export stage
        db.updateTaskStatus(taskId, TaskStatus.MERGING)
        syncForegroundService()
        emitSnapshotNow()

        val refreshedTask = db.getTask(taskId) ?: return
        val refreshedUnits = db.getUnits(taskId)
        when (val outcome = remuxer.exportTask(refreshedTask, refreshedUnits, tempDir)) {
            is RemuxOutcome.Success -> {
                db.updateTaskHeaders(
                    taskId,
                    NetworkSecurityGuard.stripSensitiveHeadersJson(refreshedTask.headersJson)
                )
                db.updateTaskStatus(
                    id = taskId,
                    status = TaskStatus.COMPLETED,
                    errorMsg = null,
                    outputPath = outcome.outputPath
                )
                if (config.completionVibration || config.completionSound) {
                    runCatching { DownloadCompletionNotifier.notify(appContext, refreshedTask.name, config) }
                }
            }
            is RemuxOutcome.Failure -> {
                db.updateTaskStatus(
                    id = taskId,
                    status = TaskStatus.FAILED,
                    errorMsg = outcome.message
                )
            }
        }
    }

    private fun calculateInitialDownloadedBytes(
        task: DownloadTaskRecord,
        units: List<DownloadUnitRecord>
    ): Long {
        return if (task.sourceType == SourceType.M3U8) {
            units.filter { it.status == UnitStatus.DONE }.sumOf { it.downloadedOffset }
        } else {
            units.sumOf { it.downloadedOffset }
        }
    }

    private fun ensureSnapshotLoop() {
        if (snapshotJob?.isActive == true) return
        snapshotJob = scope.launch {
            var idleSynced = false
            while (isActive) {
                delay(300L)
                if (activeJobs.isEmpty() && liveTaskSpeeds.isEmpty()) {
                    if (!idleSynced) { idleSynced = true; syncForegroundService() }
                    continue
                }
                idleSynced = false
                updateLiveSpeeds(); emitSnapshotNow(); syncForegroundService()
            }
        }
    }

    private fun updateLiveSpeeds() {
        for ((taskId, accum) in liveBytesAccum) {
            val delta = accum.getAndSet(0L)
            if (activeJobs.containsKey(taskId)) {
                liveTaskSpeeds[taskId] = speedEstimator.recordAndCompute(taskId, delta)
            } else {
                liveTaskSpeeds.remove(taskId); speedEstimator.remove(taskId)
            }
        }
    }

    private fun emitSnapshotNow() {
        if (listeners.isEmpty()) return
        val snapshot = buildSnapshotMaps()
        for (listener in listeners) {
            runCatching { listener(snapshot) }
        }
    }

    private fun buildSnapshotMaps(): List<Map<String, Any?>> {
        return db.listTasks().map { task ->
            val speed = if (task.status == TaskStatus.DOWNLOADING) {
                liveTaskSpeeds[task.id] ?: 0L
            } else {
                0L
            }
            task.copy(speedBytesPerSec = speed).toMap()
        }
    }

    fun getForegroundSummary(): ForegroundSummary? {
        val tasks = db.listTasks()
        val running = tasks.filter { it.status == TaskStatus.DOWNLOADING || it.status == TaskStatus.MERGING }
        if (running.isEmpty()) return null
        val primary = running.first()
        val totalSpeed = running.sumOf { liveTaskSpeeds[it.id] ?: 0L }
        val avgProgress = ((running.map { it.progress() }.average()) * 100.0).toInt().coerceIn(0, 100)
        return ForegroundSummary(
            title = primary.name,
            activeCount = running.size,
            progressPercent = avgProgress,
            totalSpeedBytesPerSec = totalSpeed,
            isMerging = running.any { it.status == TaskStatus.MERGING }
        )
    }

    private fun syncForegroundService() {
        val summary = getForegroundSummary()
        if (summary != null) {
            DownloadService.startOrUpdate(appContext)
        } else {
            DownloadService.stop(appContext)
        }
    }

    private fun isWifiConnected(): Boolean {
        val cm = appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val network = cm.activeNetwork ?: return false
        val caps = cm.getNetworkCapabilities(network) ?: return false
        return caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
    }

    private fun taskTempDir(taskId: String): File =
        File(File(appContext.cacheDir, "litedl_temp"), taskId)

    private fun applyProxyConfig(cfg: EngineConfig) {
        proxySelector.update(ProxySettings(ProxyMode.fromWire(cfg.proxyMode), cfg.proxyHost, cfg.proxyPort))
    }

    private fun loadConfig(): EngineConfig = EngineConfig(
        maxThreads = prefs.getInt(KEY_MAX_THREADS, 8),
        maxConcurrentTasks = prefs.getInt(KEY_MAX_CONCURRENT, 2),
        maxBytesPerSec = prefs.getLong(KEY_MAX_BYTES_PER_SEC, 0L),
        wifiOnly = prefs.getBoolean(KEY_WIFI_ONLY, true),
        preferH265 = prefs.getBoolean(KEY_PREFER_H265, true),
        completionVibration = prefs.getBoolean(KEY_COMPLETION_VIBRATION, true),
        completionSound = prefs.getBoolean(KEY_COMPLETION_SOUND, true),
        saveDirUri = prefs.getString(KEY_SAVE_DIR_URI, null),
        proxyMode = prefs.getString(KEY_PROXY_MODE, "NONE") ?: "NONE",
        proxyHost = prefs.getString(KEY_PROXY_HOST, "") ?: "",
        proxyPort = prefs.getInt(KEY_PROXY_PORT, 0)
    ).clamped()

    private fun saveConfig(cfg: EngineConfig) {
        prefs.edit()
            .putInt(KEY_MAX_THREADS, cfg.maxThreads)
            .putInt(KEY_MAX_CONCURRENT, cfg.maxConcurrentTasks)
            .putLong(KEY_MAX_BYTES_PER_SEC, cfg.maxBytesPerSec)
            .putBoolean(KEY_WIFI_ONLY, cfg.wifiOnly)
            .putBoolean(KEY_PREFER_H265, cfg.preferH265)
            .putBoolean(KEY_COMPLETION_VIBRATION, cfg.completionVibration)
            .putBoolean(KEY_COMPLETION_SOUND, cfg.completionSound)
            .putString(KEY_SAVE_DIR_URI, cfg.saveDirUri)
            .putString(KEY_PROXY_MODE, cfg.proxyMode)
            .putString(KEY_PROXY_HOST, cfg.proxyHost)
            .putInt(KEY_PROXY_PORT, cfg.proxyPort)
            .apply()
    }
}
