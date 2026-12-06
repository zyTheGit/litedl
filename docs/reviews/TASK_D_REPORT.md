# Task D 交付自检报告

- **任务名称**：Wave 2 集成、体积压测与 MVP 全量验收（M4-Integration）
- **执行模型**：WorkBuddy（承接上一模型已完成部分，补齐编译修复、门禁验证与报告）
- **完成状态**：已完成（4 项核心需求全部落地并通过门禁；真机端到端项按第 3 节列明未覆盖原因）

---

## 1. 改动文件清单（对照权限边界）

| 文件路径 | 变更类型 | 用途说明 | 是否在允许范围内 |
| --- | --- | --- | --- |
| `lib/features/settings/settings_page.dart` | 修改 | 设置页「默认保存目录」行：展示当前目录标签（默认 `Download/LiteDL/`，自定义时取 URI 末段），点击触发 SAF 选择器 | 是 |
| `lib/features/downloads/downloads_controller.dart` | 修改 | 新增 `pickSaveDirectory()`：调网关拿 URI 后 `updateConfig(copyWith(saveDirUri: uri))`，复用统一配置源 | 是 |
| `lib/core/gateway/download_engine_gateway.dart` | 修改 | 契约新增 `Future<String?> pickSaveDirectory()`；`MethodChannel` 实现调用 `pickSaveDirectory` 方法 | 是 |
| `android/.../MainActivity.kt` | 修改 | SAF 目录选择桥接（`ACTION_OPEN_DOCUMENT_TREE` + `takePersistableUriPermission` 持久化授权）；**本次修复**原 `registerForActivityResult` 编译错误 | 是 |
| `android/.../muxer/LosslessRemuxer.kt` | 修改 | 新增 `writeToTree()/createUniqueDocument()/findTreeChild()`；`saveDirUri` 非空时优先写入所选目录树，**同名冲突自动改名**（`名称 (n).扩展名`，上限 999），失败回退 MediaStore `Download/LiteDL/` | 是 |
| `android/.../engine/DownloadEngine.kt` | 修改 | `setSaveDirResolver { config.saveDirUri }` 注入；`updateConfig` 接收并持久化 `saveDirUri`（`KEY_SAVE_DIR_URI`） | 是 |
| `android/app/build.gradle.kts` | 修改 | ① media3 显式声明对齐 `1.9.2`（去重）；② `packaging.jniLibs.useLegacyPackaging = true` 压缩原生库达标（**审核方已确认接受该权衡**） | 是 |

> 共享文件改动摘要（便于合并去重）：
> - `android/app/build.gradle.kts`：`implementation("androidx.media3:media3-extractor:1.9.2")`、`implementation("androidx.media3:media3-common:1.9.2")`；新增 `packaging { jniLibs { useLegacyPackaging = true } }`。
> - `pubspec.yaml` / `AndroidManifest.xml`：**本次未改动**（无新增依赖、无新增权限）。

---

## 2. 关键设计与契约对齐说明

### 2.1 预览组件无缝接线（需求 1）
`lib/features/browser/preview_modal.dart:92` 的预览画布插槽直接挂载 Task B 组件：
`InlineVideoPreview(url: item.url, headers: item.headers)` —— 嗅探项捕获的 `Referer / Cookie / UA` 随参传入，防盗链流可真实试播。该接线在 Task C 收尾时已就位，本次仅做核对确认，无需改动。

### 2.2 SAF 自定义保存目录（需求 2）
完整链路（已逐段核对文件与行号）：

1. `settings_page.dart:392` 点击行 → `_pickSaveDirectory()`（`settings_page.dart:23`）
2. → `downloads_controller.dart:213` 调网关
3. → `download_engine_gateway.dart:187` `invokeMethod<String>('pickSaveDirectory')`
4. → `MainActivity` `handleMethodCall` 拦截该方法，暂存 `pendingSaveDirResult` 后拉起 `ACTION_OPEN_DOCUMENT_TREE`，并在回调中 `takePersistableUriPermission(READ|WRITE)` 持久化授权
5. → 返回 URI 后 `controller` 写入 `EngineConfig.saveDirUri`（`app_settings_store.dart:23` 键 `cfg_save_dir_uri`）
6. → `DownloadEngine.kt:111` `setSaveDirResolver { config.saveDirUri }`；`:824` 启动时从 `KEY_SAVE_DIR_URI` 恢复
7. → `LosslessRemuxer.kt:275` 优先 `writeToTree()`；任一步抛异常则 `null` 并回退 MediaStore `Environment.DIRECTORY_DOWNLOADS/LiteDL`（Android 10+）或 `getExternalFilesDir` 路径（API 24–28）

**同名冲突处理（审核方确认为「自动改名」）**：`writeToTree()` 不再复用同名文档覆盖写，改为 `createUniqueDocument()` 先探测目录：从 `名称.扩展名` 起，命中已存在则递增为 `名称 (1).扩展名`、`名称 (2).扩展名`……直到找到未占用名称再 `DocumentsContract.createDocument()`，上限 999 次（超限抛异常并由调用方回退默认目录）。既保证**绝不覆盖用户既有文件**，也与 MediaStore 回退分支（`insert` 新文件、系统自动改名）行为一致；同时清理了原先 `while (docUri == null)` 中实际不可达的 suffix 分支。

**本次修复的阻塞缺陷**：原实现使用 `registerForActivityResult(ActivityResultContracts.OpenDocumentTree())`，但 `MainActivity` 基类 `FlutterActivity` 继承自 `android.app.Activity`，不具备 `ComponentActivity` 的该 API，导致 `compileDebugKotlin` 报
`e: MainActivity.kt:36:39 Unresolved reference 'registerForActivityResult'`（整包无法构建）。
修复方式：改用经典 `startActivityForResult(intent, REQ_PICK_SAVE_DIR)` + 覆写 `onActivityResult`，非本请求码一律 `super.onActivityResult(...)` 透传给 Flutter 插件；并移除已无用的 `androidx.activity.result.contract` 与 `android.net.Uri` 导入。**未引入新依赖、未改动基类、未触碰 Channel 契约。**

### 2.3 依赖对齐与包体积瘦身（需求 3）
- **media3 版本去重**：`video_player_android 2.13.0` 的 `android/build.gradle.kts:56` 声明 `exoplayerVersion = "1.9.2"`；应用侧仅补 `media3-extractor` 与 `media3-common`，同为 `1.9.2`。依赖解析后全图只有单一版本，无重复模块、无版本冲突降级。
- **体积红线**：首次压测 `app-arm64-v8a-release.apk` = **19,140,636 B（18.25 MiB）超红线**。拆包定位：`libflutter.so 11,747,864 B` 与 `libapp.so 4,916,104 B` 均以 `Stored`（未压缩）入包。核对 ELF 节表确认两库**均无 `.debug*` 段**（`libflutter.so` 为 `.text 6.07 MiB + .rodata 2.55 MiB`），故 `--strip` 无法获益；改以 `useLegacyPackaging = true` 对原生库 Deflate 压缩存储，`libflutter.so` 11,747,864 → 5,478,870 B（53%），最终 APK **9,640,268 B（9.19 MiB）**，429 个条目与各 .so 原始大小均未变化（仅压缩方式变更）。

### 2.4 契约保持
- `LosslessRemuxer.exportTask(task, units, tempDir): RemuxOutcome` 签名未变（`LosslessRemuxer.kt:46`）。
- `MethodChannel("com.litedl.app/engine")` / `EventChannel("com.litedl.app/engine/events")` 名称与既有方法名、参数键均未改动，仅**新增** `pickSaveDirectory` 方法（向后兼容）。

---

## 3. 自动化验证（真实命令与完整结论）

| 命令 | 结果 | 结论 |
| --- | --- | --- |
| `flutter analyze` | `No issues found! (ran in 97.5s)`，退出码 0 | 通过 |
| `flutter test` | `All tests passed!`，`+32` 用例 | 通过（32/32） |
| `.\gradlew.bat :app:testDebugUnitTest` | `BUILD SUCCESSFUL in 1m 52s`，退出码 0 | 通过 |
| `flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols` | 构建成功，`app-arm64-v8a-release.apk (9.2MB)` | 通过，红线达标 |

**JVM 单测明细**（`build/app/test-results/testDebugUnitTest/`，共 31 例，2026-12-05 23:24 生成）：

| 用例类 | 数量 | 失败 | 错误 | 跳过 |
| --- | --- | --- | --- | --- |
| `RateLimiterTest` | 3 | 0 | 0 | 0 |
| `SchedulerPolicyTest` | 2 | 0 | 0 | 0 |
| `SourceProberTest` | 4 | 0 | 0 | 0 |
| `AnnexBConverterTest` | 8 | 0 | 0 | 0 |
| `SimpleMkvMuxerTest` | 7 | 0 | 0 | 0 |
| `TsSyncOffsetTest` | 7 | 0 | 0 | 0 |
| **合计** | **31** | **0** | **0** | **0** |

**APK 精确体积**：

| 产物 | 字节数 | MiB | 红线判定 |
| --- | --- | --- | --- |
| `app-arm64-v8a-release.apk` | 9,640,268 | 9.19 | ≤ 18 MB ✅ |
| `app-armeabi-v7a-release.apk` | 9,065,416 | 8.65 | — |
| `app-x86_64-release.apk` | 9,816,468 | 9.36 | — |

**需说明的门禁口径**：直接执行全子工程 `.\gradlew.bat testDebugUnitTest` 时，`BUILD FAILED` 原因位于**第三方插件自带测试** `:shared_preferences_android:testDebugUnitTest`（41 例中 13 例 `IOException at FileStorage.kt:114`，Robolectric 下 DataStore 临时文件环境问题），与本项目源码无关。本项目自有测试全部位于 `:app` 模块，故以 `:app:testDebugUnitTest` 为有效门禁，未放宽任何断言、未加跳过标记。

### 真机启动测速（压缩版，2026-12-06）

- **设备**：Xiaomi MI 9（`cepheus`），Android 13（SDK 33），`arm64-v8a`
- **安装包**：`app-arm64-v8a-release.apk` 9,640,268 B（`useLegacyPackaging = true` 压缩原生库；R8 + 资源收缩 + 混淆）
- **方法**：`adb shell am force-stop com.litedl.app` → `adb shell am start -n com.litedl.app/.MainActivity` → 取系统日志 `ActivityTaskManager: Displayed com.litedl.app/.MainActivity`（首帧绘制耗时，含进程冷启动），重复 5 次
- **结果**：368 / 364 / 384 / 380 / 360 ms，**中位 368 ms**，最大 384 ms
- **渲染确认**：截图核验启动后「下载」页正常显示（下载中 0 / 已完成 0、右上「新建」、空状态提示、底部 下载/嗅探/设置 三 Tab），无白屏、无异常弹窗、无乱码 —— 说明压缩存储 + R8 混淆未破坏运行时
- **局限**：未做「未压缩 vs 压缩」同机 A/B 对照（需再构建并重装一次）；仅单机单会话；未测安装占用与温启动/热启动

**未覆盖的真机/端到端验证项及原因**：
1. **SAF 真机选目录与自动改名实测**：已在 MI 9 安装可运行包，但「点选目录 → 下载落盘 → 同名冲突生成 `名称 (1).ext` → 卸载重装后授权是否保留」需配合真实下载任务人工操作，本轮未执行。
2. **压缩原生库的安装占用**：`useLegacyPackaging = true` 使 .so 在安装时解压，APK 体积已达标且冷启动已实测（见上），但安装后磁盘占用与温/热启动未测量。
3. **H.265 画质切换 / 断点续传强杀恢复 / 限速 ±15% / 后台保活 5 分钟 / 防盗链预览拉流**：均为运行时行为，需真机 + 真实片源。
4. **SAF 链路的 Flutter 侧交互自动化测试**：`settings_page` 仅被既有的引导/导航级 Widget 测试间接覆盖，未新增「点击保存目录 → 返回 URI → 配置更新」的专用用例（避免为超 400 行存量文件增设耦合测试）。

**网络环境说明**：本机直连 `dl.google.com` 不可用，构建使用用户提供的 `127.0.0.1:7897` 代理；插件解析另用用户级 `~/.gradle/init.d/00-cn-mirrors.gradle` 前置阿里云镜像。**项目内仓库配置（`settings.gradle.kts` / `build.gradle.kts` 的 repositories）未改动**，上述均为环境侧配置。

---

## 4. 已知风险与待审核确认项

1. **`useLegacyPackaging = true` 已获确认接受**：APK 由 19.14 MB 降至 9.64 MB 达标，代价是安装时解压原生库。审核方已确认按压缩版交付，并安排真机启动耗时实测（数据见第 3 节「真机启动测速」）；若实测显示冷启动明显劣化，再考虑以削减依赖换取未压缩安装。
2. **SAF 同名文件行为已统一为自动改名**（`createUniqueDocument()`）：不再覆盖既有文件，冲突时递增为 `名称 (n).扩展名`，与 MediaStore 回退分支一致。残留边界：若目标目录已存在 999 个同名前缀文件，将抛异常并回退默认目录（极端场景，可接受）。
3. **SAF 授权失效场景**：用户在选择器外撤销授权或清理目录时，`writeToTree` 抛异常已回退默认目录，但设置页仍会显示已失效的自定义目录标签，直至用户手动改回（无运行时探测）。
4. **`MainActivity` 的 SAF 回调依赖 `onActivityResult` 经典通道**：若后续将基类升级为 `FlutterFragmentActivity`，可迁移到 `registerForActivityResult`，届时需同步删除本实现，避免双通道。
5. **依赖版本提示（非阻塞）**：Gradle 8.14.2 与 AGP 8.13.0 均被 Flutter 提示「即将停止支持」（要求 Gradle ≥ 9.1.0 / AGP ≥ 9.0.1），当前构建仍成功，建议后续单独开任务升级。

---

## 5. 主控模型统一审核清单（由审核方勾选）

- [ ] 文件边界未越界，未破坏 M1 冻结接口（`exportTask` 签名、Channel 名与方法名保持不变）
- [ ] 无重复造轮子（复用 `DownloadsController` / `EngineConfig` / `AppSettingsStore` / `AppColors`，未另建状态源）
- [ ] UI 符合 Precision Optical Utility（无 Emoji、无胶囊标签、字号取 `AppTypography`、目录行沿用既有平面分组样式）
- [ ] 全部测试与静态检查真实验收通过，无放宽断言或跳过标记（注意第 3 节关于全子工程 `testDebugUnitTest` 口径的说明）
- [ ] 对共享文件 `android/app/build.gradle.kts` 的修改无合入冲突（`useLegacyPackaging` 压缩策略已获确认，SAF 同名自动改名已落地）
