# LiteDL 多模型并行任务拆分与统一审核指南

本文档用于将 **M2 ～ M4** 开发工作拆分为边界清晰、可并行推进的独立任务包，供其他模型分头实施，并在交付后由主控模型统一审核合并。

---

## 1. 当前 M1 基线状态与不可破坏契约（Frozen Seams）

### 1.1 M1 已完成与已验证基线
- **工程骨架**：Flutter `3.47.5`（Dart `3.13.4`）+ Android（`com.litedl.app`，`minSdk = 24`，`R8 + shrinkResources` 已开启）。
- **Android 原生引擎**（`android/app/src/main/kotlin/com/litedl/app/`）：
  - `engine/SourceProber.kt`：M3U8 主/媒体清单解析（H.265 优先排序）、AES-128 Key/IV 解析、DRM/LIVE 识别、MP4/MKV `HEAD` 与 `405 -> Range: bytes=0-0` 降级探测。
  - `engine/TaskDatabase.kt`：SQLite WAL 单主写持久化（`download_tasks` / `download_units`、`prioritizeTask`、`reorderTasks`、`replaceTaskVariant`）。
  - `engine/RateLimiter.kt`：`GlobalTokenBucket` 全局令牌桶限速。
  - `engine/SchedulerPolicy.kt`：并发名额抢占调度与 1～4 MB Range 分块切分。
  - `engine/UnitWorker.kt`：8 KB 流式分片/分块下载、AES-128 边下边解密、256 KB 断点持久化。
  - `engine/DownloadEngine.kt` & `DownloadService.kt`：前台服务保活、`dataSync` 常驻通知（500ms 节流 + 暂停/继续）、300ms 节流状态推送。
  - `muxer/LosslessRemuxer.kt`：M1 导出接口桩（已实现 MP4/MKV 同容器直出与 M3U8 → TS 拼接，跨容器重封装保留临时分片待 Task A 补全）。
- **Flutter UI 与网关**（`lib/`）：
  - `shared/theme/app_theme.dart`：`AppColors`（Light/Dark 双主题 Token）、`AppTypography`（18px / 15px / 13px 三阶 + `tabularFigures`）。
  - `core/gateway/download_engine_gateway.dart`：`DownloadEngineGateway` + `MethodChannelDownloadEngineGateway`。
  - `features/downloads/`：`DownloadsPage`（下载中/已完成切换、直拖排序、一键置顶、`ActionSheet`）、`TaskSheet`（新建任务 & 切换画质）。
  - `features/settings/settings_page.dart`：线程数、并发任务数、全局实时限速、仅 Wi-Fi、H.265 优先、默认格式、黑白名单规则管理、保活状态与主题切换。
- **基线验证记录**：
  - `flutter analyze`：**0 issues**。
  - `flutter test`：**10 / 10 通过**。
  - `android\gradlew.bat testDebugUnitTest`：**9 / 9 通过**（`SourceProberTest` 4、`RateLimiterTest` 3、`SchedulerPolicyTest` 2）。
  - M1 `arm64-v8a` Release APK 实测体积：**16.6 MB**（`17,401,847` bytes，`flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols`，剩余 ≤ 18 MB 预算约 **1.4 MB**，Task D 需重点盯紧 `video_player` + `flutter_inappwebview` 合入后的体积控制）。

### 1.2 下游开发必须严格遵守的冻结接口（严禁擅自改名或破坏）
1. **Native Remuxer 接口**：
   - `com.litedl.app.muxer.LosslessRemuxer.exportTask(task: DownloadTaskRecord, units: List<DownloadUnitRecord>, tempDir: File): RemuxOutcome`
   - 必须通过 `MediaStore.Downloads`（API 29+）或应用外部下载目录（API < 29）输出，且失败时**不得删除 `tempDir`**。
2. **Platform Channel 契约（`com.litedl.app/engine`）**：
   - 原生侧 `MainActivity.kt` 与 `SourceProber.kt` **已经实现** `probeSniffSummary(url, headers)`、`openExternalPlayer(outputPath)`、`shareFile(outputPath)`、`updateConfig(...)`，返回值结构见 `EngineModels.kt`。
3. **新建任务弹窗入口**：
   - `showCreateTaskSheet(context, controller, initialUrl: ..., initialHeaders: ...)`（位于 `lib/features/downloads/task_sheet.dart`），Task C 预览确认或直接下载时必须复用此入口并透传 `headers`。
4. **黑白名单状态源**：
   - `DownloadsController` 已暴露 `blacklist`、`whitelist`、`addFilterRule`、`toggleFilterRule`、`removeFilterRule`，Task C 必须直接消费，严禁再造第二套规则存储。
5. **UI 视觉铁律（`docs/UI_UX_SPEC.md`）**：
   - 严禁 Emoji 充当功能图标；严禁在列表行内堆砌圆角胶囊徽章（Pill Badge）；严禁卡片套卡片嵌套边框；全界面字号严格限定 `18px / 15px / 13px`（无 `< 13px` 小字）；所有数字启用 `AppTypography.tabular(...)`；可点击控件热区 ≥ `44×44px`，相邻按钮间距 ≥ `8px`，按钮文案单行禁止折行（`maxLines: 1, softWrap: false`）。

---

## 2. 并行任务总览（Wave 1 并行 + Wave 2 集成）

```text
[M1 基线] ──┬──► Wave 1 并行：Task A (M2-Native 无损重封装引擎)
            ├──► Wave 1 并行：Task B (M2-Flutter 极简播放器与在线预览组件)
            └──► Wave 1 并行：Task C (M3-Flutter WebView 嗅探、过滤与双层预览)
                     │
                     ▼ (全部通过主控审核并合入后)
                 Wave 2 串联：Task D (M4 SAF目录 + B/C预览接线 + 体积≤18MB压测 + 全量验收)
```

| 任务编号 | 阶段 | 负责范围 | 前置依赖 | 可否并行 |
| --- | --- | --- | --- | --- |
| **Task A** | M2-Native | 零 FFmpeg 无损重封装引擎（Media3 Extractor + `MediaMuxer` + `SimpleMkvMuxer`） | M1 基线 | Wave 1 可并行 |
| **Task B** | M2-Flutter | 内置极简全屏播放器 + 可复用在线试播预览画布（`video_player`） | M1 基线 | Wave 1 可并行 |
| **Task C** | M3-Flutter | 内置 WebView 嗅探、黑/白名单实时过滤、层1元信息速览与层2预览弹窗 | M1 基线 | Wave 1 可并行 |
| **Task D** | M4-Integration | SAF 自定义目录、Task B 预览控件接入 Task C、Media3 依赖去重瘦身、≤18MB 与 7 项验收回归 | Task A + B + C 审核通过 | Wave 2 串联 |

---

## 3. 各任务详细规格与文件权限边界

### Task A：零 FFmpeg 无损重封装引擎（M2-Native）
- **目标**：补全 `LosslessRemuxer` 的全矩阵无损容器导出能力，全程零 FFmpeg、零重编码。
- **核心需求**（对照 `docs/ARCHITECTURE.md` §2.3）：
  1. **输入/输出矩阵全打通**：
     - `M3U8 (.ts)` → `.mp4`（Media3 `TsExtractor` → Android `MediaMuxer`）
     - `M3U8 (.ts)` → `.mkv`（`TsExtractor` → `AnnexBConverter` → `SimpleMkvMuxer`）
     - `M3U8 (.ts)` → `.ts`（保留 M1 解密后顺序直拼）
     - `M3U8 (fMP4/.m4s)` → `.mp4` / `.mkv`（Media3 `FragmentedMp4Extractor` → `MediaMuxer` / `SimpleMkvMuxer`，读取 `init.mp4` + 分片顺序送入 Extractor）
     - `MP4 直链` → `.mp4`（零拷贝输出）/ `.mkv`（`Mp4Extractor` → `SimpleMkvMuxer`）
     - `MKV 直链` → `.mkv`（零拷贝输出）/ `.mp4`（`MatroskaExtractor` → `MediaMuxer`）
  2. **伪装切片同步字节跳过**：实现 `TsSyncOffsetInputStream` / 字节扫描器，在读取 `.ts` 前按 188 字节步长连续命中 3 个 `0x47` 同步字节，自动跳过伪装 `.png`/`.jpg` 头部垃圾前缀。
  3. **`AnnexBConverter`**：支持 H.264（SPS/PPS 提取组装 `avcC`）与 H.265（VPS/SPS/PPS 提取组装 `hvcC`），并实现 Annex-B 起始码（`0x000001` / `0x00000001`）与长度前缀格式互转。
  4. **`SimpleMkvMuxer`（纯 Kotlin）**：按 Matroska/EBML 规范写入 `EBML Header → Info → Tracks`（支持 `V_MPEG4/ISO/AVC`、`V_MPEGH/ISO/HEVC`、`A_AAC`）`→ Clusters (SimpleBlock) → Cues`（关键帧索引保证进度条可精确拖动）。
  5. **容错保底**：重封装失败时必须保留 `tempDir` 内所有临时分片与 `init.mp4`，返回清晰中文错误信息；仅在成功写出目标文件后清理 `tempDir`。
- **允许修改/新增文件**：
  - `android/app/src/main/kotlin/com/litedl/app/muxer/*`（`LosslessRemuxer.kt`、`AnnexBConverter.kt`、`SimpleMkvMuxer.kt`、`TsSyncOffset.kt` 等）
  - `android/app/build.gradle.kts`（**仅限**补充 `androidx.media3:media3-extractor` 依赖与必要的单测依赖，禁止改动 `namespace`/`applicationId`/`buildTypes`）
  - `android/app/proguard-rules.pro`（如有 Media3 Extractor 混淆规则需要）
  - `android/app/src/test/kotlin/com/litedl/app/muxer/*`（单元测试：`TsSyncOffset`、伪装头跳过、`AnnexBConverter`、`SimpleMkvMuxer` EBML 结构与 Cues 校验）
- **禁止修改文件**：
  - `lib/**`、`android/app/src/main/kotlin/com/litedl/app/engine/**`、`MainActivity.kt`、`AndroidManifest.xml`

---

### Task B：内置极简全屏播放器与可复用在线预览组件（M2-Flutter）
- **目标**：基于官方 `video_player` 实现独立全屏极简播放器与可供嗅探页复用的在线试播画布。
- **核心需求**（对照 `docs/PRD.md` §5.1、`docs/UI_UX_SPEC.md` §5.4、`docs/ui-prototype/index.html`）：
  1. **独立全屏播放器页**（`lib/features/player/video_player_page.dart`）：
     - 支持本地文件路径或 `content://` URI 播放（Android Media3/ExoPlayer 底层）。
     - 纯黑 `#000000` 沉浸画布，适配刘海屏与横竖屏全屏切换（`SystemChrome` 沉浸态，退出时恢复系统栏与竖屏）。
     - 点击画面显示/隐藏控制浮层，无操作 **3 秒自动隐藏**。
     - 顶栏：返回钮、视频名称（15px，单行省略）、右上角「外部打开」与「分享」图标钮（调用 `DownloadsController.openExternalPlayer` / `shareFile`）。
     - 底栏：可拖动进度条、等宽数字当前/总时长（`tabularFigures`）、播放/暂停大触控钮（≥ 44×44px）、倍速切换（`0.5x / 1.0x / 1.25x / 1.5x / 2.0x`）、横竖屏切换钮。
  2. **可复用在线试播组件**（`lib/features/player/inline_video_preview.dart`）：
     - 暴露统一接口 `InlineVideoPreview(url: String, headers: Map<String, String>, onError: ...)`，底层使用 `VideoPlayerController.networkUrl(Uri.parse(url), httpHeaders: headers)`。
     - 内嵌轻量试播控制条（播放/暂停、Seek 拖动条、当前/总时长、静音切换），`dispose()` 时立即释放播放器连接。
     - 支持在 Widget 测试中通过可选注入的 controller factory 进行无原生依赖测试。
  3. **下载列表页最小接线**（仅改 1 处）：
     - 在 `lib/features/downloads/downloads_page.dart` 中已完成任务的点击播放分支（`_handlePrimaryAction` 的 `TaskStatus.completed`），优先跳转 `VideoPlayerPage`，将「外部播放器打开」保留在 `ActionSheet` 及播放器右上角兜底入口。
- **允许修改/新增文件**：
  - `pubspec.yaml`（**仅限**新增 `video_player` 依赖）
  - `lib/features/player/*`（`video_player_page.dart`、`inline_video_preview.dart` 等）
  - `lib/features/downloads/downloads_page.dart`（仅限 `_handlePrimaryAction` 中已完成任务的播放跳转）
  - `lib/shared/widgets/app_icons.dart`（仅可追加新枚举值如 `fullscreen`、`share`、`externalOpen`、`volumeOn`、`volumeOff`，不得修改既有图标路径）
  - `test/player_page_test.dart`
- **禁止修改文件**：
  - `android/**`、`lib/core/**`、`lib/features/browser/**`、`lib/features/settings/**`、`lib/features/downloads/task_sheet.dart`

---

### Task C：内置 WebView 嗅探浏览器、关键字过滤与双层预览（M3-Flutter）
- **目标**：替换 M1 `BrowserPage` 占位页，实现完整的内置浏览器嗅探、黑/白名单过滤管道与双层预览确认闭环。
- **核心需求**（对照 `docs/PRD.md` §3、`docs/ARCHITECTURE.md` §2.4、`docs/UI_UX_SPEC.md` §5.3、`docs/ui-prototype/index.html`）：
  1. **原生与网关模型补全**：
     - 在 `lib/core/models/download_models.dart` 新增 `SniffSummary`、`SniffItem`（含 `id`、`url`、`pageTitle`、`sourceType`、`headers`、`summary`、`probing`、`probeError`、`capturedAt`）。
     - 在 `lib/core/gateway/download_engine_gateway.dart` 的 `DownloadEngineGateway` 与 `MethodChannelDownloadEngineGateway` 新增 `Future<SniffSummary> probeSniffSummary(String url, {Map<String, String> headers = const {}})`（注意：同步在 `test/downloads_ui_test.dart` 的 `FakeDownloadEngineGateway` 补上该 stub 方法，以免破坏现有测试编译）。
  2. **内置 WebView 浏览器**（`flutter_inappwebview`）：
     - 顶栏：后退、前进、圆角网址栏（支持 URL 自动补全 `https://` 或搜索词跳转）、刷新。
     - 次级工具栏：`UA: 手机版 / 桌面版` 一键切换按钮 + 带实时捕获数量徽标的 `嗅探结果 (N)` 触发按钮（无换行）。
     - **双层无侵入嗅探**：
       - 原生拦截：`shouldInterceptRequest` / `onLoadResource` 旁路记录 `.m3u8` / `.mp4` / `.mkv` 请求，采集当前网页 `Referer`、`User-Agent` 并通过 `CookieManager` 补全站点 `Cookie`（不重发 HTTP 请求）。
       - `DOCUMENT_START` JS 注入脚本：Hook `window.fetch`、`XMLHttpRequest`（响应头 `Content-Type` 命中 `mpegurl`、`video/mp4`、`x-matroska`）及动态 `<video>`/`<source>` 节点，抓取无后缀流与 `hls.js` 流。
       - 降噪去重：自动丢弃 `.ts` / `.m4s` 单分片 URL，按规范化 URL 去重。
  3. **第一层静默元信息速览 & 关键字过滤管道**：
     - 纯 Dart 过滤管道 `SniffFilterPipeline`（独立可单测类）：`原始流 -> 启用的黑名单规则 -> 启用的白名单规则 -> 顶部实时搜索关键字`。
     - 列表可见候选流触发并发上限 ≤ 5 的静默探测（调用 `probeSniffSummary`）：展示时长（如 `42:18`）、画质、编码（`H.265/H.264`）、体积（如 `820 MB · 支持续传`）、自动标记最长/最大点播流为「推荐」，直播流标红提示「直播流不可完整下载」。
     - **抽屉顶栏一键清空**：标题右侧「清空」按钮（与关闭按钮间距 ≥ 8px），列表为空时置灰禁用并展示提示「暂无已嗅探资源，刷新网页或播放视频将重新捕获」。
     - 抽屉内支持实时搜索框，以及「排除黑名单」「仅看白名单」开关（状态联动 `DownloadsController.blacklist` / `whitelist`）。
  4. **第二层在线试播预览弹窗**：
     - 点击「预览」弹出居中模态框，顶部提示「已透传当前网页 Referer / Cookie」，中央预留轻量播放器画布位（为避免与 Task B 文件冲突，先定义轻量 `PreviewCanvasSlot` Builder/接口并在默认实现中提供可点击试播状态与 `video_player` 占位提示，待 Task D 接入 Task B 的 `InlineVideoPreview`；或者若需直接测试 URL 透传，确保不依赖 `lib/features/player/*`），支持进度条拖动提示与「关闭」「确认并下载」按钮。
     - 点击「确认并下载」或列表「下载」按钮，关闭抽屉/弹窗并调用 `showCreateTaskSheet(context, controller, initialUrl: item.url, initialHeaders: item.headers)` 自动展开带入请求头。
- **允许修改/新增文件**：
  - `pubspec.yaml`（**仅限**新增 `flutter_inappwebview` 依赖）
  - `lib/features/browser/*`（`browser_page.dart`、`sniff_controller.dart`、`sniff_filter_pipeline.dart`、`sniff_drawer.dart`、`sniff_js_hook.dart`、`preview_modal.dart`）
  - `lib/core/models/download_models.dart`（仅追加 `SniffSummary` / `SniffItem`）
  - `lib/core/gateway/download_engine_gateway.dart`（仅追加 `probeSniffSummary`）
  - `test/downloads_ui_test.dart`（仅在 `FakeDownloadEngineGateway` 补齐 `probeSniffSummary` override，禁止改动已有测试用例断言）
  - `test/sniff_filter_and_ui_test.dart`（过滤管道单元测试 + 嗅探抽屉清空/过滤/跳转新建弹窗 Widget 测试）
- **禁止修改文件**：
  - `android/**`（除非 `flutter_inappwebview` 强制需要 Manifest `usesCleartextTraffic` 等最小声明，若需改动请在报告中明确说明）
  - `lib/features/player/**`、`lib/features/downloads/downloads_page.dart`、`lib/features/downloads/task_sheet.dart`、`lib/features/settings/**`

---

### Task D：Wave 2 集成、体积压测与 MVP 全量验收（M4-Integration）
- **前提**：仅在 **Task A、Task B、Task C** 均通过主控模型审核并合入后启动。
- **核心需求**：
  1. **预览组件无缝接线**：将 Task C `preview_modal.dart` 中的预览画布插槽对接至 Task B 的 `InlineVideoPreview(url, headers)`，确保在线预览可真实播放带防盗链请求头的视频流。
  2. **SAF 自定义保存目录**：在设置页「保存目录」增加 SAF `ACTION_OPEN_DOCUMENT_TREE` 目录选择器与持久化 URI 授权，`LosslessRemuxer` 优先写入用户选择的 `saveDirUri`（若为空或失效则回退至默认 `Download/LiteDL/`）。
  3. **依赖对齐与包体积瘦身**：
     - 统一 `video_player` 内部传递引入的 `androidx.media3:media3-extractor` 版本，消除重复依赖与冗余资源。
     - 运行 `flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols`，确认 `app-arm64-v8a-release.apk` **≤ 18 MB**。
  4. **全量回归与验收报告**：运行全量 `flutter analyze`、`flutter test`、`.\gradlew.bat testDebugUnitTest`，并整理对照 `docs/PRD.md` §8 的 7 条 MVP 验收清单（标注自动验证通过项与需实机手测项）。
- **允许修改文件**：全项目按集成需要修改。

---

## 4. 工程红线与防冲突准则（所有开发模型必读）

1. **严禁越界改文件**：严格遵守各任务的「允许/禁止修改文件」清单。遇到外部模块缺失或契约问题，**立即停止并在交付报告中提出**，不要私自修改他人模块。
2. **禁止擅自 Git 提交/回滚**：严禁执行 `git commit`、`git push`、`git reset --hard`、`git checkout --`、`git clean`、`git merge`。
3. **编码与换行规范**：所有新建文件必须使用 **UTF-8（无 BOM）+ LF 换行**；修改既有文件保持原有换行。
4. **禁止绕过校验**：严禁注释报错、删除或放宽已有断言、添加 `@Ignore` / `skip` 掩盖失败；所有新增代码必须自测通过后如实贴出命令与真实输出。
5. **Windows 环境提示**：
   - 终端为 PowerShell 5.1：命令串联用 `;` 而非 `&&`/`||`。
   - 本机 `flutter` 与 `gradlew.bat` 需在可访问 `C:\zy\flutter` 与 Android SDK 的环境下运行（若受沙箱限制请开启对应权限或由用户/主控验证）。
6. **共享文件合入说明**：
   - `pubspec.yaml`（Task B 添加 `video_player`、Task C 添加 `flutter_inappwebview`）由主控模型在审核合并时统一合并去重；各任务分支/工作区只添加自己所需依赖。

---

## 5. 可直接复制给其他模型的标准提示词（Prompts）

### 5.1 给 Task A（M2-Native）模型的提示词
```text
你是 LiteDL 项目的 Android 原生媒体引擎开发工程师，只负责执行 Task A（M2-Native 零 FFmpeg 无损重封装引擎）。

请先阅读以下项目文档与基线代码：
1. docs/ARCHITECTURE.md（重点第 2.3 节、第 5 节、第 6 节）
2. docs/TASK_SPLIT.md（重点第 1 节冻结契约、第 3 节 Task A 权限边界与第 4 节红线）
3. android/app/src/main/kotlin/com/litedl/app/muxer/LosslessRemuxer.kt 与 engine/EngineModels.kt

任务要求：
- 仅在 Task A 允许修改的目录内工作，严禁改动 lib/、engine/、MainActivity.kt，严禁引入 FFmpeg。
- 基于 androidx.media3:media3-extractor 实现 M3U8(TS / fMP4) -> MP4 / MKV、MP4 <-> MKV、M3U8 -> TS 的全矩阵无损重封装，包含伪装 .ts 切片 0x47 同步字扫描跳过、AnnexBConverter（H.264/H.265/AAC）与纯 Kotlin SimpleMkvMuxer（含 Cues 关键帧索引）。
- 重封装失败时必须保留 tempDir 临时分片并给出清晰中文报错。
- 编写完整的 JVM 单元测试（android/app/src/test/kotlin/com/litedl/app/muxer/）并运行 `.\gradlew.bat testDebugUnitTest` 验证通过。
- 禁止执行 git commit/push。完成后严格按 docs/TASK_SPLIT.md 第 6 节模板输出交付报告至 docs/reviews/TASK_A_REPORT.md。
```

### 5.2 给 Task B（M2-Flutter）模型的提示词
```text
你是 LiteDL 项目的 Flutter 媒体播放界面开发工程师，只负责执行 Task B（M2-Flutter 内置极简播放器与可复用预览组件）。

请先阅读以下项目文档与基线代码：
1. docs/PRD.md 第 5.1 节、docs/UI_UX_SPEC.md 第 1~4 节与第 5.4 节、docs/ui-prototype/index.html（player-overlay 部分）
2. docs/TASK_SPLIT.md（重点第 1 节冻结契约、第 3 节 Task B 权限边界与第 4 节红线）
3. lib/shared/theme/app_theme.dart、lib/features/downloads/downloads_page.dart、lib/shared/widgets/app_icons.dart

任务要求：
- 仅在 Task B 允许修改的文件范围内工作，严禁改动 android/、lib/core/、lib/features/browser/、lib/features/settings/、task_sheet.dart。
- 在 pubspec.yaml 引入官方 video_player，实现：
  1) 独立全屏极简播放器 lib/features/player/video_player_page.dart（#000000 画布、点击 3 秒自动隐藏控制层、Seek 进度条、tabular-nums 时长、0.5x~2.0x 倍速、横竖屏切换、顶部外部打开/分享入口）。
  2) 可复用在线试播组件 lib/features/player/inline_video_preview.dart（InlineVideoPreview(url, headers)，供 M3 嗅探弹窗复用）。
  3) 在 downloads_page.dart 已完成任务播放点击处接入 VideoPlayerPage。
- 严格遵循 Precision Optical Utility 规范：禁用 Emoji、禁用卡片嵌套、字号仅用 18/15/13px、热区 ≥ 44x44px。
- 编写 Widget 测试 test/player_page_test.dart，运行 `flutter analyze` 与 `flutter test` 确保全部通过。
- 禁止执行 git commit/push。完成后严格按 docs/TASK_SPLIT.md 第 6 节模板输出交付报告至 docs/reviews/TASK_B_REPORT.md。
```

### 5.3 给 Task C（M3-Flutter）模型的提示词
```text
你是 LiteDL 项目的 Flutter 浏览器嗅探开发工程师，只负责执行 Task C（M3-Flutter 内置 WebView 嗅探、过滤与双层预览）。

请先阅读以下项目文档与基线代码：
1. docs/PRD.md 第 3 节、docs/ARCHITECTURE.md 第 2.4 节与第 3.2 节、docs/UI_UX_SPEC.md 第 5.3 节、docs/ui-prototype/index.html
2. docs/TASK_SPLIT.md（重点第 1 节冻结契约、第 3 节 Task C 权限边界与第 4 节红线）
3. lib/features/browser/browser_page.dart、lib/features/downloads/downloads_controller.dart、lib/features/downloads/task_sheet.dart、lib/core/gateway/download_engine_gateway.dart

任务要求：
- 仅在 Task C 允许修改的文件范围内工作，严禁改动 lib/features/player/、downloads_page.dart、task_sheet.dart、settings_page.dart。
- 复用 DownloadsController 中的黑/白名单规则与 showCreateTaskSheet 入口，不另建重复存储或弹窗。
- 引入 flutter_inappwebview 实现：
  1) 极简浏览器顶栏与次级工具栏（后退/前进/URL或搜索/刷新/UA切换/嗅探计数按钮）。
  2) 原生网络拦截 + DOCUMENT_START JS Hook（fetch/XHR Content-Type 与 <video>/<source>），自动采集 Referer/UA/Cookie，丢弃 .ts/.m4s 单片并去重。
  3) 抽屉顶栏一键清空 + 实时搜索 + 黑/白名单开关过滤管道（SniffFilterPipeline）。
  4) 第一层并发 ≤ 5 静默探测（调用网关 probeSniffSummary）展示时长/画质/编码/体积/推荐/直播警告。
  5) 第二层在线预览弹窗（预留预览画布插槽并透传 headers，点击「确认并下载」带入 showCreateTaskSheet）。
- 严格遵循 Precision Optical Utility 规范（无 Emoji、无胶囊堆砌、18/15/13px、按钮单行不折行、热区 ≥ 44x44px）。
- 编写单测与 Widget 测试 test/sniff_filter_and_ui_test.dart，运行 `flutter analyze` 与 `flutter test` 确保全部通过。
- 禁止执行 git commit/push。完成后严格按 docs/TASK_SPLIT.md 第 6 节模板输出交付报告至 docs/reviews/TASK_C_REPORT.md。
```

---

## 6. 统一交付报告模板（供其他模型填写，主控审核用）

其他模型完成各自任务后，必须按如下结构在 `docs/reviews/TASK_{A|B|C|D}_REPORT.md` 输出报告，然后将文档交给主控模型统一审核：

```markdown
# Task {A|B|C|D} 交付自检报告

- **任务名称**：...
- **执行模型**：...
- **完成状态**：已完成 / 部分完成（说明阻塞项）

## 1. 改动文件清单（对照权限边界）
| 文件路径 | 变更类型（新增/修改） | 用途说明 | 是否在允许范围内 |
| --- | --- | --- | --- |
| ... | ... | ... | 是/否 |

> 若修改了共享文件（如 `pubspec.yaml`、`app_icons.dart`、`AndroidManifest.xml`），在此单独列出改动行摘要，便于合并去重：
> - ...

## 2. 关键设计与契约对齐说明
1. 核心模块与职责划分（简述实现逻辑，不粘贴大段代码）
2. 与 `docs/ARCHITECTURE.md` / `docs/UI_UX_SPEC.md` 冻结契约的对齐点
3. 需下游或集成阶段（Task D）配合的接口签名（如有）

## 3. 自动化验证（真实命令与完整结论）
- `flutter analyze`：（粘贴真实输出摘要）
- `flutter test`：（粘贴通过用例数与文件名）
- `.\gradlew.bat testDebugUnitTest`：（若涉及 Android 原生改动，粘贴通过用例数）
- **未覆盖的真机/端到端验证项及原因**：...

## 4. 已知风险与待审核确认项
- ...

## 5. 主控模型统一审核清单（由审核方勾选）
- [ ] 文件边界未越界，未破坏 M1 冻结接口
- [ ] 无重复造轮子（复用 `DownloadsController` / `showCreateTaskSheet` / `AppColors`）
- [ ] UI 符合 Precision Optical Utility（无 Emoji、无胶囊标签、18/15/13px、按钮不折行）
- [ ] 全部测试与静态检查真实验收通过，无放宽断言或跳过标记
- [ ] 对共享文件的修改无合入冲突
```
