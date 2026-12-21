# 变更说明

## 2026-12-21 · v1.0.4 修复应用内更新版本号比较

- 根因：Flutter `--split-per-abi` 构建会给 APK 的 versionCode 叠加 `abiVersionCode * 1000`（armeabi-v7a +1000、arm64-v8a +2000、x86_64 +4000），设备 `PackageManager` 上报 `2003`，而 `update.json` 写的是 pubspec 基础值 `4`，`4 > 2003` 恒为假，客户端一直判定「已是最新」，无法发现 v1.0.3 及后续版本。
- 客户端：新增 `normalizeVersionCode`（`raw % 1000` 还原基础版本号），`UpdateManifest.tryParse` 与 `MethodChannelUpdateGateway.getCurrentVersion` 均在入口归一化，清单与设备版本号统一按基础 versionCode 比较；基础 versionCode 须保持在 1..999。
- 发版工作流：`update.json.versionCode` 改为 `4000 + 基础 versionCode`（v1.0.4 为 `4005`），使未升级的 v1.0.2（原始 1003/2003/4003）与 v1.0.3（1004/2004/4004）旧客户端直接比较原始 versionCode 也能识别本次更新；verify 作业新增基础 versionCode 处于 1..999 的校验。
- 兼容性：v1.0.3 及更早 APK 内的旧比较逻辑无法修改，本次通过更新清单让旧客户端直达 v1.0.4；安装 v1.0.4 后按归一化比较，不再重复提示同一版本。
- 验证：`flutter analyze` 无问题；`flutter test` 326 项全部通过（新增清单偏移归一化、网关剥离 ABI 偏移与控制器识别 v1.0.4 用例）；Gradle 单测与 arm64 APK 体积门禁见发布记录。

## 2026-12-21 · v1.0.3 退出清理与画质修复

- 退出清理与「清理并退出」在清除网页缓存的同时清除 Cookie 与站点数据，确认弹窗文案明确标注含 Cookie 与登录态；缓存、Cookie/站点数据与浏览记录三项独立清理，单项失败不阻断退出。
- 下载页标题栏新增「清空」当前分段：只删除当前分段（下载中 / 已完成）的任务记录，不删除已下载的文件；批量清空需二次确认。标题栏操作抽离为 `DownloadsHeaderActions`，批量 / 新建按钮改为带边框的紧凑样式。
- 嗅探结果「清空」改为二次确认弹窗，避免误触一键清空当前标签页全部候选；顶栏抽离为 `SniffHeaderRow`。
- 播放器自动画质档实际切换到最高码流，修复底栏显示 1080P 却仍播放原始低码率源的问题；手动锁定画质落盘持久化（SharedPreferences），冷启动自动回填，恢复自动档同步清除落盘记录。
- 验证：`flutter analyze` 无问题；`flutter test` 320 项全部通过；`:app:testDebugUnitTest --tests "com.litedl.app.*" -x compileFlutterBuildDebug` 通过；release APK 构建成功且 arm64-v8a 体积 ≤ 18 MiB。
- 限制：画质锁档按 `sourceKey` 记忆，最多保留 32 条，落盘数据损坏时降级为空；批量清空仅删除任务记录。

## 2026-12-17 · v1.0.2 应用内自动更新

- 发版工作流在 GitHub Releases 追加 `update.json`（versionName、versionCode、更新说明及三个 ABI 安装包地址与 SHA-256），作为客户端轮询的唯一版本源。
- 新增应用内更新：启动时、回到前台时检查更新，并每 6 小时轮询；发现新版本后显示本地通知与应用内弹窗，展示更新说明、下载进度，支持下载校验、忽略此版本与自动检查开关。
- 安装包按设备 ABI 自动选型，下载至应用私有缓存并校验 SHA-256，校验失败自动删除；通过 FileProvider 调起系统安装器，安装权限缺失时引导至「安装未知应用」设置并在返回后继续。
- 版本比较以 `versionCode` 为准，避免 `1.0.10`/`1.0.9` 字符串比较错误；自动检查静默失败，手动检查可查看错误并重试。
- 验证：`flutter analyze` 无问题；`flutter test` 全部通过；`:app:testDebugUnitTest --tests "com.litedl.app.*" -x compileFlutterBuildDebug` 通过；release APK 构建成功且 arm64-v8a 体积 ≤ 18 MiB。
- 限制：安装最后一步必须由用户在系统安装页确认，不支持静默安装；仅同签名版本可覆盖安装；当前 v1.0.1 无 `update.json`，需发布本次 v1.0.2 后旧版才可检出更新。回滚需撤销 `update.json` 生成、UpdateChannel 原生层与 Dart 更新模块。

---

## 2026-12-09 — Android P1 体验补齐

- 新增剪贴板视频链接检测开关；应用回到前台时识别 `.m3u8`、`.mp4`、`.mkv` 链接，并提供创建任务入口。启用应用锁时跳过剪贴板读取。
- 新增嗅探黑白名单 JSON 导入、导出与广告屏蔽规则预设；导入前确认并整体替换当前规则。
- HLS 播放变体保存字幕轨信息；播放器支持选择 HLS 字幕、挂载外部 SRT/VTT、显示字幕，并导出 SRT/VTT。
- 播放器新增画面尺寸、宽高比和片源编码信息；倍速按片源记忆，保留原有画面比例选择。
- Android 文件选择通过系统 SAF 实现；未改动既有 MethodChannel 方法及 SQLite 表结构。
- 验证：`git diff --check` 通过。按用户要求未运行 APK/Gradle 构建；Dart 格式化命令启动后无输出，已停止，静态分析与 Flutter 测试未完成。

---

# 变更说明

> 本文件按「一次交付一条」记录面向用户的可见变更。每条包含问题、根因、改动明细、
> 验证结果与回滚方式，便于审核与追溯。行号以该次改动完成时的文件状态为准。

---

## 2026-12-09 · Android P1 下载顺序与完成提醒

### 概要

Android M3U8 未完成分片按播放列表序号提交到 FIFO 并发池，靠前媒体优先下载；设置页新增完成震动与提示音开关，偏好同步到原生引擎并持久化。原生在任务成功导出后发送独立系统通知，避免前台下载服务退出时一并移除完成提醒。

### 验证

- `:app:testDebugUnitTest --tests "com.litedl.app.*" -x compileFlutterBuildDebug`：`BUILD SUCCESSFUL`。
- 未构建 Flutter APK、未运行 Dart 门禁或真机验证；按本次会话要求由用户执行构建。

### 限制与回滚

- M3U8 顺序优先仅调整分片调度次序，不支持播放尚未完成封装的临时文件。
- 回滚本条需撤销下载设置、配置通道、分片排序与 `DownloadCompletionNotifier` 改动，并移除 Manifest 的 `VIBRATE` 权限；不涉及数据库迁移。

---

## 2026-12-06（下午 14:16）· 下载失败可查看完整错误信息（详情面板 + 复制 + 处置建议）

### 1. 概要

| 项 | 内容 |
| --- | --- |
| 变更类型 | 新功能（失败原因可追溯） |
| 影响范围 | 下载页失败行、任务「更多」面板；新增失败详情 bottom sheet |
| 文件变更 | 新增 `lib/features/downloads/failure_detail_sheet.dart`（373 行）、`lib/features/downloads/task_action_sheet.dart`（267 行）、`test/failure_detail_test.dart`（6 条）；修改 `downloads_page.dart`（**583 → 395 行**） |
| 契约影响 | **无**：只读取 `DownloadTask.errorMsg` 等既有字段；无 MethodChannel / 数据库结构变更 |
| 依赖影响 | **无** |
| 验证 | analyze 0 issue；`flutter test` **128/128**；真机（MI 9 / Android 13）打开详情、复制、建议均正常 |
| 产物 | `app-arm64-v8a-release.apk` **10,270,700 B**（上一版 10,251,024 B，+19,676 B） |

### 2. 问题与根因

失败任务在列表里只有一行 `Text(maxLines: 1, overflow: ellipsis)`：原生写入的 `errorMsg` 是完整的多句异常（如 `重封装失败：Error during stop(), muxer would have stopped already（临时分片已保留…）`），在窄列表里必然被截断成 `重封装失败：Error during stop(), muxer ...`，用户无法判断到底哪里失败。任务「更多」面板也没有任何查看错误详情的入口。

错误信息本身是通的：`DownloadEngine.kt:506`（下载异常）与 `:632`（重封装失败）都把 `errorMsg` 落库，`EngineModels.kt:225` 以同名键输出，`download_models.dart:231` 读入 `DownloadTask`。缺的只是展示层。

### 3. 实现

| 文件 | 作用 |
| --- | --- |
| `failure_detail_sheet.dart:13` | `FailureReasonLine`：失败行保持单行，尾部追加蓝色「详情」，`InkWell` 点击进详情 |
| `failure_detail_sheet.dart:59` | `showFailureDetailSheet()`：bottom sheet，标题「失败详情」，展示任务名/来源/进度/状态/完整错误原文（`SelectableText`，可长按选择）/视频地址 |
| `failure_detail_sheet.dart:169` | 「可能原因」：按错误关键字给出可执行建议；命中不了就不猜（不显示该区块） |
| `failure_detail_sheet.dart:297` | 「复制详情」：把任务名、来源、进度、状态、地址、错误原文、建议拼成一段可独立转发给他人排查的文本，复制后弹「已复制失败详情」 |
| `failure_detail_sheet.dart:217` | 「重试」：关面板后调既有 `controller.retryTask(task.id)` |
| `task_action_sheet.dart:12` | 原「更多」面板逻辑整体搬出（行为不变），对失败任务追加「查看失败详情」入口 |
| `downloads_page.dart:142/185` | 下载中、已完成两个列表的 `_TaskRow` 都接上 `onShowFailureDetail`；`:343` 失败态由纯 `Text` 换成 `FailureReasonLine` |

`_hintFor()` 覆盖的文案（含真机上实际出现过的三种 MP4 收尾失败形态）：

- `codec specific data` / `-1007` / `error during stop()` / `muxer would have stopped already` → 建议改选 MKV 或重试
- `临时文件缺失`、`不支持的输入输出组合`、`403`/`forbidden`、`404`/`not found`、`timeout`、`no space`/`enospc`、`permission`/`eacces`

**规模约束**：把原「更多」面板整体下沉到新文件后，`downloads_page.dart` 从 **583 行降到 395 行**，符合仓库的存量文件只减不增规则。

### 4. 验证

| 项 | 结果 |
| --- | --- |
| 静态检查 | `flutter analyze` **0 issue** |
| Dart 单测 | `flutter test` **128/128**（新增 `failure_detail_test.dart` 6 条） |
| 测试 1 | 失败行 `maxLines == 1`，长文案不撑高；「详情」可点 |
| 测试 2 | 详情里 `SelectableText` 数据与 `errorMsg` **逐字相等**（列表里被省略号吞掉的部分完整保留）；建议命中、地址可追溯；复制内容含任务名/地址/错误/`51 / 51 分片` |
| 测试 3 | 空白错误文案显示兜底「下载失败（未记录错误信息）」，且**不**显示「可能原因」 |
| 测试 4 | 「更多」面板对失败任务显示「查看失败详情」并成功跳转；已完成任务无此入口 |
| 测试 5 | 真机原文 `Error during stop(), muxer would have stopped already` 也能命中建议（该文案不含 `-1007` 也不含 `codec specific data`） |
| 测试有效性 | 实现最初只匹配 `missing codec specific data` 语序，测试用 `codec specific data was missing` **立刻失败** → 改成匹配核心短语后两种语序都过 |
| 真机 | 失败行显示截断文案 + 蓝色「详情」；点击弹出面板，错误原文完整可读、地址两行展示、按钮完整可见；点「复制详情」出现「已复制失败详情」Snackbar 与系统剪贴板预览 |

### 5. 边界

- **MP4 的 `-1007` 本身没有修**：本次只是把错误讲清楚、给出可操作建议。`Error during stop()` / `Missing codec specific data` 仍是上一轮记录的既有独立缺陷。
- 建议是关键字命中式的：原文没命中任何关键词时只显示错误本身，不猜测原因（避免误导）。
- `errorMsg` 为空（历史任务或异常分支未写入）时显示兜底文案，不报错。
- 详情面板高度上限为屏幕 86%，错误原文区 `maxHeight: 200` 可滚动；极端长文案不会挤出按钮。

### 6. 回滚

删除 `failure_detail_sheet.dart`、`task_action_sheet.dart`、`test/failure_detail_test.dart` 三个新文件，并把 `downloads_page.dart` 的三处改动还原：

1. 删除第 4/5 行两个新 import；
2. 两处 `_TaskRow` 调用删除 `onShowFailureDetail` 参数，`onMoreAction` 改回原 `_showTaskActionSheet(context, task)`；
3. 删除 `_TaskRow` 的 `onShowFailureDetail` 构造参数与字段；`:343` 的 `FailureReasonLine` 换回原 `Text`。

`@visible` 事项：本功能只读既有数据，回滚不影响下载引擎、存储与播放器。

---

## 2026-12-06（下午 14:05）· 播放器体验两项修复：进入即播 / 返回列表抖动

### 1. 概要

| 项 | 内容 |
| --- | --- |
| 变更类型 | 体验修复 ×2（进入播放器不自动播放、退出播放器列表页抖动） |
| 影响范围 | `lib/features/player/video_player_page.dart`（播放时序）、`lib/app.dart`（主壳安全区） |
| 文件变更 | 修改 2 个源文件 + 2 个测试文件（`test/player_page_test.dart`、`test/widget_test.dart`） |
| 契约影响 | **无**（纯 Flutter 侧布局与播放调用，无 MethodChannel / 存储结构变更） |
| 依赖影响 | **无** |
| 验证 | analyze 0 issue；`flutter test` **122/122**；真机（MI 9 / Android 13）进入即播至 `00:22`、返回前后列表元素 bbox 完全一致 |
| 产物 | `app-arm64-v8a-release.apk` **10,251,024 B**（`--split-per-abi`） |

### 2. 问题与根因

| # | 现象 | 根因 |
| --- | --- | --- |
| 1 | 点已完成条目的播放按钮进入内置播放器后停在首帧，必须再点一次播放 | `_initWithGuard()` 只 `await player.initialize()` + `setState({})`，**从未调用 `play()`**；`PreviewPlayerValue.isPlaying` 初始为 `false`，控制条因此显示"播放"三角 |
| 2 | 从播放器返回列表，页面出现抖动 | `_MainShell` 用 `SafeArea`（即 `MediaQuery.padding`）布局；播放器页 `initState` 切 `immersiveSticky` 隐藏系统栏、`dispose` 切回 `edgeToEdge`。系统栏隐藏时 `padding.top/bottom` 归零，恢复时变回真实高度（本机状态栏 ≈72 px、手势条 ≈48 px）。这两次变化落在 300 ms 路由转场区间内，底层列表页被反复 resize；同时 `bottomNavigationBar` 高度变化又反推 `Scaffold` body 高度再变一次 |

关键区别：`MediaQuery.padding` 表示"**当前**被系统 UI 占用的区域"（系统栏隐藏即为 0），而 `viewPadding` 表示"**即使系统 UI 隐藏也依然存在的遮挡区域**"。沉浸式切换会改前者、不改后者。

### 3. 实现

**① 进入即播**（`video_player_page.dart`）

```dart
await player.initialize();
if (!mounted || identical(player, _player) == false) return;
setState(() {});
// 进入播放器即播放：本地文件已就绪，不再要求用户二次点击。
await player.play();
```

放在 `_initWithGuard()` 内，因此 `_retry()`（重试路径）同样自动播放；错误场景不触发（异常在 `initialize()` 处抛出，直接走 catch）。

**② 主壳安全区改用 viewPadding**（`app.dart`）

```dart
// viewPadding 在系统栏隐藏时仍保留真实遮挡高度，布局稳定；
// 正常显示时它与 padding 相等，视觉无差别。
final stablePadding = MediaQuery.viewPaddingOf(context);

body: Padding(padding: EdgeInsets.only(top: stablePadding.top), child: IndexedStack(...)),
bottomNavigationBar: Container(child: Padding(
  padding: EdgeInsets.only(bottom: stablePadding.bottom), child: SizedBox(height: 60, ...))),
```

替换原来的 `SafeArea(bottom: false)` 与底部 `SafeArea(top: false)`。系统栏可见时布局与改动前逐像素一致；隐藏时不再塌缩。

### 4. 验证

| 项 | 结果 |
| --- | --- |
| 静态检查 | `flutter analyze` **0 issue** |
| Dart 单测 | `flutter test` **122/122**（新增 1 条主壳稳定布局用例；改写播放器首条用例为"打开后自动播放"） |
| 新增用例 | `widget_test.dart`：系统栏可见（padding/viewPadding=24dp）→ 归零（沉浸式）→ 断言 `openNewTaskBtn` 与底部「嗅探」tab 的 Rect **完全不变** |
| 测试有效性 | 反向验证：把 `viewPaddingOf` 临时换成 `paddingOf`，该用例**立刻失败**，确认不是循环验证 |
| 真机问题① | 点击播放按钮后 1 s：控制条为**暂停**图标、进度 `00:01 / 08:30`；22 s 时 `00:22` 持续推进、画面出帧 |
| 真机问题② | 返回前 / 返回后「新建」按钮 bbox 均为 `(806,110,1034,230)`；返回过程连拍 8 帧，从第 2 帧起坐标零位移；转场中间帧（列表半透明覆盖播放器）位置亦与最终帧一致 |
| 系统栏恢复 | 返回 2 s 后状态栏（14:00 / 电量）恢复显示，列表内容位置不动 |

### 5. 边界

- **横屏场景未覆盖**：用户手动切横屏播放后返回，仍会有一次「横屏→竖屏」的旋转重排，这是方向切换的必然结果，非本次抖动机制。
- `viewPadding` 依赖设备上报：若某机型在沉浸式下不保留 `viewPadding`，行为退回为旧的按 `padding` 布局（不崩溃，抖动可能重现）。
- 键盘弹起占用 `viewInsets`，不受本次改动影响；下载页无输入框，新建面板是独立 bottom sheet（其 `SafeArea` 走 `padding.bottom`，仅在非播放器态展示，无交互冲突）。
- 播放器覆盖层自身仍用 `SafeArea`：沉浸式下控制条贴合屏幕边缘，属预期全屏行为。

### 6. 回滚

两处改动互相独立，可单独回滚：

1. **回到"需手动播放"**：删掉 `_initWithGuard()` 中的 `await player.play();`。
2. **回到 SafeArea 布局**：把 `app.dart` 中两处 `Padding`（`stablePadding.top` / `stablePadding.bottom`）恢复为 `SafeArea(bottom: false)` / `SafeArea(top: false)`，并删除 `stablePadding` 变量。

或直接回退到上一版本 APK（MKV 修复版）。

---

## 2026-12-06（下午 13:50）· MKV 产物不可播修复（样本窗口错位）+ 三级审计落地

### 1. 概要

| 项 | 内容 |
| --- | --- |
| 变更类型 | 缺陷修复 ×5（MKV 容器 3 处、轨道就绪时机 1 处、样本窗口 1 处）+ 审计 P1/P2 落地 |
| 影响范围 | Kotlin `muxer/`（`SimpleMkvMuxer` / `MuxPipeline` / `MuxSampleDeferral` / 新增 `SampleWindowBuffer`）；Flutter 嗅探与下载配置 |
| 文件变更 | 新增 2 个源文件（`SampleWindowBuffer.kt`、`SampleWindowBufferTest.kt`）；修改 4 个主源文件 + 3 个测试文件 |
| 契约影响 | **无**；`METHOD_CHANNEL` 仅**追加** `hasSaveDirAccess`，其余方法名/参数/返回结构不变，SQLite 表结构不变 |
| 依赖影响 | **无** |
| 验证 | analyze 0 issue；`flutter test` **121/121**；`:app:testDebugUnitTest` **45/45**；真机 MKV 产物 Media3 回读全量通过 + 实际播放/拖动通过 |
| 产物 | `app-release.apk` 24.5 MB（fat APK，含全部 ABI）；`app-arm64-v8a-release.apk` **9,767,420 B** |

### 2. 问题与根因

**① 真机 MKV 产物「结构全对但播不了」（本轮核心）**

现象：9,073,569 B 产物用 Python 逐元素校验**容器层全部正确**（SeekHead 的 SeekPosition 与 Cues 实际偏移一致、18 个 Cluster 大小 `diff=0`、首簇样本轨道号 VINT 正确），但 ExoPlayer 报
`PlatformException(VideoError, Video player had error f1: Source error)`，Media3 解析抛
`IllegalStateException: Top bit not zero: -1681599247`。

定位：
- 异常值 `-1681599247` 的无符号形态是 `0x9BC4D4F1`，恰好等于**第 6 个视频样本的前 4 字节**；
- 全量扫描 7603 个视频样本：**6207 个**「首 4 字节当 NAL 长度即越界」，其余 1396 个是正常的 AVCC；
- 这 6207 个坏样本**每个尾部恰好各含 1 个 AUD**，而全片 AUD 总数正好也是 6207；
- 结论：ES 字节本身是连续的，问题在**样本窗口被切错**，不是容器格式。

根因：Media3 `ts/H264Reader` 以「输入块」粒度回调 `output.sampleData(data, data.bytesLeft())`，
一个块里可能同时含**上一个访问单元的尾部**与**下一个访问单元的 AUD**；随后
`sampleMetadata(size, offset)` 中 `offset = limit - nalUnitOffset`（样本结束到块末尾的字节数），
即 `size`/`offset` 都相对**累计写入数据的末尾**计量。而原 `SinkTrackOutput` 用 `ByteArrayOutputStream`
累积、**每发出一个样本就 `reset()`**，把 `offset` 覆盖的尾部字节一并丢掉 → 下一个样本头部缺失、
此后窗口整体前移，样本首字节不再是起始码，播放器把首 4 字节读成 NAL 长度而越界。

**② Matroska 三处元素 ID/结构错误（审计未覆盖，真机回读才发现）**

| 项 | 原值 | 规范值 | 后果 |
| --- | --- | --- | --- |
| Cluster ID | `0x1F43B676` | `0x1F43B675` | `MatroskaExtractor` 整块跳过 → 回读 **0 个样本** |
| PixelHeight | `0xB1` | `0xBA` | 非规范 ID 被忽略 → 回读 `height = -1` |
| SeekHead / Info.Duration | 缺失 | 必备 | `ID_CUES` 处 `durationUs == TIME_UNSET` → SeekMap 退化为 Unseekable，进度条不可拖 |

**③ 轨道就绪时机**

`MuxSampleDeferral` 原判据是「`endTracks()` 回调即就绪」，但 TS 抽取器在解析完 PMT 就回调
`endTracks()`，**早于**各轨 `format()`；音频轨先出样本就启动 muxer → 真机报「重封装失败：未知轨道号 2」。

**④ 审计报告中已在真机代码上核对通过的条目**

EBML Unsigned Integer 用裸大端（非 VINT）、Cues ID `0x1C53BB6B`、DefaultDuration 挂在 TrackEntry 下、
音频不写 Cue、1 字节 VINT 上限 `0x7E`、`buildDocumentUriUsingTree` 取 parent、`FileChainReader.ends`
存结束偏移、`isAnnexB` 认 3 字节起始码、`skipBuffer = remainder`、`MuxTsChainReader` 逐片懒开 FD —— 
逐条核对确认**已是修复后状态**，本轮未再改动（避免「只改注释不改逻辑」）。

### 3. 实现

**① 新增 `SampleWindowBuffer`（滑动窗口，纯 Kotlin）**

```kotlin
// 按 TrackOutput 契约切窗：end = tail - offset, start = end - size
fun takeSample(size: Int, offset: Int): ByteArray? {
    val end = tail - offset
    val start = end - size
    if (start < head || end > tail) { head = end.coerceIn(head, tail); return null }
    val sample = data.copyOfRange(start, end)
    head = end          // 只丢弃已消费前缀，offset 覆盖的尾部留给下一个样本
    return sample
}
```

`MuxPipeline.SinkTrackOutput` 改为使用它，并顺带消除每个输入块的临时 `ByteArray` 拷贝：
直接 `window.append(data.data, data.position, length)` + `data.skipBytes(length)`。
不受支持的轨道也照常消费窗口（避免缓冲无界增长）。`MuxPipeline.kt` 600 → **597 行**（棘轮：只减不增）。

**② `SimpleMkvMuxer` 补 SeekHead + Info.Duration**

新增固定 26 字节 `SeekHead`（只索引 Cues）与固定 37 字节 `Info`（MuxingApp/WritingApp/Duration），
`Duration` 先写 8 字节占位、`finish()` 用新增的 `patchUint`/`patchFloat` 定宽回填；
同时修正 Cluster ID 与 PixelHeight ID。

**③ `MuxSampleDeferral` 判据改为「已声明轨道全部定轨」**

`expectTrack()`（`ExtractorOutput.track()` 时）+ `onFormatResolved()`（每个 `format()` 无论是否受支持）
配对计数，`resolvedTracks >= declaredTracks` 才放行样本；`finish()` 仍用 `releaseAll()` 兜底。

**④ 审计 P1 / P2 落地**

- 嗅探补 Cookie/UA：`SniffHeaderAugmenter` 只在**进入候选**的请求上调用（先用 `SniffMediaRules.rejectReason` 粗筛），避免每条子资源都跨进程查 Cookie；
- JS Hook：`forMainFrameOnly: false` 覆盖内嵌 iframe 播放器，相对路径按当前页 URL 归一；
- 清空竞态：`SniffController` 引入 `_generation`，在途探测回写前校验，避免写回已清空的列表；
- SAF 目录失效：新增 `hasSaveDirAccess`（校验 `persistedUriPermissions` 的 `isWritePermission`），`DownloadsController.init()` 里失效即回落默认目录；
- 改目录防重入：`pendingSaveDirResult` 被新请求覆盖前先 `error("SAF_SUPERSEDED")` 结清上一个 Dart Future；
- `preview_modal` 动画回调补 `mounted` 判据。

### 4. 验证

| 项 | 结果 |
| --- | --- |
| `flutter analyze` | `No issues found!` |
| `flutter test` | **121/121** |
| `:app:testDebugUnitTest` | **45/45 BUILD SUCCESSFUL**（新增 `SampleWindowBufferTest` 4 条） |
| 真机产物体积 | 9,073,569 B → **9,125,468 B**（+51,899 B，即不再丢弃的边界字节量级） |
| 真机产物样本校验 | 视频样本 **7603/7603** 长度链合法（修复前 6207/7603 越界） |
| Media3 回读（真机产物） | `tracks=2`、`counts={1:7603, 2:11949}`、`video/avc 416x234`、`csd=[30, 9]`、`audio/mp4a-latm csd=[2]`、`seekable=true`、**无异常** |
| 真机播放 | 打开即出画，`00:12 / 08:30` 继续推进（暂停图标正确） |
| 真机拖动 | 拖到 60% → `05:01`，正常出帧、字幕渲染正确（Cues 生效） |
| 关键帧 / Cues 自洽 | 关键帧 50 个，Cues 负载 1088 B（约 50 个 CuePoint），音频 11949 帧均标记 keyframe |

### 5. 边界

- **MP4 输出支路仍未通**：同一源导出 MP4 时 MediaMuxer 在 `stop()` 报 `-1007`，日志为
  `MPEG4Writer: Missing codec specific data / Video track stopped. Status:-1007`，随后
  `MediaMuxer: stop() err: -1007`。该报错在本轮改动前的历史会话里已出现 21 次，属**既有独立缺陷**
  （与本次样本窗口修复无因果关系：MP4 侧同样写出 7603 视频 + 11949 音频缓冲），本轮未修，
  已列为下一项待办；
- 单文件规模：`SimpleMkvMuxer.kt` 507 行、`MuxPipeline.kt` 597 行均超 400 行上限。前者不在
  `AGENTS.md` §4 的存量清单内、但因补 SeekHead/Info 而增长，建议下轮把 EBML 编码原语
  （`writeId`/`writeSize`/`patchUint`/`patchFloat`/`writeElem`）抽到 `EbmlWriter.kt`；
- 视频样本仍按「一个访问单元 = 一个 SimpleBlock」写入，未启用 lacing；对 TS/MP4 源足够，
  但若未来接入打包密度高的源，块数会偏多。

### 6. 回滚

- 样本窗口：删 `SampleWindowBuffer.kt`，`SinkTrackOutput` 恢复 `ByteArrayOutputStream` + 每样本
  `reset()`（即恢复错位行为，仅用于对照定位，不建议线上回滚到该状态）；
- 容器元素：`SimpleMkvMuxer` 把 Cluster ID 改回 `0x1F43B676`、PixelHeight 改回 `0xB1`、删
  `writeSeekHead()` 与 `Info.Duration` 回填即可（产物仍能被部分播放器打开，但 Media3 回读会退化）；
- 轨道时机：`MuxSampleDeferral.isReady` 改回「`endTracks()` 即就绪」；
- 以上三项均无数据迁移，回滚后历史产物不受影响。

---

## 2026-12-06（上午 11:30）· 三项修复：续传速率归零 / 关闭按钮判据 / 浏览数据清理

### 1. 概要

| 项 | 内容 |
| --- | --- |
| 变更类型 | 缺陷修复 ×2（下载速率、关闭按钮）+ 能力新增 ×1（一键清除缓存与浏览记录） |
| 影响范围 | Kotlin 下载引擎 `DownloadEngine.kt`；Flutter 侧 `features/browser/`、`features/settings/`、`core/storage/` |
| 文件变更 | 修改 6 个、新增 2 个、移动 1 个；测试新增 1 个文件 + 1 个用例 |
| 契约影响 | **无**；Channel 方法名/参数/返回结构不变，SQLite 表结构不变 |
| 依赖影响 | **无** |
| 验证 | analyze 0 issue；`flutter test` **115/115**；`:app:testDebugUnitTest` BUILD SUCCESSFUL；真机 3 项全部通过 |
| 产物 | `app-arm64-v8a-release.apk` **9,763,184 B（9.31 MiB）**，较上版 +628 B |

### 2. 问题与根因

**① 暂停→继续后速率恒为 0（实际仍在下载）**

| 环节 | 原逻辑 | 后果 |
| --- | --- | --- |
| `pauseTask` | `activeJobs.remove(id)?.cancel()`，取消是**异步生效**的 | 正卡在 socket 读的旧协程可能晚于 resume 才走到 `finally` |
| `startTaskJob` 的 `finally` | 无条件 `activeJobs.remove(taskId)` + `liveTaskSpeeds.remove(taskId)` + `schedule()` | 旧协程收尾时把**新协程**从 `activeJobs` 摘掉 → `updateLiveSpeeds` 每 300ms 走 `else` 分支清速度，速率永远 0；`schedule()` 还会因找不到占位而**重复排一次下载** |

**② 清空地址栏后「关闭页面」不可点**

按钮可用性绑的是 `urlController.text.isNotEmpty`：用户清空地址准备重输时页面明明还在，按钮却变灰；反过来清空文本不会重建整条顶栏，状态还是滞后的。判据应从「输入框文本」改为「是否已加载页面」。

**③ 缺少清理入口**

设置页没有清除网页缓存与浏览记录的入口；浏览记录只存在于嗅探页的私有实例里，别处无法清空。

### 3. 实现

**① 速率修复**（`DownloadEngine.kt` 843→856）：

- `scope.launch(start = CoroutineStart.LAZY)` + 先入表后 `start()`，协程体必然能看到自己的占位；
- 取 `self = coroutineContext[Job]`，`finally` 改为 `if (activeJobs.remove(taskId, self))`：**只有仍占着任务位的协程才有权收尾**（清速度、清累加器、`schedule()`、推快照）；
- 异常分支同样加身份判断，避免旧协程把已被新协程接管的任务标成 FAILED。

**② 关闭按钮判据**：`browser_top_bar.dart` 新增 `canClosePage`（判据 = 页面状态），`browser_page.dart` 传 `_currentUrl != kBrowserBlankUrl`。

**③ 浏览数据清理**：

- 浏览记录下沉为单一状态源：`browser_history_log.dart` 由 `features/browser/` 移到 `core/storage/`，`DownloadsController` 持有 `browserHistory`（`onChanged` 自动落盘），新增 `clearBrowserHistory()`；嗅探页改用同一实例（`_history` 变 getter），设置页清空即时同步；
- 新增 `browser_cache_cleaner.dart`（8 行）：`InAppWebViewController.clearAllCache(includeDiskFiles: true)`，只清 HTTP/资源缓存，**不动 Cookie/登录态/localStorage 与已下载文件**；失败向上抛，不谎报成功；
- 新增 `storage_maintenance_section.dart`（176 行）：设置页「浏览数据」分组，标题行 + 「网页缓存 · 浏览记录 N 条」+ 44 高的「清除」按钮；二次确认弹框写明范围，成功/失败各有 SnackBar。

**棘轮**：`settings_page.dart` 552→551（新增接线靠压缩同文件既有排版抵消）；`browser_page.dart` 400→397；`DownloadEngine.kt` +13 行为缺陷修复所需。

### 4. 验证

| 项 | 结果 |
| --- | --- |
| `flutter analyze` | No issues found |
| `flutter test` | 115/115（新增 `storage_maintenance_section_test.dart` 4 条 + 顶栏关闭按钮用例 1 条） |
| `:app:testDebugUnitTest` | BUILD SUCCESSFUL（整仓 `testDebugUnitTest` 仍会在 `shared_preferences_android` 插件自身的 Robolectric 用例上失败，与本仓代码无关） |
| 真机：暂停→继续 | 暂停「已暂停 · 24%」→ 继续「20% · 3.0 MB/s」→ 8s 后「33% · 2.9 MB/s」→ 再 10s「49% · 3.3 MB/s」，速率不再归零 |
| 真机：清空地址后关闭 | 清空地址栏（不回车）→ 页面仍在、`×` 仍亮 → 点击后页面空白、按钮置灰 |
| 真机：清理入口 | 设置页显示「浏览记录 1 条」→ 确认框 → SnackBar「已清除网页缓存与浏览记录」→ 变 0 条，嗅探页「浏览记录 (0)」空态同步 |

### 5. 边界

- 续传瞬间「已下载大小」可能回退（例：暂停 113 MB → 继续 92.9 MB）：进度写盘按分片/检查点粒度，续传从最后一个检查点起算，属既有行为，未在本次调整；
- 清理动作不清 Cookie/localStorage，站点登录态保留；如需要「退出所有网站登录」需另加开关；
- 清理期间若嗅探页有 WebView 存活，已加载页面不会自动重载，缓存清理对后续请求生效。

### 6. 回滚

三项彼此独立，可分别回滚：

- 速率：`startTaskJob`（496→521 行）恢复为 `scope.launch {}` + 无条件 `finally` 收尾，无需数据迁移；
- 关闭按钮：`browser_top_bar.dart` 删掉 `canClosePage` 入参、改回 `urlController.text.isNotEmpty`；
- 浏览数据：移除设置页 `StorageMaintenanceSection` 接线与 `storage_maintenance_section.dart` 即可；`browser_history_log.dart` 留在 `core/storage/` 不影响功能（仅位置变化），浏览记录的存储键 `cfg_browser_history` 与数据格式未变，旧版本可直接读回。

---

## 2026-12-06（上午 10:55）· 嗅探页「关闭页面」

### 1. 概要

| 项 | 内容 |
| --- | --- |
| 变更类型 | 能力新增（关闭当前网页，回到空白起始页） |
| 影响范围 | Flutter 侧 `lib/features/browser/`；未触及 Kotlin 原生层 |
| 文件变更 | 修改 4 个（`browser_top_bar.dart`、`browser_page.dart`、`browser_constants.dart`、`test/browser_back_test.dart`） |
| 契约影响 | **无**；无持久化/Channel 变更 |
| 依赖影响 | **无** |
| 验证 | analyze 0 issue；`flutter test` 110/110；真机 4 场景通过 |
| 产物 | `app-arm64-v8a-release.apk` 9,762,556 B（9.31 MiB），较上版 +3,048 B |

### 2. 问题

嗅探页一旦加载过地址就没有「关掉这个页面」的入口：只能退出应用销毁 WebView 才能回到空白起点。想换个站点浏览时，地址栏残留旧地址、网页继续占着内存与网络。

### 3. 实现

**顶栏新增关闭按钮**（`browser_top_bar.dart`）：第二行动作区最左侧，图标 `close`、tooltip「关闭页面」、44×44 热区；地址栏为空时置灰（当时按 `urlController.text.isNotEmpty` 判断，**已于 11:30 条目改为按页面状态判断**），避免在空白页上误点。

**关闭语义用「重建 WebView 实例」实现**（`browser_page.dart`）：

| 做法 | 结果 |
| --- | --- |
| 先试过 `loadUrl('about:blank')` + `clearHistory()` | **真机失败**：空白页导航在途时清栈会被随后提交的记录覆盖，按返回键又退回旧页 |
| 最终：`key: ValueKey(_epoch)` + `_epoch++`、`_web = null` | 旧 WebView 随 Widget 销毁（停加载、历史栈、JS 状态一并归零），新实例从 `about:blank` 开始 |

关闭时同步复位：地址栏清空（显示 hint）、`_loading`/`_canGoBack`/`_canGoForward` 归零、UA 回到手机版（新实例不继承旧 UA 设置）。

**空文档不再显示 `about:blank`**：新增 `kBrowserBlankUrl` 与 `browserUrlBarText(url)`（`browser_constants.dart`），空文档在地址栏显示为空串，靠 `输入网址或搜索关键词` 提示；启动态与关闭态一致。

### 4. 真机验证（MI 9 / A13 / arm64）

| 场景 | 结果 |
| --- | --- |
| 空白页 | 关闭按钮置灰，地址栏显示 hint 而非 `about:blank` |
| 加载页面后 | 按钮高亮；点击后页面空白、地址栏清空、前进/后退置灰、加载条消失 |
| 关闭后按系统返回 | **直接退出到桌面**（不再退回刚关闭的页面）；修复前会回到旧页 |
| 关闭后再输入新地址 | 新 WebView 正常加载、地址栏同步、按钮状态正确 |

### 5. 边界

- 关闭只丢页面，**不清空「嗅探结果」**（结果带着 Referer 仍可下载）；需要清结果用抽屉里的「清空」。
- 关闭同时会丢弃网页内的临时状态（表单、滚动位置、SPA 内存态），与浏览器关闭标签页一致。
- 行为等价于「关闭标签页」而非「清缓存」：Cookie/浏览记录均保留（浏览记录仍可在顶栏时钟入口回访）。

### 6. 回滚

移除顶栏 `onClosePage` 与该按钮、删掉 `_epoch`/`key` 重建逻辑即可；无数据与配置变更。

---

## 2026-12-06（上午 10:40）· 嗅探候选准入：只收视频，不再混入接口与静态资源

### 1. 概要

| 项 | 内容 |
| --- | --- |
| 变更类型 | 缺陷修复（嗅探候选列表噪音）+ 隐性缺陷修复（列表类型标签丢失） |
| 影响范围 | Flutter 侧 `lib/features/browser/`、`lib/core/models/download_models.dart`；未触及 Kotlin 原生层 |
| 文件变更 | 新增 2 个（`sniff_media_rules.dart` + 测试 1）、修改 6 个 |
| 契约影响 | **无**。Channel 名/参数/返回结构未变 |
| 依赖影响 | **无**（纯 Dart 规则 + 注入脚本内联正则） |
| 验证基线 | `flutter analyze` 0 issue；`flutter test` **108/108**（新增 12 条） |

### 2. 问题与根因

**现象**：嗅探列表里出现大量非视频地址，探测全部失败或显示为未知类型。

**根因**（代码级，非猜测）：

| 位置 | 原逻辑 | 后果 |
| --- | --- | --- |
| `SniffJsHook.source` 的 `fetch` 钩子 | `sniff(u,'fetch')` 不带 MIME，而 `sniff` 里是 `if (mime && !looksLikeVideoType(mime)) return;`——没有 MIME 就**直接放行** | 页面每发一次 `fetch()`（`/api/*`、`*.json`）都变成一个候选 |
| 同文件 `XHR.open` | 任意 GET 请求在 `open()` 时就上报，不等响应头 | 同上，接口请求全部入列 |
| `SniffCaptureBridge.recordJs` / `SniffController.capture` | 只丢 `.ts/.m4s` | Dart 侧无兜底，噪音直达列表并占用探测并发（≤5） |

**附带发现**：`SniffItem.copyWith` 漏传 `sourceType`，探测一完成（`copyWith(summary:…)`）类型标签就被清成 `null`——即列表里 `M3U8/MP4` 标签其实一直是丢的。

### 3. 改动明细

**新增 `lib/features/browser/sniff_media_rules.dart`（118 行）**——单一准入口径，返回 `null` 表示准入，否则返回丢弃原因：

| 判定顺序 | 条件 | 结果 |
| --- | --- | --- |
| 1 | 非 `http(s)` | 丢弃「非 HTTP(S) 资源」 |
| 2 | 后缀 `.ts/.m4s` | 丢弃「HLS 分片」 |
| 3 | MIME 命中 `video/*`、`mpegurl`、`matroska`、`mp2t`、`dash+xml`、`quicktime` | 准入 |
| 4 | MIME 是 `audio/*` | 丢弃「音频流」 |
| 5 | MIME 为 `octet-stream` 等通用类型且后缀是媒体 | 准入（CDN 常见错标） |
| 6 | 其余非空 MIME（如 `text/html`） | 丢弃「MIME 非视频」（软 404） |
| 7 | 后缀命中播放列表（`m3u8/m3u/mpd`）或视频容器（`mp4/m4v/mkv/webm/mov/flv/f4v/3gp/3g2/avi/wmv/mpg/mpeg/ogv/rmvb/rm/vob/asf`） | 准入 |
| 8 | 后缀是音频 / 静态资源（`js/css/json/png/woff…`） | 丢弃 |
| 9 | 有其他非媒体后缀 | 丢弃「非视频后缀」 |
| 10 | 无后缀、无 MIME，**且来自 `<video>/<source>`** | 准入（元素上下文可信） |
| 11 | 无后缀、无 MIME、其余来源 | 丢弃「无后缀且无媒体 MIME」 |

**注入脚本（`sniff_js_hook.dart`，177→203 行）**：内联同一套正则（`RE_PLAYLIST/RE_VIDEO/RE_SEGMENT/RE_AUDIO/RE_ASSET`）；`fetch` 改为「后缀是媒体立即报；否则等响应头 `Content-Type` 确认」——`p.then(...).catch(()=>{})` 只旁挂监听、返回值不变；`XHR` 的 `open` 不再盲报，交由 `load` 的响应头判定；`<video>/<source>` 的 `src` 传 `trust` 允许无后缀。

**Dart 侧**：`recordNative/recordJs` 统一走 `rejectReason`，并只对「看着像媒体却被丢弃」的请求写调试流水（普通接口/静态资源不刷 300 条环形缓冲）；`SniffController.capture` 落表前兜底同一判定；`isSegmentUrl` 与 `inferSourceTypeFromUrl` 改为共用规则表（后者覆盖 webm/flv/mov… 等容器）。

**顺带修复**：`SniffItem.copyWith` 补传 `sourceType`。

### 4. 验证

| 项 | 结果 |
| --- | --- |
| `flutter analyze` | `No issues found!` |
| `flutter test` | 108/108 通过（新增 `test/sniff_media_rules_test.dart` 12 条） |
| 注入脚本语法 | Node 解析通过（6,181 字符） |
| 仿真页面（6 次 fetch + 1 次 XHR GET，含 3 个接口、1 个 `.js`、1 个 m3u8、1 个无后缀流） | 改动前按代码逻辑为全部上报；改动后**仅 2 条**上报（`master.m3u8` 后缀命中、`/stream/abc` 响应头命中） |

### 5. 行为边界

- m3u8 仍是一等目标（播放列表准入）；若「清单页也不想看到」需另加开关，本轮未做。
- 无后缀直出流只在「响应头明确是视频」或「来自 `<video>` 元素」时保留，纯猜测不再准入。
- 未重新出包（纯 Dart 改动、无依赖变化），APK 体积基线仍为 9,759,508 B。

### 6. 回滚

删除 `sniff_media_rules.dart` 并把 `recordNative/recordJs/capture` 恢复为「只丢 `.ts/.m4s`」即可；无数据库/配置/Channel 变更，回滚无迁移成本。

---

## 2026-12-06（晚 09:26）· 跨站跳转二次确认

### 1. 概要

| 项 | 内容 |
| --- | --- |
| 变更类型 | 能力新增 1 项（跨站跳转确认）+ 设置项 1 个（默认开启） |
| 影响范围 | 仅 Flutter 侧 `lib/features/browser/`、`lib/features/settings/`、`lib/core/`、`lib/features/downloads/`；未触及 Kotlin 原生层 |
| 文件变更 | 新增 8 个（Dart 5 + 测试 3）、修改 4 个 |
| 契约影响 | **无**。`MethodChannel` / `EventChannel` / `LosslessRemuxer.exportTask` 未变；`SharedPreferences` 新增键 `cfg_confirm_cross_site`（默认 `true`） |
| 依赖影响 | **无** |
| 验证基线 | MI 9（`cepheus`）/ Android 13 / arm64-v8a / 手势导航 |
| 产物 | `app-arm64-v8a-release.apk` 9,759,508 B（9.31 MiB），较上版 +8,044 B |

### 2. 需求与判定口径

**需求**：嗅探页要跳转的地址与当前访问域名不一致时，先弹框确认；设置里给总开关，默认开启。

**「域名一致」的口径**（`CrossDomainGuard.siteKeyOfUrl`）：

| 输入 | 站点键 | 说明 |
| --- | --- | --- |
| `https://m.baidu.com/s?wd=1` | `baidu.com` | 子域归并，站内跳子域不打断浏览 |
| `https://v.qq.com/x` | `qq.com` | 同上 |
| `https://news.sina.com.cn/` | `sina.com.cn` | 多段公共后缀取最后三段 |
| `http://192.168.1.10:8080/x` | `192.168.1.10` | IP 整体比较 |
| `http://localhost:3000/` | `localhost` | 单段主机整体比较 |
| `about:blank` / `intent://…` | `null` | 非 http(s) 不参与判定 |

未知后缀按最后两段处理：宁可把两个站点判成同站（少弹框），也不把同站判成跨站（频繁打扰）。

**何时不问**：① 开关关闭；② 当前页面停在空文档时的首个导航；③ 同站；
④ 本次会话已访问过的站点（前进/后退、回访不被挡）；⑤ 用户显式发起的导航（地址栏输入、点浏览记录、切 UA）。
**被拒绝过的站点不记入"已访问"**，下次再点仍会询问。

### 3. 为什么接两条入口

| 入口 | 覆盖场景 | 拒绝时的效果 |
| --- | --- | --- |
| `shouldOverrideUrlLoading` | 用户点击链接、表单提交 | 返回 `CANCEL`，页面**根本不加载**；插件在 Java 侧先拦截、等 Dart 返回 ALLOW 后才 `loadUrl`（`InAppWebViewClient.onShouldOverrideUrlLoading`），所以可以安全地 `await` 弹框 |
| `onLoadStart` 兜底 | JS `location` 跳转、`<meta refresh>`、302 重定向 | 主文档已开始加载，只能 `goBack()`；无历史则落回 `about:blank` |

多个导航可能并发到达（302 链），所有决策走同一条串行队列，避免同时弹两个框、也避免第二个导航在用户回答前被静默放行。

### 4. 改动明细

| 文件 | 类型 | 行数 | 改动要点 |
| --- | --- | --- | --- |
| `lib/features/browser/cross_domain_guard.dart` | 新增 | 109 | 纯 Dart 判定：站点键解析（含多段后缀 / IP / 单段 host）、会话已访问集合、`check(target, userInitiated)` |
| `lib/features/browser/cross_domain_dialog.dart` | 新增 | 195 | `showCrossDomainPrompt`：当前站点 / 目标站点 / 完整地址 / 关闭提示，取消—继续两按钮均 44 高 |
| `lib/features/browser/browser_navigation_gate.dart` | 新增 | 109 | 协议白名单 + 跨站确认 + 串行队列；`onNavigation` / `onDocumentStart` / `allowExplicit` |
| `lib/features/settings/settings_group.dart` | 新增 | 96 | 把 `settings_page.dart` 里私有的分组标题 / 分组容器 / 开关行提升为公共组件 |
| `lib/features/settings/browser_settings_section.dart` | 新增 | 39 | 「嗅探浏览器」分组 + 跨站跳转开关 |
| `lib/features/browser/browser_page.dart` | 修改 | 378 → 390 | 接线 `_navGate`；`onLoadStart` 改 async 并接兜底；`shouldOverrideUrlLoading` 收敛为一行委托；地址栏与浏览记录入口标记为显式导航 |
| `lib/features/settings/settings_page.dart` | 修改 | 630 → 552 | 私有分组组件迁出（改用 `SettingsGroupLabel/Surface`），新增「嗅探浏览器」分组引用；**净减 78 行** |
| `lib/features/downloads/downloads_controller.dart` | 修改 | 220 → 234 | `confirmCrossSiteNavigation` getter + `setConfirmCrossSiteNavigation`（先 `notifyListeners` 再落盘） |
| `lib/core/storage/app_settings_store.dart` | 修改 | 117 → 125 | `loadConfirmCrossSiteNavigation`（缺省 `true`）/ `saveConfirmCrossSiteNavigation` |
| `test/cross_domain_guard_test.dart` | 新增 | 112 | 13 条：站点键 4 + 决策 9 |
| `test/cross_domain_prompt_test.dart` | 新增 | 193 | 8 条：弹框 2 + 闸门 6 |
| `test/app_settings_store_test.dart` | 新增 | 28 | 2 条：默认开启 / 读写往返 / 已有配置不被覆盖 |

### 5. 行为对照

| 场景 | 改前 | 改后 |
| --- | --- | --- |
| 点击指向其它站点的链接 | 直接跳走 | 弹框；取消则停留原页 |
| JS / 302 跳到其它站点 | 直接跳走 | 弹框；取消则回退上一页 |
| 同站子域互跳（`www` ⇄ `m`） | 直接跳 | 直接跳（不询问） |
| 前进 / 后退 | 直接跳 | 直接跳（会话内访问过的站点不问） |
| 地址栏输入新站点 | 直接跳 | 直接跳（用户明确意图） |
| 点浏览记录 / 切 UA 后重载 | 直接跳 | 直接跳 |
| 非 http(s) 协议（`baiduboxapp://`） | 记流水并拦截 | 同左，仍拦；不弹框 |
| 设置开关关闭 | — | 一律直接跳转，立即生效 |

### 6. 验证

| 项 | 结果 |
| --- | --- |
| `flutter analyze` | `No issues found!` |
| `flutter test` | **96/96**（新增 23 条） |
| Release 构建 | 成功，`app-arm64-v8a-release.apk` 9,759,508 B（9.31 MiB），< 18 MB 红线 |
| 真机 · 跨站弹框 | `example.com` → 点「Learn more」→ 弹框：当前站点 `example.com`、目标站点 `iana.org`、地址 `https://iana.org/help/example-domains` |
| 真机 · 取消 | 弹框关闭，地址栏仍 `https://example.com/`，页面回滚到原位 |
| 真机 · 继续 | 跳到 `https://www.iana.org/help/example-domains`（302 后同站，无二次弹框） |
| 真机 · 后退 | 从 `www.iana.org` 后退回 `example.com`，无弹框 |
| 真机 · 关闭开关 | 设置 → 嗅探浏览器关闭后，`example.com` 点同一链接直接跳到 iana.org，无弹框 |
| 真机 · 持久化 | 强杀重启后开关状态保持（关→关、开后→开） |
| 真机 · 同站放行 | `www.iana.org` 内点「Root Zone Management」直接跳转，无弹框 |

本轮未改 Kotlin，故未跑原生单测。

### 7. 兼容性与回滚

- 契约零变更；未新增依赖；未改数据库结构。
- 回退：把 `settings_page.dart` 里的 `BrowserSettingsSection(...)` 与 `browser_page.dart` 的 `_navGate` 接线删除即可，`CrossDomainGuard` 等新文件可一并移除；`cfg_confirm_cross_site` 键残留不影响运行（读取缺省为 `true`）。

### 8. 已知限制

- `onLoadStart` 兜底路径在拒绝时会先渲染一帧目标页再回退（WebView 无法在主文档开始加载前拦下 JS/302）。
- 「已访问站点不再询问」是会话级策略：同一会话内同意过一次的站点，再点其链接不会重复弹框；结束进程后重新计数。
- 站点判定是近似 PSL，只收录 16 个常见多段后缀；小众后缀会把两个不同站点判为同站（偏宽松）。
- 弹框取消无"以后不再询问该站点"选项，只能整体关开关。

### 9. 测试附录

| 文件 | 用例 |
| --- | --- |
| `cross_domain_guard_test.dart` | 子域归并 / 多段后缀 / IP 与单段 host / 非 http(s) 返回 null；空页首跳放行 / 同站不询问 / 首次跨站询问 / 拒绝后仍询问 / 开关关闭放行 / 显式导航记入已访问 / 后退免询问 / 空文档不污染站点 / 非 http 目标不参与 |
| `cross_domain_prompt_test.dart` | 弹框文案与两端站点 / 来源为空回落 `—` / 继续返回 true；闸门：外部协议拦截 / 同站放行 / 跨站取消阻止 / 跨站继续放行且记住站点 / 开关关闭放行 / 显式导航绕过 |
| `app_settings_store_test.dart` | 缺省为开启 / 写入关闭后往返一致（含重新打开 store）/ 已有配置不被默认值覆盖 |

---

## 2026-12-06（深夜）· 嗅探页滚动条消除 + 浏览记录

### 1. 概要

| 项 | 内容 |
| --- | --- |
| 变更类型 | 缺陷修复 1 项（滚动条）+ 能力新增 1 项（浏览记录） |
| 影响范围 | 仅 Flutter 侧 `lib/features/browser/`、`lib/core/`、`lib/shared/`，未触及 Kotlin 原生层 |
| 文件变更 | 新增 7 个（Dart 5 + 测试 2）、修改 6 个 |
| 契约影响 | **无**。`MethodChannel` / `EventChannel` / `LosslessRemuxer.exportTask` 未变；`SharedPreferences` 仅新增键 `cfg_browser_history` |
| 依赖影响 | **无** |
| 验证基线 | MI 9（`cepheus`）/ Android 13 / arm64-v8a / 手势导航 |
| 产物 | `app-arm64-v8a-release.apk` 9,751,464 B（9.30 MiB），较上版 +9,928 B |

### 2. 问题与根因

| # | 用户可见现象 | 根因 | 修复位置 |
| --- | --- | --- | --- |
| 1 | 嗅探页停在空白起始页时，双击会冒出横向和纵向滚动条 | `about:blank` 没有 viewport meta，WebView 先按 980px 宽布局再缩放适配（实测 `visualViewport.scale ≈ 0.400`），页面天然横向溢出约 2.5 倍；双击一旦触发缩放，横向与纵向可滚范围同时成立，系统把两条滚动条一并画出。原设置用的是默认 `SCROLLBARS_INSIDE_OVERLAY` 且未关闭滚动条 | 新增 `browser_web_settings.dart`，统一收敛 WebView 设置 |
| 2 | （需求）浏览器没有访问历史，也清不掉 | 从未记录页面访问，`AppSettingsStore` 也没有对应键 | 新增浏览记录模型 + 持久化 + 面板 |

### 3. 改动明细

| 文件 | 类型 | 行数 | 改动要点 |
| --- | --- | --- | --- |
| `lib/features/browser/browser_web_settings.dart` | 新增 | 43 | `buildBrowserSettings` / `applyBrowserDarkSettings`：隐藏横纵滚动条、`SCROLLBARS_OUTSIDE_OVERLAY`、`overScrollMode: never`、关屏幕缩放控件、保留 `supportZoom` |
| `lib/core/models/browser_history_entry.dart` | 新增 | 72 | `BrowserHistoryEntry`（url/title/visitedAt）+ JSON 编解码，坏数据降级空列表 |
| `lib/features/browser/browser_history_log.dart` | 新增 | 109 | 去重置顶、200 条上限、只收 `http/https`、标题回填、单删/清空、变更回调 |
| `lib/features/browser/browser_history_sheet.dart` | 新增 | 242 | 底部弹层：计数 + 清空 + 逐条删除 + 点击回访 + 空态 |
| `lib/features/browser/browser_capture_handlers.dart` | 新增 | 53 | 把 JS/原生/console 三路 WebView 回调适配到 `SniffCaptureBridge`，为 `browser_page.dart` 腾出行数额度 |
| `lib/features/browser/browser_page.dart` | 修改 | 394 → 378 | 接入历史记录（`onLoadStart` 记访问、`onLoadStop` 回填标题、`onUpdateVisitedHistory` 记 SPA 跳转）、历史入口、WebView 设置改用新模块、回调适配迁出 |
| `lib/features/browser/browser_top_bar.dart` | 修改 | 234 → 243 | 第二行新增「浏览记录」时钟按钮（44×44） |
| `lib/core/storage/app_settings_store.dart` | 修改 | 108 → 117 | `loadBrowserHistory` / `saveBrowserHistory`（键 `cfg_browser_history`） |
| `lib/shared/widgets/app_icons.dart` | 修改 | 283 → 289 | 新增 `AppIconKind.clock`（圆 + 时分针，1.75px） |
| `lib/shared/utils/formatters.dart` | 修改 | 77 → 101 | `formatRelativeTime`：刚刚 / N 分钟前 / N 小时前 / 昨天 / M 月 D 日 / 全日期 |
| `test/browser_history_log_test.dart` | 新增 | 111 | 8 条：去重置顶、非网页过滤、上限截断、标题回填、单删清空、标题回落域名、JSON 往返与坏数据 |
| `test/browser_history_sheet_test.dart` | 新增 | 83 | 4 条：空态、标题/域名回落、点击回调、删除与清空刷新 |
| `test/formatters_and_models_test.dart` | 修改 | 106 → 123 | 追加 `formatRelativeTime` 分档用例 |

#### 3.1 滚动条为什么这样修

只调 `scrollBarStyle` 不够：`about:blank` 的横向溢出是布局阶段就存在的（980px vs 392 CSS px 视口），滚动条是"可滚范围 > 视口"的结果。因此三件事一起做：

1. `verticalScrollBarEnabled / horizontalScrollBarEnabled = false` —— 从源头不再绘制滚动条；
2. `scrollBarStyle = SCROLLBARS_OUTSIDE_OVERLAY` —— 若将来恢复显示，也走浮层不挤压页面；
3. `overScrollMode = never` —— 去掉拖到尽头的边缘拉伸光晕。

`supportZoom` 保持 `true`，只关掉屏幕 ± 控件（`displayZoomControls` / `builtInZoomControls`）：双击/双指缩放是移动浏览器（含 Chrome）的默认习惯，不属于本次要砍的功能。

#### 3.2 浏览记录的数据模型

```text
onLoadStart(url)          → record(url)            仅 http/https，去重置顶
onLoadStop               → updateTitle(url, title) 标题晚到，回填不重排
onUpdateVisitedHistory   → record(url)             SPA/hash 路由算新访问；isReload 跳过
log 变更 → onChanged → AppSettingsStore.saveBrowserHistory（不 await，写盘失败不打断浏览）
```

上限 200 条，超出从尾部丢弃最旧；`about:blank` / `file:` / `data:` 不入库。历史与「嗅探结果」刻意分开放：前者是访问过的页面，后者是本次会话捕获的媒体资源，混在一个列表里两个语义会互相污染。

### 4. 行为变更对照

| 场景 | 改前 | 改后 |
| --- | --- | --- |
| 空白页双击 | 出现横向 + 纵向滚动条 | 无滚动条 |
| 长页面滚动 | 右侧出现系统滚动条 | 无滚动条，滚动行为不变 |
| 拖到页面尽头 | 边缘拉伸/光晕 | 无 |
| 屏幕缩放控件 | 不显示（默认已关） | 不显示（显式关闭） |
| 双指/双击缩放 | 可用 | 仍可用 |
| 打开网页 | 无任何记录 | 写入浏览记录，标题稍后回填 |
| 查看历史 | 无入口 | 顶栏时钟按钮 → 底部面板，计数 + 列表 |
| 历史条目 | — | 点击回访；单条删除；整体清空 |
| 历史持久化 | — | 重启 App 后仍在 |

### 5. 验证

| 项 | 结果 |
| --- | --- |
| `flutter analyze` | `No issues found!` |
| `flutter test` | **73/73**（新增 13 条：历史 8 + 面板 4 + 相对时间 1） |
| Release 构建 | 成功，`app-arm64-v8a-release.apk` 9,751,464 B（9.30 MiB），低于 18 MB 红线 |
| 真机 · 滚动条 | 空白页双击后连拍两帧，左右边缘最大亮度 137（背景值），无滚动条；`m.baidu.com` 滚动同时截屏，边缘同样无亮像素 |
| 真机 · 缩放基线 | 用 WebView 调试协议读 `visualViewport.scale`，空白页为 **0.4004**（980px 布局缩放适配），证实横向溢出根因 |
| 真机 · 历史 | 两次访问后面板显示 `浏览记录 (2)`，标题与 `域名 · 刚刚` 正确；点击条目回到对应页面；重启 App 后两条仍在且顺序正确；单删降至 (1)；清空后 (0) 且按钮置灰、显示空态 |

> 未跑原生单测：本轮未改任何 Kotlin 代码。

### 6. 兼容性与回滚

- 契约零变更；`SharedPreferences` 只新增 `cfg_browser_history`，旧版本读到未知键无影响，新版本读到缺失键返回空列表。
- 滚动条：把 `browser_web_settings.dart` 里三项（滚动条 / scrollBarStyle / overScrollMode）去掉即回到旧观感。
- 历史：删掉顶栏按钮与 `_history` 接线即可；数据键独立，不影响嗅探过滤规则等既有配置。

### 7. 已知限制

1. 历史暂不支持搜索与按日期分组，200 条以内靠滚动找。
2. 去重键是完整 URL（含 query 与 hash），同一页面不同 hash 会各占一条。
3. 清空是即时生效、无撤销（与「清空嗅探结果」语义一致）。
4. 历史面板只做单条删除，没有滑动删除手势。
5. 没有"隐私模式"开关，需要不落记录时只能事后清空。

### 8. 测试附录

| 用例 | 断言 |
| --- | --- |
| 新访问插到最前，只收 http/https | `about:blank` / `file:` 被丢弃，`http` 在前 `https` 在后 |
| 同一 URL 再访问只保留一条并置顶 | 长度仍为 2，首条为刚访问项，`visitedAt` 更新 |
| 已在最前且标题未变 | 返回 `false`、`onChanged` 不触发，但时间已更新 |
| 超过上限截断最旧记录 | `maxEntries=3` 时保留最新 3 条 |
| 标题回填 | 空标题/未知 URL 返回 `false`；命中条目返回 `true` 且标题更新 |
| 删除与清空返回值 | 不存在返回 `false`；存在返回 `true`；空列表 `clear()` 返回 `false` |
| `displayTitle` 回落域名 | 标题为空时返回 `host` |
| JSON 往返与坏数据 | 往返字段一致；`null` / 非法 JSON / 对象 / 缺 url 都降级为空 |
| 面板空态 | 显示引导文案，清空按钮 `onPressed == null` |
| 面板列表 | 标题正常显示，无标题条目回落域名 |
| 面板点击 | 回调收到对应 URL |
| 面板删除与清空 | 计数从 2 → 1 → 0，`history.length` 同步 |

---

## 2026-12-06（夜）· 嗅探页系统返回改为网页回退

### 1. 概要

| 项 | 内容 |
| --- | --- |
| 变更类型 | 缺陷修复 1 项（用户反馈）+ 连带改善 2 项（顶栏置灰、常量下沉） |
| 影响范围 | 仅 Flutter 侧 `lib/features/browser/` 与 `lib/app.dart`，未触及 Kotlin 原生层 |
| 文件变更 | 新增 4 个（Dart 3 + 测试 1）、修改 3 个 |
| 契约影响 | **无**。`MethodChannel` / `EventChannel` / `LosslessRemuxer.exportTask` 未变 |
| 依赖影响 | **无** |
| 验证基线 | MI 9（`cepheus`）/ Android 13 / arm64-v8a / 手势导航（`navigation_mode=2`） |
| 产物 | `app-arm64-v8a-release.apk` 9,741,536 B（9.29 MiB），较上版 +580 B |

### 2. 问题与根因

| # | 用户可见现象 | 根因 | 修复位置 |
| --- | --- | --- | --- |
| 1 | 嗅探页从左缘往回滑（Android 返回手势），应用直接退出，且下次进入地址栏是空的 | 嗅探页没有任何返回拦截。它挂在根路由的 `IndexedStack` 里，系统返回直接 pop 根路由 → Activity 结束；WebView 随 Activity 销毁，重进自然是 `about:blank` | 新增 `PopScope` 于 `browser_page.dart` |
| 2 | （连带）同一拦截不能误伤其它 Tab | `IndexedStack` 会保活嗅探页，若 `PopScope.canPop` 恒为 false，下载页/设置页的返回键也会被吞掉 | `BrowserPage.isActive` + `resolveBrowserBackIntent` |
| 3 | （连带）顶栏后退/前进在无历史时仍是亮的，点了没反应 | 顶栏不知道 `canGoBack / canGoForward` | `browser_top_bar.dart` 增加置灰态 |

### 3. 改动明细

| 文件 | 类型 | 行数 | 改动要点 |
| --- | --- | --- | --- |
| `lib/features/browser/browser_back_policy.dart` | 新增 | 20 | 纯函数 `resolveBrowserBackIntent`：`tabActive && canGoBack` → 网页回退，否则退出应用 |
| `lib/features/browser/webview_unavailable.dart` | 新增 | 32 | 把原 `browser_page.dart` 内的占位组件迁出，腾出行数额度 |
| `lib/features/browser/browser_constants.dart` | 新增 | 27 | 桌面/手机 UA 与 `kInAppSchemes` 下沉（注释原样保留） |
| `lib/features/browser/browser_page.dart` | 修改 | 378 → 394 | `PopScope` 拦截、`_canGoBack/_canGoForward` 状态、`_refreshHistory`、`_onSystemBack`、`isActive` 入参 |
| `lib/features/browser/browser_top_bar.dart` | 修改 | 221 → 234 | 新增 `canGoBack/canGoForward`，不可用时图标降到 45% 透明度并置 `onPressed: null` |
| `lib/app.dart` | 修改 | 141 → 145 | 向 `BrowserPage` 传 `isActive: _tabIndex == 1` |
| `test/browser_back_test.dart` | 新增 | 84 | 3 条策略单测 + 2 条 Widget 测试 |

`browser_page.dart` 改动后 394 行，仍在 400 行上限内；为此把占位组件与 UA 常量迁到独立文件，没有突破规模约束。

#### 3.1 返回决策

```text
系统返回 / 左缘手势
        │
        ├─ 抽屉、调试页等上层路由 → 系统默认先弹掉（PopScope 不介入）
        └─ 嗅探页在最前
               ├─ 有上一页 → web.goBack()，地址栏随历史同步
               └─ 无上一页 → SystemNavigator.pop() 退出应用
```

`canPop` 取 `!(isActive && canGoBack)`：有历史时才拦截，其余情况把返回交还系统，
不改变"下载页按返回即退出"的既有行为。

#### 3.2 历史可用性同步

`canGoBack/canGoForward` 在 `onLoadStop` 与 `onUpdateVisitedHistory` 两个回调里刷新
（后者覆盖 SPA/hash 路由，前者覆盖首次加载），顶栏按钮与返回决策共用同一份状态，
避免"按钮亮着但回不去"的错位。

### 4. 行为变更对照

| 场景 | 改前 | 改后 |
| --- | --- | --- |
| 嗅探页有上一页时左滑 | 退出应用，地址清空 | 回到上一页，地址栏同步，前进按钮转为可用 |
| 嗅探页无上一页时左滑 | 退出应用 | 退出应用（不变） |
| 下载/设置页左滑 | 退出应用 | 退出应用（不被嗅探页拦截） |
| 抽屉打开时左滑 | 关抽屉（路由栈） | 关抽屉，网页不后退（不变） |
| 顶栏后退/前进 | 始终可点，无历史时无反馈 | 无历史时置灰不可点 |
| 调试页返回 | 返回嗅探页 | 不变 |

### 5. 验证

| 项 | 命令/方式 | 结果 |
| --- | --- | --- |
| 静态分析 | `flutter analyze` | `No issues found!` |
| Dart 测试 | `flutter test` | **60/60 通过**（新增 5 条） |
| 构建 | `flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols` | 成功 |
| 体积红线 | `app-arm64-v8a-release.apk` | 9,741,536 B（9.29 MiB）≤ 18 MB |
| 真机 1 | `m.baidu.com` → `m.sm.cn` 后左缘手势 | 回到 `https://m.baidu.com/`，应用留在前台，地址栏保留 |
| 真机 2 | 再次左缘手势 | 回到 `about:blank`，后退按钮转为置灰 |
| 真机 3 | 无历史时左缘手势 | 退出到桌面（预期回退，未改变语义） |
| 真机 4 | 下载 Tab 左缘手势 | 正常退出，未被嗅探页吞掉 |
| 真机 5 | 抽屉打开时左缘手势 | 仅关闭抽屉，页面仍是 `m.baidu.com` |

> 真机手势用 `adb shell input swipe 2 1200 660 1200 200` 模拟（设备为手势导航），
> 每次以 `dumpsys window | grep mCurrentFocus` 确认前台 Activity。

### 6. 兼容性与回滚

- **向后兼容**：`BrowserTopBar` 新增的两个参数都有默认值 `true`，既有调用点与测试不受影响；
  `BrowserPage.isActive` 默认 `true`。
- **回滚**：去掉 `browser_page.dart` 里的 `PopScope` 包裹与三个新文件引用即可恢复原行为，
  无状态迁移、无数据格式变更。

### 7. 已知限制

- 无上一页时仍然直接退出应用，未改为"切回下载 Tab"——保持与 Android 浏览器一致的心智；
- `canPop: false` 期间 Android 14 的预测性返回预览动画不会展开（拦截在手势结束时判定），
  这是 `PopScope` 的固有行为；
- Widget 测试环境没有 WebView 平台实现，顶栏后退/前进恒为置灰，历史分支只在真机验证。

### 8. 测试附录（`test/browser_back_test.dart`）

| # | 用例 | 断言 |
| --- | --- | --- |
| 1-3 | `resolveBrowserBackIntent` 三分支 | 前台+有历史→网页回退；前台+无历史→退出；非前台→退出 |
| 4 | 嗅探 Tab 无历史 | `PopScope.canPop` 为 true，顶栏后退按钮 `onPressed == null` |
| 5 | 切到下载 Tab 后 | 保活的嗅探页 `PopScope.canPop` 仍为 true（不吞返回） |

---

## 2026-12-06（晚）· 过滤规则样式优化 + 启动图标替换

### 1. 概要

| 项 | 内容 |
| --- | --- |
| 变更类型 | UI 优化 1 项（用户反馈）、品牌资产替换 1 项（用户反馈）、连带样式统一 1 项 |
| 影响范围 | Flutter `lib/features/settings/`、`lib/features/browser/sniff_drawer.dart`、`lib/shared/widgets/`；Android `res/` 图标资源与 `AndroidManifest.xml` |
| 文件变更 | 新增 18 个（Dart 2 + 测试 1 + 生成脚本 1 + 矢量/自适应图标 4 + mipmap PNG 10）、修改 3 个 |
| 契约影响 | **无**。`MethodChannel` / `EventChannel` / `LosslessRemuxer.exportTask` 未变，未改原生业务代码 |
| 依赖影响 | **无**。图标由本地 Pillow 脚本离线生成，未引入 `flutter_launcher_icons` |
| 验证基线 | MI 9（`cepheus`）/ Android 13 / arm64-v8a / 深色 + 浅色双主题实测 |
| 产物 | `app-arm64-v8a-release.apk` 9,740,956 B（9.29 MiB），较上版 +61,356 B |

### 2. 问题与根因

| # | 用户可见现象 | 根因 | 修复位置 |
| --- | --- | --- | --- |
| 1 | 设置页「嗅探关键字过滤规则」里开关与删除按钮"太过突兀"，整段不像一个列表 | 规则行直接用了框架默认 Material `Switch`（实测 **52×32dp / 143×89px**，深色下白圈 + 灰轨道）与默认 `IconButton`，两者视觉重量都远超 15px 正文；行间只有 6px 空隙、无分隔线，规则不成为"组" | `settings_page.dart` `_FilterRuleEditor` → 新文件 `filter_rule_section.dart` |
| 2 | 桌面图标仍是 Flutter 默认蓝色「F」 | 从未替换 `android/app/src/main/res/mipmap-*/ic_launcher.png`，也没有自适应图标（API 26+）与 `roundIcon` | `res/mipmap-*`、`res/drawable`、`res/mipmap-anydpi-v26`、`AndroidManifest.xml` |
| 3 | （连带）同一页面里「仅 Wi-Fi 下载 / 优先 H.265」仍是 Material 大开关，与新版规则行不同款 | 开关是页面内各自独立实现的，没有可复用的语义化组件 | 新增 `lib/shared/widgets/app_toggle.dart`，三处统一 |

### 3. 改动明细

| 文件 | 类型 | 行数 | 改动要点 |
| --- | --- | --- | --- |
| `lib/shared/widgets/app_toggle.dart` | 新增 | 73 | 38×22dp 紧凑开关，44×44 命中区，语义色 + 160ms 过渡 |
| `lib/features/settings/filter_rule_section.dart` | 新增 | 194 | 过滤规则区独立组件：计数、行分隔线、空态提示、新增输入行 |
| `lib/features/settings/settings_page.dart` | 修改 | 740 → 630 | 删除 `_FilterRuleEditor`（-110 行），改调 `FilterRuleSection`；`_SwitchRow` 改用 `AppToggle` |
| `lib/features/browser/sniff_drawer.dart` | 修改 | 383 → 377 | `_SwitchChip` 去掉 `FittedBox` 缩放 `Switch`，统一为 `AppToggle` |
| `test/filter_rule_section_test.dart` | 新增 | 127 | 5 条用例：空态、计数、开关切换、删除、两种添加路径 |
| `tools/gen_app_icon.py` | 新增 | 121 | 1024px 母版 → 5 密度 PNG（方形 + 圆形）+ 预览板，可重复生成 |
| `res/drawable/ic_launcher_background.xml` | 新增 | 26 | 自适应图标背景：45° 品牌渐变 `#2E6CFF → #0D36B8` |
| `res/drawable/ic_launcher_foreground.xml` | 新增 | 18 | 自适应图标前景：白色下载箭头 + 落地托盘，缩放系数 0.0755，最大半径 32.4dp 落在 66dp 安全圈内 |
| `res/mipmap-anydpi-v26/ic_launcher(_round).xml` | 新增 | 各 6 | 自适应图标声明，含 Android 13 `<monochrome>` 主题图标层 |
| `res/mipmap-{m,h,xh,xxh,xxxh}dpi/ic_launcher(_round).png` | 新增 | 10 个 | API 24–25 回退位图，48/72/96/144/192px |
| `AndroidManifest.xml` | 修改 | +1 | 补 `android:roundIcon="@mipmap/ic_launcher_round"` |

单文件均 ≤ 400 行。`settings_page.dart` 属存量超限文件（740 行），本次按「只减不增」交出 -110 行，
新增功能全部落在新文件里。

#### 3.1 `AppToggle`：为什么是 38×22dp

Material `Switch` 在 440dpi 下实测 143×89px，而同一行的正文只有 15sp，开关比文字大三倍多，
这是"突兀"的主要来源。新组件把轨道收到 38×22dp（≈104×60px，约为原来的 0.55 倍宽），
但**命中区仍是 44×44dp**，不牺牲可点击性：

- 关闭态：轨道 `bgSecondary` 填充 + `borderHairline` 1px 描边 + `textMuted` 圆点；
- 开启态：轨道 `accent` 实心 + `onAccent` 圆点；
- 160ms `easeOut` 位移与配色过渡，`Semantics(toggled:)` 已标注，TalkBack 可读。

#### 3.2 `FilterRuleSection`：把"两条规则"变成一个列表

- 标题右侧新增 `N 条 · M 启用` 计数（`tabular` 等宽数字），不用展开也能知道规则生效情况；
- 规则行统一 52dp 行高，行间用 `1px` 发丝线分隔（不再是 6px 空隙），关键字关闭时降为 `textMuted`；
- 删除按钮图标由 18 缩到 16 并降到 `textMuted`，命中区仍 44×44，右缘对齐页面 16dp 网格，
  与下方「添加」按钮右边缘齐平（真机实测同一列）；
- 无规则时显示空态提示（"暂无排除规则，命中即屏蔽" / "暂无包含规则，添加后仅展示命中资源"），
  避免空区块只剩一个输入框；
- 输入框支持回车提交（`textInputAction.done`），减少一次点击。

#### 3.3 图标：母版 + 自适应双轨

```text
tools/gen_app_icon.py     1024px 母版（PIL，4× 超采样抗锯齿）
        ├─ mipmap-*/ic_launcher.png        圆角方形（API 24–25）
        ├─ mipmap-*/ic_launcher_round.png  圆形（API 24–25）
        └─ 108dp VectorDrawable            自适应前景/背景（API 26+，含 monochrome）
```

前景首次按 1024→108 等比缩放时，底部托盘被圆形遮罩切掉两端（实测截图确认）。
改为按母版坐标以 0.0755 系数缩放后，图形最大半径 32.4dp < 安全圈 33dp，四种遮罩
（圆形/方形/圆角方形/squircle）实测均完整。

### 4. 行为变更对照

| 场景 | 改前 | 改后 |
| --- | --- | --- |
| 规则行右侧控件 | 52×32dp Material 开关 + 44 框删除图标 | 38×22dp 开关 + 44 命中区 16px 图标 |
| 规则行间距 | 6px 空隙，无分隔线 | 52dp 行高 + 1px 发丝线 |
| 规则数量/生效数 | 需数行自己数 | 标题右侧 `3 条 · 3 启用` |
| 无规则时 | 只有输入框，区块空荡 | 一行空态说明 |
| 添加规则 | 点「添加」 | 点「添加」或键盘回车 |
| 仅 Wi-Fi / H.265 开关 | Material 大开关 | 同款 38×22 紧凑开关 |
| 嗅探抽屉白/黑名单开关 | `FittedBox` 缩放的 `Switch`（模糊） | 同款紧凑开关（矢量绘制，不缩放） |
| 桌面图标 | Flutter 默认「F」 | 品牌蓝渐变 + 下载箭头，自适应/圆形/monochrome 全套 |

### 5. 验证

| 项 | 命令/方式 | 结果 |
| --- | --- | --- |
| 静态分析 | `flutter analyze` | `No issues found!` |
| Dart 测试 | `flutter test` | **55/55 通过**（新增 5 条） |
| 构建 | `flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols` | 成功 |
| 体积红线 | `app-arm64-v8a-release.apk` | 9,740,956 B（9.29 MiB）≤ 18 MB |
| 真机·深色 | 设置页过滤区截图 | 开关/分隔线/计数正常，右缘与「添加」齐平 |
| 真机·浅色 | 同上 | 同上，关闭态对比度正常 |
| 真机·图标 | 应用信息页图标（圆形遮罩） | 箭头与托盘完整、未被裁切 |
| 真机·图标 | 自适应图标四种遮罩核算 | 最大半径 32.4dp < 33dp 安全圈 |

> 说明：本轮未跑 `gradlew testDebugUnitTest`——未改动任何 Kotlin 源码，原生测试基线不受影响。

### 6. 兼容性与回滚

- **向后兼容**：无 Channel/DB schema 变更；主题 token 未改，`AppColors`/`AppTypography` 语义不变。
- **图标回退**：删掉 `res/drawable/ic_launcher_*.xml`、`res/mipmap-anydpi-v26/`、10 张 PNG，
  并把 `AndroidManifest.xml` 的 `roundIcon` 去掉即可回到默认图标（不涉及代码）。
- **UI 回退**：`FilterRuleSection` 与 `AppToggle` 是新增文件，删除调用点即可；无状态迁移。

### 7. 已知限制

- 规则行未提供"全部启用/停用"与拖拽排序，规则多时仍需逐条点；
- 删除为即时生效、无二次确认或撤销入口（与原行为一致，未改动语义）；
- 图标母版只在仓库内生成，未纳入 CI；改配色需重跑 `python tools/gen_app_icon.py`；
- Android 13 主题图标（`monochrome`）在 MIUI 上不可预览，仅按规范提供图层。

### 8. 测试附录（`test/filter_rule_section_test.dart`）

| # | 用例 | 断言 |
| --- | --- | --- |
| 1 | 空列表 | 显示空态文案，不渲染开关，不出计数 |
| 2 | 两条规则 | 关键字齐全，计数 `2 条 · 1 启用` |
| 3 | 点第二个开关 | 计数变 `2 条 · 2 启用` |
| 4 | 点删除 | 该行消失，计数 `1 条 · 0 启用` |
| 5 | 输入 + 点添加 / 输入 + 回车 | 两条路径都写入新规则 |

---

## 2026-12-06 · 嗅探浏览器 UX 修复（UA 切换 / 移动站联动 / 地址栏清空）

### 1. 概要

| 项 | 内容 |
| --- | --- |
| 变更类型 | 缺陷修复 6 项（用户反馈 3 项 + 连带发现 3 项）、小功能新增 1 项 |
| 影响范围 | 仅 Flutter 侧 `lib/features/browser/`，未触及 Kotlin 原生层 |
| 文件变更 | 修改 3 个、新增 1 个、新增测试 1 个 |
| 契约影响 | **无**。`MethodChannel` / `EventChannel` / `LosslessRemuxer.exportTask` 签名与参数未变 |
| 依赖影响 | **无**。未新增或升级 pub 依赖 |
| 验证基线 | MI 9（`cepheus`）/ Android 13 / arm64-v8a |
| 产物 | `app-arm64-v8a-release.apk` 9,679,600 B（9.23 MiB） |

本条承接前一轮「暗色适配 / UA 切换重载 / 嗅探诊断页」的交付，仅记录本轮增量。

### 2. 问题与根因

| # | 用户可见现象 | 根因 | 修复位置 |
| --- | --- | --- | --- |
| 1 | JS Hook 会随导航次数累积 | 前一轮用 `_hookInjected` 防重复，但注入点在首次 `onLoadStart`，首个文档的 `DOCUMENT_START` 可能已过（首屏漏抓）；且 `addUserScript` 对**后续所有导航**持续生效，一旦时机错位就会重复注册 | `browser_page.dart` `onWebViewCreated` |
| 2a | 切过桌面版后再切「手机版」，UA 不恢复 | `settings.userAgent = null` 在 flutter_inappwebview 中是「**本次不覆盖**」语义，不是「恢复默认」——WebView 一直沿用上次下发的桌面 UA | `browser_page.dart:132` |
| 2b | 手机版下输入 `www.baidu.com`，仍显示桌面版页面 | 移动 UA 不足以让百度改版：`www.baidu.com` 对移动 UA 同样返回桌面版，必须走 `m.baidu.com`；原先没有任何 `www → m` 映射 | 新增 `url_input_normalizer.dart` |
| 2c | 加载 m 站后跳到 `ERR_UNKNOWN_URL_SCHEME` 错误页 | 移动站用 `baiduboxapp://` 唤起原生 App，WebView 无 `shouldOverrideUrlLoading` 拦截，把该协议当作普通导航 | `browser_page.dart:325` |
| 3 | 地址栏无法快速清空，改网址要手工删 | 输入框没有清空入口，点击也不全选 | `browser_top_bar.dart:68-116` |
| 4 | 调试页 UA 行显示「手机版（系统默认）」 | 手机版传 `uaValue: null`，页面按 null 判为系统默认；实际已显式下发 UA，文案失实 | `sniff_debug_page.dart`、`browser_page.dart:189` |

> 2c 不是推测：第 2 轮真机测试时地址栏实际跳成 `baiduboxapp://utils?action=sendIntent...`，
> 页面为 `net::ERR_UNKNOWN_URL_SCHEME`，本轮已修复并复测通过。

### 3. 改动明细

| 文件 | 类型 | 行数 | 改动要点 |
| --- | --- | --- | --- |
| `lib/features/browser/url_input_normalizer.dart` | 新增 | 113 | 纯 Dart 地址归一化：补协议、识别裸域名、搜索引擎选择、`www ↔ m` 双向映射 |
| `lib/features/browser/browser_page.dart` | 修改 | 378 | 显式双 UA、接入归一化、切档跳对应站点、外部协议拦截、Hook 注入前移、清空动作 |
| `lib/features/browser/browser_top_bar.dart` | 修改 | 221 | 清空按钮（有内容才显示，44×44 热区）、点击地址栏全选 |
| `lib/features/browser/sniff_debug_page.dart` | 修改 | 398 | UA 行改为显示真实 UA 字符串，去掉「系统默认」误导文案 |
| `test/url_input_normalizer_test.dart` | 新增 | 109 | 11 条用例覆盖归一化与双向映射 |

单文件均 ≤ 400 行，符合 `AGENTS.md` §4 规模约束。

#### 3.1 `url_input_normalizer.dart`（新增）

可选能力全部收敛为静态方法，不依赖 Flutter/WebView，可直接单测：

- `normalize(raw, {desktopUa})`：空输入返回 `null`；`http(s)://` 原样；裸域名补 `https://`；
  其余按关键词搜索——桌面版用 `https://www.baidu.com/s?wd=`，手机版用 `https://m.baidu.com/s?wd=`。
- `asDirectUrl(input)`：仅当 host 形如 `host.tld` 才判为可直连地址，`localhost`、含空格、
  非法协议（如 `ftp://`）一律回退搜索，避免把搜索词当域名打开。
- `toMobileUrl(url)` / `toDesktopUrl(url)`：白名单 16 站双向映射，**保留 path 与 query**。
- `mobileHost(host)`：先剥离 `www.` 取基名查表，已是 `m.` 前缀则返回 `null`（不重复映射）。

映射表只收录确定存在的移动站（百度、B 站、爱奇艺、优酷、腾讯视频、搜狐、微博、豆瓣、
快手、芒果、A 站、1905、央视、网易、淘宝、京东）。**刻意不做通用 `www → m` 猜测**，
因为大量站点没有 `m.` 子域，猜错会直接把用户带到 404。

反向映射规则：基名含子域（如 `v.qq.com`）还原为键本身；二段域名补 `www.`。

#### 3.2 `browser_page.dart`

| 改动 | 说明 |
| --- | --- |
| 新增 `_mobileUserAgent`（`:39`） | 显式移动 UA，且采用标准 WebView 形态（`; wv)` + `Version/4.0`），站点据此走 H5 而非唤起 App |
| 新增 `_inAppSchemes`（`:46`） | 允许在 WebView 内导航的协议：`http/https/about/data/file/blob` |
| `_submit`（`:110`） | 改为调用 `UrlInputNormalizer.normalize`，UA 模式决定搜索站与是否映射移动站 |
| `_clearUrl`（`:119`） | 清空输入并 `requestFocus`，便于直接重输 |
| `_toggleUa`（`:124`） | ① UA 双向显式下发（`:132`）；② 切档不再只 reload，而是跳到对应站点（桌面↔移动），无可映射时才 reload |
| `onWebViewCreated`（`:286-296`） | JS Hook 注册前移至此，**全生命周期只注册一次**，并移除 `_hookInjected` 标志 |
| `shouldOverrideUrlLoading`（`:325`） | 非白名单协议记一条「拦截外部协议 $scheme」并 `CANCEL`，避免 `ERR_UNKNOWN_URL_SCHEME` 与丢失当前页 |
| `_openDebug`（`:189`） | `uaValue` 改为传实际 UA 字符串 |

#### 3.3 `browser_top_bar.dart`

- `ValueListenableBuilder<TextEditingValue>` 监听输入（`:68`）：仅在文本非空时渲染 `suffixIcon`，
  清空按钮热区 `minWidth/minHeight = 44`，符合 UI 规范 §5。
- `onTap`（`:78`）设置 `TextSelection(0, length)` 全选，对齐浏览器「点地址栏即覆盖输入」的惯例。

### 4. 行为变更对照

| 场景 | 改动前 | 改动后 |
| --- | --- | --- |
| 输入 `www.baidu.com`（手机版） | 被当作搜索词，或停在桌面版页面 | 直连 `https://m.baidu.com/`，移动版首页 |
| 输入 `www.baidu.com/s?wd=x`（手机版） | 桌面版结果页 | `https://m.baidu.com/s?wd=x`，path 与 query 保留 |
| 输入 `baidu.com`（无协议） | 当作搜索关键词 | 补全 `https://` 后按移动站映射 |
| 切「桌面版」 | 仅 reload 当前页（可能仍是 `m.` 站点） | 跳到 `https://www.baidu.com/` 等桌面站 |
| 切回「手机版」 | UA 不恢复（仍是桌面 UA），仅 reload | UA 恢复移动 UA，并跳到对应移动站 |
| m 站触发 `baiduboxapp://` | 整页变成 `ERR_UNKNOWN_URL_SCHEME` | 导航被取消，停在原页面，调试页留一条拦截记录 |
| 地址栏改地址 | 手工删字符 | 点 X 一键清空，或点输入框全选后覆盖 |
| 连续导航 | Hook 脚本逐页累积 | 只注册一次，上报次数与导航次数 1:1 |

### 5. 验证

#### 5.1 门禁

| 命令 | 结果 |
| --- | --- |
| `flutter analyze` | `No issues found!` |
| `flutter test` | `All tests passed!` **50/50**（原 39 + 新增 11） |
| `flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols` | 成功 |

> 本轮改动全部在 Dart 层，未改 Kotlin，故未重跑 `:app:testDebugUnitTest`；
> 上次改动后的 Kotlin 门禁为 31/31 通过。

#### 5.2 真机验证（MI 9 / Android 13）

| 检查项 | 实测结果 |
| --- | --- |
| 清空按钮 | 有内容时出现，点击后输入框为空并保持焦点 ✅ |
| 点击地址栏全选 | 输入 `www.baidu.com` 后不残留旧值 ✅ |
| 手机版加载百度 | 地址栏 `https://m.baidu.com/`，移动版首页（大搜索框 + 百度一下）✅ |
| 切桌面版 | `https://www.baidu.com/`，桌面布局（顶部新闻/地图/贴吧导航）✅ |
| 切回手机版 | 回 `https://m.baidu.com/` ✅ |
| 外部协议拦截 | 不再出现 `ERR_UNKNOWN_URL_SCHEME` ✅ |
| Hook 不累积 | 连续刷新 3 次，调试页流水为 3 组「开始加载 / 加载完成」，控制台日志无成倍重复 ✅ |
| 调试页 UA 文案 | 显示「手机版」+ 完整 UA 字符串，无「系统默认」✅ |

### 6. 兼容性与风险

- **契约零变更**：未改 Channel 名、方法名、参数键、返回结构；未改原生代码与数据库 schema。
- **副作用 1**：切换 UA 档位会跳到对应站点（而非原地 reload），页面滚动位置、表单内容、
  SPA 路由状态会重置。这是「手机版就该看移动站」的必然代价。
- **副作用 2**：外部协议拦截只写调试流水，不弹提示。用户点「打开 App」会表现为「无反应」；
  若认为需要反馈，可加一次性 SnackBar。
- **回滚方式**：删除 `url_input_normalizer.dart` 与对应测试，将 `browser_top_bar.dart` /
  `browser_page.dart` / `sniff_debug_page.dart` 恢复至本条之前的版本。无数据迁移，回滚无残留。

### 7. 已知限制

1. 移动站白名单仅 16 个，未收录站点在手机版下仍停留 `www`。新增站点只需在
   `url_input_normalizer.dart` 的 `mobileHosts` 加一行（键为去掉 `www.` 的基名）。
2. 映射只在「用户提交地址」与「切换 UA 档位」时生效；页面内点击第三方链接跳转到未映射域名
   不会自动改写（避免与站点自身重定向冲突）。
3. `shouldOverrideUrlLoading` 拦截记录写入调试流水，不进入嗅探候选，也不影响下载流程。

### 8. 附录：新增测试用例

`test/url_input_normalizer_test.dart`（11 条）：

- 输入识别：空输入不导航、关键词走搜索（双模式）、完整 URL 保留 scheme/query、
  裸域名补 https、非法输入回退搜索（含空格 / `ftp://` / 无顶级域）。
- 移动站映射：`www.baidu.com` 与结果页、桌面版不替换、子域站点（`v.qq.com`）、
  已是 `m.` 或非白名单保持原样、`mobileHost` 只认白名单、切回桌面版反向还原。
