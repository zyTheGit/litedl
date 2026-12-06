# LiteDL 会话交接文档（Handoff）

## 1. 项目概览与当前进度

- **项目名称**：`LiteDL`（极简移动端视频下载器）
- **项目根目录**：`C:\zy\project_other\ai-projects\lite-video-downloader`
- **当前阶段**：**M1～M4 全部交付并已发布 v1.0.0**（2026-12-06，Tag `v1.0.0` 已推送）。进入**发布后维护期**：按 `docs/CHANGELOG.md` 追踪问题修复与增量特性（截至 2026-12-06 已有 11 条变更记录，如失败详情面板、结果页视图切换等）；接手开发时以 CHANGELOG 最新条目 + `docs/reviews/DELIVERY_SUMMARY.md` 为基线。

### v1.0.0 基线（M2～M4 交付 + 后续修复）
- **交付范围**：Task A（零 FFmpeg 无损重封装引擎）→ Task B（内置播放器与在线预览）→ Task C（WebView 嗅探/过滤/双层预览）→ Task D（Wave 2 集成、体积压测、MVP 全量验收），详见 `docs/reviews/DELIVERY_SUMMARY.md`。
- **环境**：Flutter `3.47.5` / Dart `3.13.4` / Android SDK `36.0.0`（`com.litedl.app`，`minSdk = 24`，R8 混淆与资源收缩已开启）。
- **门禁实测（v1.0.0 发布时）**：`flutter analyze` 0 issues；`flutter test` **128/128 通过**；`:app:testDebugUnitTest` 全绿；`app-arm64-v8a-release.apk` **约 9.8 MiB**（10,270,700 B，红线 ≤ 18 MiB）。
- **已知遗留**：GitHub Actions 自动发布首次运行在 verify 阶段失败（`gradlew` / `gradle-wrapper.jar` 未随仓库提交，CI 上 `chmod: cannot access 'gradlew'`），Releases 暂无产物，本地构建不受影响；补齐 Gradle Wrapper 后推 Tag 重跑即可。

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

1. **发布链路修复**：将 `android/gradlew`、`android/gradlew.bat`、`android/gradle/wrapper/gradle-wrapper.jar` 补入仓库（当前 CI 因缺包装脚本在 verify 失败），修复后重跑 `v1.0.0` 发布工作流产出 Releases 附件。
2. **真机端到端验收**：`docs/reviews/DELIVERY_SUMMARY.md` 第 6 节余留的真机验收项逐项走查。
3. **增量迭代**：新变更按 `docs/CHANGELOG.md` 既有格式追加（一次交付一条，含问题、根因、改动明细、验证与回滚）。
