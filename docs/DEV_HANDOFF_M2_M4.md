# LiteDL M2–M4 开发交接单（极简执行版）

> **角色定位**：你是**开发执行方（非审核方）**。M1 基线已就绪，请按 **Task A → B → C → D** 顺序分步编码、跑通每阶段门禁测试并输出报告，最后交由主控模型统一审核。

## 1. M1 冻结契约（严禁破坏）
- `LosslessRemuxer.exportTask(task, units, tempDir): RemuxOutcome`：保持签名，失败必须保留 `tempDir`。
- `MethodChannel("com.litedl.app/engine")`：`probeSniffSummary`、`openExternalPlayer`、`shareFile`、`updateConfig` 原生侧已就绪（见 `EngineModels.kt` / `MainActivity.kt`）。
- 必须复用 `showCreateTaskSheet(context, controller, initialUrl:, initialHeaders:)`、`DownloadsController` 黑/白名单状态与 `AppColors`/`AppTypography`。

## 2. 四阶段执行矩阵（按需精读对应章节，勿全量扫仓库）

| 阶段 | 核心实现与改动范围 | 按需必读 | 阶段门禁与产出报告 |
| --- | --- | --- | --- |
| **Task A** (`M2-Native`) | 补全 `muxer/*`（Media3 Extractor + `MediaMuxer` + `TsSyncOffset` 3×188B `0x47` + `AnnexBConverter` + 纯 Kotlin `SimpleMkvMuxer` 含 `Cues`）；`build.gradle.kts` 仅加 `media3-extractor`；补 `test/.../muxer/*` | `ARCHITECTURE.md` §2.3, §6；`LosslessRemuxer.kt` | `.\gradlew.bat testDebugUnitTest` 全过；写 `docs/reviews/TASK_A_REPORT.md` |
| **Task B** (`M2-Flutter`) | `pubspec.yaml` 加 `video_player`；实现 `lib/features/player/video_player_page.dart`（全屏 `#000000`、3s 隐控、Seek、`tabular` 时长、`0.5x–2.0x`、横竖屏、外部打开/分享）与可复用 `inline_video_preview.dart`（`InlineVideoPreview(url, headers)`）；`downloads_page.dart` 已完成点击接入 | `PRD.md` §5.1；`UI_UX_SPEC.md` §5.4；`downloads_page.dart` | `flutter analyze` 0 issues + `flutter test` 全过（含 `test/player_page_test.dart`）；写 `docs/reviews/TASK_B_REPORT.md` |
| **Task C** (`M3-Flutter`) | `pubspec.yaml` 加 `flutter_inappwebview`；实现 `lib/features/browser/*`（原生拦截 + `DOCUMENT_START` JS Hook 抓 `fetch`/`XHR`/`video`，丢弃 `.ts`/`.m4s` 去重、UA 切换、一键清空、复用 `DownloadsController` 规则的 `SniffFilterPipeline`、并发≤5 `probeSniffSummary` 层1速览、层2预览复用 `InlineVideoPreview` 并透传 `headers` 跳 `showCreateTaskSheet`）；`download_models.dart`/`gateway` 补 `SniffItem`/`probeSniffSummary` | `PRD.md` §3；`ARCHITECTURE.md` §2.4；`UI_UX_SPEC.md` §5.3 | `flutter analyze` 0 issues + `flutter test` 全过（含 `test/sniff_filter_and_ui_test.dart`）；写 `docs/reviews/TASK_C_REPORT.md` |
| **Task D** (`M4-Integration`) | 设置页与 `LosslessRemuxer` 接入 Android SAF（`ACTION_OPEN_DOCUMENT_TREE` 回退 `Download/LiteDL/`）；对齐 `video_player` 与 `media3` 依赖去重；压测体积 | `PRD.md` §8；`ARCHITECTURE.md` §5 | 全量 `flutter analyze` + `flutter test` + `.\gradlew.bat testDebugUnitTest` + `flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols`（`arm64-v8a` **≤ 18 MB**）；写 `docs/reviews/TASK_D_REPORT.md` 与 `docs/reviews/DELIVERY_SUMMARY.md` |

## 3. 红线纪律
1. **零 FFmpeg**、禁本地转码；`arm64-v8a` APK 基线已占 16.6 MB（仅余 ~1.4 MB），Task D 必须严控依赖重复与体积。
2. **UI 铁律**：禁 Emoji（用 `AppIcon`）、禁卡片套卡片/列表胶囊、仅用 `18/15/13px`、按钮单行不折行、热区 ≥ `44×44px`。
3. **工程约束**：UTF-8（无 BOM）+ LF；PowerShell 用 `;`；**禁 `git commit/push` 或任何丢弃改动命令**；禁放宽/跳过报错测试。

## 4. 交付报告格式
每份 `docs/reviews/TASK_{A|B|C|D}_REPORT.md` 按 `docs/TASK_SPLIT.md` 第 6 节模板精简输出（改动文件表、契约对齐、真实命令与输出、遗留风险）。`DELIVERY_SUMMARY.md` 汇总总改动表、全量验证结果、APK 精确字节与 MB 及未覆盖真机项。
