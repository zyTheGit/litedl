# LiteDL 会话交接文档（Handoff）

## 1. 项目概览与当前进度

- **项目名称**：`LiteDL`（极简移动端视频下载器）
- **项目根目录**：`C:\zy\project_other\ai-projects\lite-video-downloader`
- **当前阶段**：**M1 基线已完成并验证通过**，可直接进入 **M2 ～ M4** 开发（接手模型作为**开发执行方**请直接阅读 `docs/DEV_HANDOFF_M2_M4.md`）。

### M1 已完成与实测基线
- **环境已验证**：Flutter `3.47.5` / Dart `3.13.4` / Android SDK `36.0.0`（`com.litedl.app`，`minSdk = 24`，R8 混淆与资源收缩已开启）。
- **原生引擎**（`android/app/src/main/kotlin/com/litedl/app/`）：`SourceProber`（M3U8 H.265 优先、AES-128、DRM/LIVE、MP4/MKV `HEAD`/`Range`）、`TaskDatabase`（SQLite WAL）、`RateLimiter`（令牌桶）、`SchedulerPolicy`（置顶抢占/Range 分块）、`UnitWorker`、`DownloadEngine`、`DownloadService`（`dataSync` 前台保活）、`LosslessRemuxer`（M1 桩：同容器直出 + M3U8→TS）、`MainActivity`。
- **Flutter UI**（`lib/`）：`AppColors`/`AppTypography`、`DownloadEngineGateway`、`DownloadsController`、`DownloadsPage`、`TaskSheet`（新建+切画质）、`SettingsPage`、`BrowserPage`（M3 占位）。
- **门禁实测**：`flutter analyze` 0 issues；`flutter test` **10/10 通过**；`.\gradlew.bat testDebugUnitTest` **9/9 通过**；`app-arm64-v8a-release.apk` **16.6 MB**（`17,401,847` bytes）。

---

## 2. 已有交付物索引（按需阅读，不重复内容）

| 文档 | 路径 | 用途 |
| --- | --- | --- |
| M2～M4 开发执行交接单 | `docs/DEV_HANDOFF_M2_M4.md` | **开发模型入口**：4 阶段任务、冻结契约、门禁与报告路径 |
| 任务拆分与报告模板 | `docs/TASK_SPLIT.md` | 各任务详细权限边界与第 6 节报告模板 |
| 产品需求文档（v1.2 Final） | `docs/PRD.md` | 功能规格、P1 边界与第 8 节 7 项验收标准 |
| 技术架构文档（v1.0 Frozen） | `docs/ARCHITECTURE.md` | 分层架构、无损封装、嗅探、SQLite 与 Channel 契约 |
| UI/UX 设计规范（v1.0） | `docs/UI_UX_SPEC.md` | 双主题 Token、18/15/13px 字体与 5 视图交互规格 |
| 交互式设计稿原型 | `docs/ui-prototype/index.html` | Flutter UI 视觉与交互基准 |

---

## 3. 环境与纪律要点

1. **命令环境**：Windows PowerShell 5.1（用 `;` 串联，禁 `&&`/`||`）；`flutter` 与 `gradlew.bat` 需可访问本地 SDK。
2. **编码与 Git**：新建文件 UTF-8（无 BOM）+ LF；严禁 `git commit/push` 或破坏性 git 操作；严禁放宽/跳过测试。

---

## 4. 下一步行动

1. 开发模型按 `docs/DEV_HANDOFF_M2_M4.md` 依次完成 **Task A → Task B → Task C → Task D** 编码与自测，生成 `docs/reviews/TASK_{A,B,C,D}_REPORT.md` 与 `docs/reviews/DELIVERY_SUMMARY.md`。
2. 全部完成后由主控模型统一审核交付代码与报告。
