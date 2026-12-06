# LiteDL 技术架构设计文档（v1.0 Frozen）

## 1. 架构总览与核心原则

核心架构决策：**Flutter 负责跨平台 UI、浏览器嗅探容器与状态呈现；下载调度、并发限速、断点续传、无损封装与 SQLite 持久化全部下沉至原生引擎层（首版 Android Kotlin 实现，后续 iOS 按同一网关契约对接 Swift）**。

### 1.1 为什么采用「原生单主写引擎」而非 Dart Isolate
1. **后台保活与内存极简**：Android 切后台或划掉最近任务卡片后，原生 `ForegroundService`（约 10 MB 内存）可独立稳定运行；若常驻后台 `FlutterEngine` 会额外消耗 50～80 MB 内存且易被系统查杀。
2. **通知栏直控**：通知栏点击「暂停 / 继续」由原生 Service 直接响应，无需唤醒 Flutter 引擎。
3. **跨平台演进一致**：iOS 系统同样禁止 Dart 在后台长期运行下载任务，必须对接原生 `URLSession`；因此将核心引擎收口在 `DownloadEngineGateway` 之后是最稳妥的跨平台边界。
4. **消除双写并发锁**：只有原生引擎写入 SQLite，Flutter 层通过 `MethodChannel` 与节流后的 `EventChannel` 只读订阅，彻底避免数据库锁冲突。

### 1.2 分层架构图

```text
+-------------------------------------------------------------------+
|                        Flutter UI Layer (Dart)                    |
|  [下载列表/新建弹窗]   [WebView嗅探+过滤+预览]  [极简播放页]  [设置页] |
|              |                 |                 |                |
|      State (Riverpod / ChangeNotifier)      video_player          |
|              |                          (ExoPlayer / AVPlayer)    |
+--------------|----------------------------------------------------+
               |  MethodChannel (指令) + EventChannel (300ms 节流快照)
+--------------v----------------------------------------------------+
|              Native Download & Media Engine (Android Kotlin)      |
|                                                                   |
|  +--------------------+   +------------------------------------+  |
|  | SourceProber       |   | DownloadForegroundService          |  |
|  | - M3U8(H.265优先)  |   | - 常驻进度通知 + 暂停/继续快捷操作  |  |
|  | - MP4/MKV HEAD探测 |   | - TaskScheduler (最大并发任务 1~5)  |  |
|  | - 嗅探层1元信息速览 |   | - UnitWorkerPool (单任务线程 1~32) |  |
|  +--------------------+   | - GlobalTokenBucket (全局实时限速)  |  |
|                           | - Aes128Decryptor (流式 Cipher)     |  |
|  +--------------------+   +------------------------------------+  |
|  | LosslessRemuxer    |                      |                    |
|  | - Media3 Extractor |   +------------------v-----------------+  |
|  | - MediaMuxer (MP4) |   | SQLite Store (Single Source Truth) |  |
|  | - SimpleMkvMuxer   |   | - download_tasks / download_units  |  |
|  | - TS直拼 / 直链直写 |   +------------------------------------+  |
+-------------------------------------------------------------------+
```

---

## 2. 核心模块设计

### 2.1 统一源解析与 H.265 优先选流（`SourceProber`）
根据链接响应与内容自动归类为 `M3U8`、`MP4` 或 `MKV` 三类输入源：

1. **M3U8 解析（Master / Media Playlist）**
   - 携带用户自定义或嗅探回填的 `Referer / User-Agent / Cookie` 请求清单文本，执行相对路径与根路径 URL 归一化。
   - 若包含 `#EXT-X-STREAM-INF`（Master Playlist）：
     - 解析每个变体的 `RESOLUTION`、`BANDWIDTH`、`CODECS`、`AUDIO` 关联。
     - 通过 `CODECS` 识别视频编码：`hvc1` / `hev1` 标记为 `H.265`，`avc1` 标记为 `H.264`，其余标记为 `UNKNOWN`。
     - **排序规则（H.265 优先）**：按分辨率高度降序分组；**同一分辨率组内优先将 `H.265` 排在最前并作为默认选中项**，其次再按码率降序排列 `H.264`。
   - 解析媒体清单（Media Playlist）：
     - 识别分片类型（`.ts` vs `#EXT-X-MAP` + `.m4s` fMP4）；
     - 识别点播（存在 `#EXT-X-ENDLIST` 或 `#EXT-X-PLAYLIST-TYPE:VOD`）与直播流（`LIVE`）；
     - 识别加密方式：支持标准 `AES-128`（解析 `URI` 与 `IV`，无显式 `IV` 时按 HLS 规范使用 `MEDIA-SEQUENCE + index` 构造 16 字节大端 IV）；若检测到 `SAMPLE-AES` / Widevine 等 DRM 标记则立即返回不可下载错误提示。
2. **MP4 / MKV 直链解析**
   - 发送 `HEAD` 请求（若服务端返回 405 Method Not Allowed，自动降级 `GET` + `Range: bytes=0-0`）探测 `Content-Length`、`Accept-Ranges: bytes`、`Content-Disposition` 推荐文件名与 `Content-Type`。
   - 必要时仅读取文件头部字节或通过 `MediaMetadataRetriever` 探测分辨率与编码标签。
3. **嗅探列表第一层静默元信息速览**
   - 为列表可见候选流提供低开销并行探测（默认并发 ≤ 5）：M3U8 仅拉取清单累加 `#EXTINF` 计算总时长与画质/编码摘要，不下载分片；MP4/MKV 仅发 `HEAD` 返回文件大小。
   - 自动标记时长最长或文件体积最大的点播正片为「推荐」，并提示直播流风险，帮助用户在下载前区分正片与 15 秒贴片广告。

### 2.2 下载调度、断点续传与全局限速

#### 2.2.1 统一工作单元抽象（`download_units`）
- **M3U8 任务**：每个分片对应 1 个 `download_unit`。下载到私有临时目录 `temp/{taskId}/{unitIndex}.part`，若带 `AES-128` 则通过 `CipherInputStream` 边下边解密；校验写入字节 > 0 后原子重命名为 `.seg`，再将 SQLite 中该单元置为 `DONE`。
- **MP4 / MKV 直链（支持 `Accept-Ranges: bytes`）**：
  - 按 `chunkSize = clamp(totalBytes / 64, 1MB, 4MB)` 切分为若干字节区间 `download_unit`。
  - 预分配目标 `.part` 文件，多线程通过 `FileChannel.position(offset)` 按偏移量直写同一文件，并定期（每 256 KB）持久化 `downloaded_offset`。
  - **关键优势**：下载大文件完成后仅需原子重命名即可，无需再次复制合并，避免 2 倍临时磁盘占用。
- **MP4 / MKV 直链（不支持 `Range`）**：自动降级为单线程顺序写入，并在 UI 标注「服务器不支持断点续传」。

#### 2.2.2 动态并发控制、优先级抢占与连接复用
- 所有下载请求共用同一个单例 `OkHttpClient`（配置连接池复用 TCP/TLS 连接，支持 `FollowRedirects` 与自定义 Header 注入）。
- `TaskScheduler` 按 `queue_order` 升序调度活跃非暂停任务，严格受最大同时运行任务数（**1 ～ 5**，默认 **2**）约束：
  - 当用户执行「置顶优先」或调整队列顺序导致排在前 `maxConcurrentTasks` 位内的任务发生变化时，新晋高优先级任务立即进入 `DOWNLOADING`，被挤出名额的任务平稳取消当前在途请求并将状态回退为 `QUEUED`（已落盘的 `download_units` 断点完整保留，后续自动续传）。
- 每个运行中任务内部维护可动态调整配额的信号量控制单任务最大线程数（**1 ～ 32**，默认 **8**），设置页调整参数后无需重启任务即可动态伸缩后续分片/分块并发。

#### 2.2.3 全局令牌桶限速（`GlobalTokenBucket`）
- 所有活跃任务的全部工作线程共享同一个 `GlobalTokenBucket` 实例。
- `limitBytesPerSec == 0` 时走零锁直通路径；`> 0` 时按 **25 ms** 周期补发令牌，桶突发上限设为 `max(16 KB, limit * 0.25)` 以兼顾限速平滑度与响应速度。
- `UnitWorker` 读循环采用固定 **8 KB** 缓冲块，每次读取后调用 `acquire(bytesRead)` 挂起等待（基于 Kotlin Coroutines `delay`，不阻塞 OS 线程）。
- 设置页调整限速值仅更新 `AtomicLong`，**50 ms 内全任务实时生效**，稳态平均速率控制在设定值 ±15% 以内。

#### 2.2.4 中途切换画质流程（M3U8）
1. 校验该任务 `variants_json` 存在多个可选画质。
2. 暂停当前任务并取消所有在途 `OkHttp Call`。
3. 拉取新选择画质的媒体清单，生成新的 `download_units` 列表。
4. 事务更新 `download_tasks`（更新 `selected_variant_url`、`quality_label`、`codec_label`、重置进度统计），清空旧 `temp/{taskId}/` 目录后立即恢复调度。
5. 全程保留 `taskId`、自定义名称、自定义请求头与目标输出格式（`MP4/MKV/TS`）。

### 2.3 零 FFmpeg 无损封装引擎（`LosslessRemuxer`）
每个任务**仅按单选目标格式输出 1 份文件**，全程零重编码。关键包体积优化在于**直接复用 `video_player` 已引入的 `androidx.media3:media3-extractor`**：

| 输入源 | 输出 `.mp4`（默认） | 输出 `.mkv`（单选） | 输出 `.ts`（单选） |
| --- | --- | --- | --- |
| M3U8 (`.ts`) | `TsExtractor` → Android `MediaMuxer` | `TsExtractor` → `AnnexBConverter` → `SimpleMkvMuxer` | 解密后二进制顺序直拼 |
| M3U8 (`fMP4/.m4s`) | `FragmentedMp4Extractor` → `MediaMuxer` | `FragmentedMp4Extractor` → `SimpleMkvMuxer` | 提示优先使用 MP4/MKV |
| MP4 直链 | 直接落盘重命名（零封装开销） | `Mp4Extractor` → `SimpleMkvMuxer` | 不适用 |
| MKV 直链 | `MatroskaExtractor` → `MediaMuxer` | 直接落盘重命名（零封装开销） | 不适用 |

- **伪装切片同步字节跳过**：针对部分视频站将 `.ts` 切片伪装成 `.png`/`.jpg` 头部插入随机字节的情况，`TsExtractor` 读取前先扫描 MPEG-TS `0x47` 同步字节（以 188 字节步长连续命中 3 个包头），自动跳过垃圾前缀。
- **`SimpleMkvMuxer`（纯 Kotlin，约 500 行）**：按 Matroska/EBML 规范依次写入 `EBML Header → Info → Tracks`（支持 `V_MPEG4/ISO/AVC` H.264、`V_MPEGH/ISO/HEVC` H.265、`A_AAC`）`→ Clusters (SimpleBlock) → Cues`（写入关键帧索引确保进度条拖动精准）。
- **容错保底**：重封装若因异常码流失败，**保留临时分片不删除**，写回错误原因并支持用户重试合并或改选 `.ts` 直接导出。

### 2.4 内置轻量浏览器嗅探、过滤与在线预览

#### 2.4.1 双层无侵入嗅探
- 采用 `flutter_inappwebview` 复用系统自带 WebView 内核（无独立内核体积负担）。
- **第一道（原生网络监听）**：通过 `shouldInterceptRequest` / `onLoadResource` 旁路记录 URL 中包含 `.m3u8` / `.mp4` / `.mkv` 的请求，同时读取 `Referer`、`User-Agent` 并通过 `CookieManager` 补全对应站点 `Cookie`（不重发 HTTP 请求，不破坏一次性防盗链签名）。
- **第二道（`DOCUMENT_START` JS 注入）**：Hook `window.fetch`、`XMLHttpRequest`（在响应头到达时检查 `Content-Type` 是否命中 `mpegurl`、`video/mp4`、`x-matroska`）以及动态 `<video>`/`<source>` 节点，专抓无文件后缀视频流与 `hls.js` 动态请求。
- **统一准入（`sniff_media_rules.dart`）**：只收视频——后缀命中播放列表（`m3u8/m3u/mpd`）或视频容器（`mp4/mkv/webm/flv/mov…`）直接准入；无后缀请求必须拿到媒体证据（响应 `Content-Type` 命中 `video/*`、`mpegurl`、`matroska`、`mp2t`、`dash+xml`，或来自 `<video>/<source>` 的 `src`）。接口（`/api/*`）、静态资源（`js/css/json/png/woff…`）、音频、`.ts/.m4s` 分片一律丢弃；`text/html` 视为软 404 丢弃，`octet-stream` 等通用 MIME 交还后缀判断。三处共用同一口径：注入脚本内联正则、`shouldCaptureNative`、`capture()` 兜底。
- **降噪去重**：准入后的候选按规范化 URL 去重，再推送至 Dart 嗅探状态池；被丢弃但「看着像媒体」的请求只写入诊断流水（300 条环形缓冲），普通子资源不落流水。

#### 2.4.2 关键字过滤管道（Dart 纯内存计算）
```text
原始嗅探流 ──► 持久化黑名单规则(可开关) ──► 持久化白名单规则(可开关) ──► 顶部实时搜索关键字 ──► 列表展示
```
- 规则存储于 `shared_preferences`，支持多关键字拆分、大小写不敏感匹配及单条规则独立启用/禁用。

#### 2.4.3 第二层在线试播预览
- 用户在嗅探列表点击「预览」时，弹窗实例化轻量 `VideoPlayerController.networkUrl(uri, httpHeaders: sniffedHeaders)`，透传捕获到的 `Referer / Cookie / User-Agent`。
- 复用底层 Media3/ExoPlayer 在线播放 M3U8（含 AES-128）/ MP4 / MKV，支持拖动时间轴核验画面是否为正片；点击「确认并下载」立即释放播放器连接并将 URL 与 Header 传入新建任务弹窗。

### 2.5 Android 后台服务、存储导出与极简播放器
- **后台服务**：`DownloadForegroundService` 在 `AndroidManifest.xml` 声明 `android:foregroundServiceType="dataSync"`（适配 Android 14+）。仅当存在 `DOWNLOADING` 或 `MERGING` 任务时进入前台态，每 500 ms 节流刷新一次通知栏进度与速率；任务全部暂停或完成后自动退出前台通知。
- **存储分区导出**：成品默认通过 `MediaStore.Downloads` 写入公共目录 `Download/LiteDL/`，无需高危全局文件权限；支持设置页切换 SAF 自定义目录。
- **内置极简播放器**：直接封装官方 `video_player`，自定义精简 Overlay（播放/暂停、Seek 进度条、全屏旋转、`0.5x ～ 2.0x` 倍速、顶部「外部打开 / 分享」）。

---

## 3. 数据持久化与跨层接口契约

### 3.1 SQLite 表结构（原生层独占读写）

**`download_tasks`**
| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `id` | `TEXT PRIMARY KEY` | 任务唯一 UUID |
| `name` | `TEXT NOT NULL` | 自定义显示名称与输出文件基名 |
| `source_url` | `TEXT NOT NULL` | 原始输入/嗅探 URL |
| `source_type` | `TEXT NOT NULL` | `M3U8` / `MP4` / `MKV` |
| `selected_variant_url` | `TEXT` | 当前选中的 M3U8 子流 URL |
| `quality_label` | `TEXT` | 如 `1080p` |
| `codec_label` | `TEXT` | `H.265` / `H.264` / `UNKNOWN` |
| `variants_json` | `TEXT` | 可选画质变体 JSON 列表 |
| `target_format` | `TEXT NOT NULL` | 单选输出格式：`MP4` / `MKV` / `TS` |
| `headers_json` | `TEXT` | `Referer` / `User-Agent` / `Cookie` |
| `status` | `TEXT NOT NULL` | `QUEUED` / `DOWNLOADING` / `PAUSED` / `MERGING` / `COMPLETED` / `FAILED` |
| `queue_order` | `INTEGER NOT NULL` | 队列优先级排序值（升序调度，值越小越优先） |
| `total_bytes` | `INTEGER` | 预估或真实总字节数 |
| `downloaded_bytes` | `INTEGER` | 已下载字节数 |
| `total_units` | `INTEGER` | 总分片/分块数 |
| `completed_units` | `INTEGER` | 已完成分片/分块数 |
| `output_path` | `TEXT` | 最终文件 URI 或路径 |
| `error_msg` | `TEXT` | 失败或提示详情 |
| `created_at` | `INTEGER` | 创建时间戳（ms） |
| `updated_at` | `INTEGER` | 更新时间戳（ms） |

**`download_units`**
| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `task_id` | `TEXT NOT NULL` | 外键关联 `download_tasks.id` |
| `unit_index` | `INTEGER NOT NULL` | 顺序索引（与 `task_id` 组成联合主键） |
| `url` | `TEXT NOT NULL` | 分片或直链 URL |
| `range_start` | `INTEGER` | 直链分块起始字节 |
| `range_end` | `INTEGER` | 直链分块结束字节 |
| `downloaded_offset` | `INTEGER` | 当前分块已落盘偏移量 |
| `key_url` | `TEXT` | AES-128 Key URL |
| `key_iv` | `TEXT` | 16 字节 IV（Hex） |
| `status` | `TEXT NOT NULL` | `PENDING` / `DONE` / `FAILED` |
| `temp_path` | `TEXT` | 临时分片路径 |
| `retry_count` | `INTEGER` | 已重试次数 |

### 3.2 Platform Channel 接口定义（`com.litedl.app/engine`）

**MethodChannel 方法**
- `probeUrl(url, headers)` → 返回源类型、是否直播、预估时长/大小、推荐名称、H.265 优先排序后的 `variants` 列表
- `probeSniffSummary(url, headers)` → 嗅探列表第一层轻量化探测（时长/分辨率/编码/体积）
- `createTask(payload)` → 持久化任务并触发调度
- `pauseTask(id)` / `resumeTask(id)` / `retryTask(id)`
- `prioritizeTask(id)` / `reorderTasks(orderedIds)` → 置顶或批量调整队列优先级并触发抢占调度
- `deleteTask(id, deleteLocalFile)` / `renameTask(id, newName)`
- `switchQuality(id, variantUrl)`
- `listTasks()` → 启动时拉取全量任务列表
- `updateConfig(maxThreads, maxConcurrentTasks, maxBytesPerSec, wifiOnly, preferH265, saveDirUri)`
- `checkPermissionsAndBattery()` / `openBatteryOptimizationSettings()` / `openExternalPlayer(outputPath)` / `shareFile(outputPath)`

**EventChannel 数据流（`taskEvents`）**
- 每 **300 ms** 聚合发送一次活跃任务状态快照列表（含 `id`、`status`、`progress`、`speedBytesPerSec`、`downloadedBytes`、`totalBytes`、`completedUnits`、`totalUnits`、`outputPath`、`errorMsg`），防止高并发分片回调冲击 UI 线程。

---

## 4. 工程目录结构

```text
lite-video-downloader/
├── docs/
│   ├── PRD.md
│   ├── ARCHITECTURE.md
│   ├── UI_UX_SPEC.md
│   └── ui-prototype/
│       └── index.html
├── lib/
│   ├── main.dart
│   ├── core/
│   │   ├── models/           # DownloadTask, VideoVariant, ProbeResult, SniffItem, FilterRule
│   │   ├── gateway/          # DownloadEngineGateway (MethodChannel + EventChannel)
│   │   └── storage/          # AppSettings & 嗅探过滤规则持久化
│   ├── features/
│   │   ├── downloads/        # 下载列表页、任务行组件、新建/切换画质底部弹窗
│   │   ├── browser/          # WebView 嗅探页、JS Hook 脚本、关键字过滤与预览抽屉
│   │   ├── player/           # 极简全屏内置播放器页
│   │   └── settings/         # 线程/限速/格式/H.265偏好/保活设置页
│   └── shared/               # 设计 Token、SVG 图标组件、大小/速率/时长格式化工具
├── android/app/src/main/kotlin/com/litedl/app/
│   ├── MainActivity.kt       # Platform Channel 注册与权限桥接
│   ├── engine/
│   │   ├── SourceProber.kt   # M3U8(H.265优先) + MP4/MKV 探测
│   │   ├── DownloadService.kt# 前台服务 + 通知栏控制 + 协程调度
│   │   ├── UnitWorker.kt     # 分片/Range分块下载 + AES-128 解密
│   │   ├── RateLimiter.kt    # 全局令牌桶限速器
│   │   └── TaskDatabase.kt   # SQLite 持久化访问层
│   └── muxer/
│       ├── LosslessRemuxer.kt# Media3 Extractor + MediaMuxer 调度
│       ├── AnnexBConverter.kt# TS Annex-B 转 AVCC / HVCC
│       └── SimpleMkvMuxer.kt # 轻量纯 Kotlin Matroska 封装器
└── test/                     # Dart 过滤/解析单测 + Android JVM 引擎单测
```

---

## 5. 包体积预算（Android `arm64-v8a` Release）

构建指令：`flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols`，Android 开启 R8 混淆与资源收缩（`isMinifyEnabled = true`、`isShrinkResources = true`）：

| 组成部分 | 预估体积 |
| --- | --- |
| Flutter Engine (`arm64-v8a`) + Dart AOT + 精简 UI | 8.5 ～ 10.5 MB |
| `video_player` + Media3/ExoPlayer（同时复用 Extractor） | 2.5 ～ 3.5 MB |
| `flutter_inappwebview`（复用系统 WebView） | 1.5 ～ 2.0 MB |
| Kotlin Coroutines + OkHttp + 自研 Remuxer / SQLite | 1.5 ～ 2.0 MB |
| **单架构安装包总计** | **约 14 ～ 18 MB** |

---

## 6. 核心工程风险与防线

| 风险项 | 应对防线 |
| --- | --- |
| 伪装后缀非标 `.ts` 分片（头部混入 PNG/GIF 字节） | `TsExtractor` 读取前连续探测 3 组间隔 188 字节的 `0x47` 同步字，自动偏移跳过伪装头 |
| 一次性签名 URL 在在线预览后过期导致下载 403 | 预览结束转入下载若报 403，清晰提示用户刷新源网页重新捕获新链接 |
| Android 13/14 通知与前台服务权限拦截 | 首次开启下载主动引导授予 `POST_NOTIFICATIONS`，并声明 `FOREGROUND_SERVICE_DATA_SYNC` |
| 32 线程高并发下内存暴涨或 OOM | `UnitWorker` 严格使用 8 KB～64 KB 流式缓冲区，绝不将整个分片或文件读入内存 |
| 极端非标准编码导致 MP4/MKV 封装异常 | 保留临时分片不删除，支持一键重试或改选 `.ts` 无损直拼导出 |

---

## 7. 分阶段开发里程碑

- **M1（核心下载与续传闭环）**：初始化 Flutter 工程 → 完成 `SourceProber` + `TaskDatabase` + `DownloadService`（M3U8/MP4/MKV 多线程续传、AES-128、全局限速、通知栏控制）→ 联调下载页与新建/切画质弹窗。
- **M2（零 FFmpeg 无损封装与内置播放）**：实现 `LosslessRemuxer`（MP4 / MKV / TS 单选导出）+ 接入极简 `video_player` 播放页 + `MediaStore` 导出。
- **M3（浏览器嗅探、过滤与双层预览）**：接入轻量 WebView 双层拦截 + Header 透传 + 黑/白名单关键字过滤 + 列表元信息速览与在线预览弹窗。
- **M4（体积瘦身与实机回归验收）**：R8 压缩压测包体积至 ≤ 18 MB，实测限速精度、强杀断点续传、锁屏后台保活与 H.265 选流/播放兼容性。
