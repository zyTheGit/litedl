# LiteDL 项目级开发规范（AGENTS.md）

> 面向所有在本仓库工作的 AI Agent 与开发者。系统级安全红线（凭据安全、禁擅自 `git commit/push`、高危操作确认）不可被降级；工程风格与架构约定以本文件为准。

---

## 1. 项目定位与架构铁律

- **栈与边界**：Flutter（UI 与 WebView 嗅探容器）+ Android Kotlin 原生单主写后台引擎（`com.litedl.app`，`minSdk = 24`）。
- **零 FFmpeg 与零转码**：仅选流（H.265 优先）+ 无损封装（Media3 Extractor + `MediaMuxer` / 纯 Kotlin `SimpleMkvMuxer`），禁止引入 FFmpeg 或本地转码库。
- **单主写持久化**：仅原生 `TaskDatabase` 写入 SQLite；Flutter 通过 `DownloadEngineGateway` 读写与订阅 `EventChannel`（300ms 节流快照）。
- **包体积红线**：Android `arm64-v8a` Release APK 严格控制 **≤ 18 MB**（复用系统 WebView 与 Media3/ExoPlayer）。
- **冻结契约（严禁破坏）**：
  - `MethodChannel("com.litedl.app/engine")` 与 `EventChannel("com.litedl.app/engine/events")` 方法名、参数键、返回结构保持向后兼容。
  - `LosslessRemuxer.exportTask(task, units, tempDir): RemuxOutcome` 保持签名不变；重封装失败必须保留 `tempDir` 临时分片。

---

## 2. 目录结构与依赖方向

```text
lib/
├── main.dart / app.dart              # 入口与 3-Tab 导航壳（下载 / 嗅探 / 设置）
├── core/{models,gateway,storage}/    # 数据模型、Platform Channel 网关、SharedPreferences 持久化
├── features/{downloads,browser,player,settings}/  # 按业务域内聚的页面、控制器与弹层
└── shared/{theme,utils,widgets}/     # AppColors/AppTypography、格式化工具、AppIcon/SegmentedControl
android/app/src/main/kotlin/com/litedl/app/
├── MainActivity.kt                   # Channel 注册与权限桥接
├── engine/                           # SourceProber、TaskDatabase、RateLimiter、SchedulerPolicy、UnitWorker、DownloadEngine、DownloadService
└── muxer/                            # LosslessRemuxer、MuxPipeline、TsSyncOffset、AnnexBConverter、SimpleMkvMuxer
test/                                 # Dart 单测与 Widget 测试（与 lib/ 结构对应）
android/app/src/test/kotlin/com/litedl/app/{engine,muxer}/  # 原生 JVM 单测（与源码包路径镜像）
docs/                                 # 需求、架构、UI 规范、交接与评审报告
```

- **依赖方向**：`features/*` 可依赖 `core/*` 与 `shared/*`；`core/*` 与 `shared/*` 严禁反向依赖 `features/*`。
- **跨模块复用**：跨 `features/` 仅通过显式公共入口复用（如 `showCreateTaskSheet`、`InlineVideoPreview`、`VideoPlayerPage`），状态与过滤规则统一复用 `DownloadsController` / `AppSettingsStore`，禁止另建重复状态源。

---

## 3. 文件与符号命名规范

- **Dart 文件（`snake_case.dart`）**：按职责加标准后缀——`*_page.dart`（全屏页）、`*_sheet.dart` / `*_modal.dart` / `*_drawer.dart`（弹窗抽屉）、`*_controller.dart`（状态控制）、`*_pipeline.dart` / `*_store.dart` / `*_gateway.dart`（纯逻辑或适配器）、`*_test.dart`（测试）。类名 `UpperCamelCase`，成员 `lowerCamelCase`，私有成员前置 `_`。
- **Kotlin 文件（`UpperCamelCase.kt`）**：文件名与主类名/对象名一致；JVM 单测命名为 `<ClassName>Test.kt`，置于与源码镜像的 `src/test/kotlin/...` 包目录。
- **跨层命名**：Channel 名统一 `com.litedl.app/*`；SQLite 列名用 `snake_case`；Platform Channel 传递的 Map 键用 `camelCase`。

---

## 4. 代码规模与模块化硬约束

- **单文件行数上限**：新建业务/UI 源文件 **≤ 400 行**（理想区间 150～300 行）；新建测试文件 **≤ 400 行**。触及上限前按单一职责拆分为子组件、纯逻辑类或阶段管线。
- **存量超限文件棘轮规则**：对已超过 400 行的存量文件（`DownloadEngine.kt`、`settings_page.dart`、`task_sheet.dart`、`downloads_page.dart`、`MuxPipeline.kt`、`SourceProber.kt`、`video_player_page.dart`、`download_models.dart`）实行**只减不增**——新增功能必须抽离到新文件，禁止继续向大文件堆叠代码，也不顺手重构无关存量逻辑。
- **函数与嵌套**：单函数及 Flutter `build()` 方法保持 **≤ 60 行**，控制流嵌套 **≤ 3 层**（优先提前 `return` 与抽取私有子 Widget / 辅助函数）。
- **可测试设计**：解析、调度、限速、关键字过滤、二进制封装等纯逻辑必须剥离 Android/Flutter 框架依赖，外部依赖（如 `OkHttpClient`、Clock、Controller Factory）通过构造函数注入。

---

## 5. UI 规范与工程编码习惯

- **视觉规范（Precision Optical Utility）**：
  - 色彩与字号统一取自 `AppColors` 与 `AppTypography`（严格限定 `18px / 15px / 13px`，数字启用 `AppTypography.tabular(...)`）。
  - 功能图标统一使用 `AppIcon`（`1.75px` 线性矢量），禁止使用 Emoji 图标。
  - 采用平面分组 + `1px` 分隔线，禁止卡片套卡片与列表项内装饰性胶囊徽章（Pill Badge）。
  - 可点击控件热区 **≥ 44×44px**，相邻独立按钮间距 **≥ 8px**，按钮文案单行禁止折行（`maxLines: 1, softWrap: false`）。
- **性能与原生交互红线**：
  - **主题与全局监听克制**：`buildAppTheme` 内禁止使用每次新建的闭包 `WidgetStateProperty.resolveWith`（须使用带值相等语义的常量/值对象），`LiteDlApp` 仅在 `themeMode` 实际变化时重建 `MaterialApp`；数据流快照需先判等再通知 UI，`DownloadEngine` 无活跃任务时不得周期性推流唤醒界面。
  - **WebView 与弹窗合成**：`InAppWebView` 开启 `useHybridComposition: true`（启用系统原生 ActionMode 与可拖动选区手柄；纹理层合成会截获 ActionMode 并出现横向滚动条），打开抽屉/弹窗期间挂起底层 WebView 媒体与 JS 定时器；有界高度 `ListView` 禁用 `shrinkWrap: true`；弹窗内嵌视频播放器须在路由入场动画完成后初始化，退场时立即暂停并切换占位避免与淡出动画争帧。
  - **系统页面跳转**：调起系统权限/电池优化/应用信息等 Intent 须在 `Activity` 主线程上下文执行，并配置 `resolveActivity` 检查与多级回退。
- **文件与命令行环境**：
  - 新建文件统一 **UTF-8（无 BOM）+ LF** 换行（`.bat` / `.cmd` 例外用 CRLF）；编辑既有文件保持原有换行。
  - Windows PowerShell 5.1 使用 `;` 串联命令并检查 `$LASTEXITCODE`（勿用 `&&`/`||`）。
  - 严禁明文硬编码密钥/内网地址；未获明确指令严禁 `git commit` / `git push` 或任何丢弃本地改动的命令。

---

## 6. 验证门禁（交付前必跑，禁止跳过或放宽断言）

| 改动范围 | 必跑命令 | 通过标准 |
| --- | --- | --- |
| 任意 Dart 改动 | `flutter analyze; if ($LASTEXITCODE -eq 0) { flutter test }` | `No issues found!` 且全部用例通过 |
| 任意 Kotlin / Gradle 改动 | `Push-Location android; .\gradlew.bat :app:testDebugUnitTest --tests "com.litedl.app.*" -x compileFlutterBuildDebug; $c=$LASTEXITCODE; Pop-Location; exit $c` | `BUILD SUCCESSFUL` 且无失败/跳过用例 |
| 新增依赖或发版验收 | `flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols` | 构建成功且 `app-arm64-v8a-release.apk` **≤ 18 MB** |
| 真机已连接且改动 UI/WebView/系统交互/性能 | 见 `.agents/skills/litedl-device-verify/SKILL.md`（安装验证包 + 真机截图 `read_file` 核验 + `dumpsys`/`top` 实测） | 不得仅凭离线单测 + `adb install` 宣称通过；须附实时实测证据并写明未测边界 |

---

## 7. 文档按需指针（Read Before Edit，勿重复拷贝文档内容）

- 查询功能需求、P1 边界或 MVP 7 项验收判据 → [docs/PRD.md](docs/PRD.md)
- 查询下载调度、限速、Media3/SimpleMkvMuxer 封装、嗅探与表契约 → [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- 查询双主题 Token、排版与 5 视图交互规格 / HTML 原型 → [docs/UI_UX_SPEC.md](docs/UI_UX_SPEC.md)、[docs/ui-prototype/index.html](docs/ui-prototype/index.html)
- 查询项目当前基线、阶段拆分与审核报告模板 → [docs/HANDOFF.md](docs/HANDOFF.md)、[docs/TASK_SPLIT.md](docs/TASK_SPLIT.md)
