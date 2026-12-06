# Task B 交付自检报告

- **任务名称**：M2-Flutter 内置极简全屏播放器 + 可复用在线试播组件（video_player）
- **执行模型**：AStudio 开发执行方
- **完成状态**：已完成

## 1. 改动文件清单（对照权限边界）

| 文件路径 | 变更类型（新增/修改） | 用途说明 | 是否在允许范围内 |
| --- | --- | --- | --- |
| `pubspec.yaml` | 修改 | **仅**新增 `video_player: ^2.10.0`（实际解析 2.14.1） | 是 |
| `lib/features/player/preview_player.dart` | 新增 | 播放器抽象 `PreviewPlayer` / `PreviewPlayerValue` / `PlayerTarget` + 官方 `VpcPreviewPlayer` 实现 + 默认工厂 `buildPreviewPlayer` | 是 |
| `lib/features/player/video_player_page.dart` | 新增 | 独立全屏播放页（沉浸纯黑、3s 自动隐藏、Seek、等宽时长、0.5x~2.0x、横竖屏、外部打开/分享、错误重试） | 是 |
| `lib/features/player/inline_video_preview.dart` | 新增 | 可复用试播组件 `InlineVideoPreview(url, headers)`，支持注入 controller factory | 是 |
| `lib/features/downloads/downloads_page.dart` | 修改 | 仅 `_handlePrimaryAction` 中 `TaskStatus.completed` 分支：点击已完成任务由「外部打开」改为跳转 `VideoPlayerPage`（外部打开仍保留在 ActionSheet） | 是 |
| `lib/shared/widgets/app_icons.dart` | 修改 | **仅追加** `back / fullscreen / share / externalOpen / volumeOn / volumeOff` 6 个枚举与绘制分支，未改动既有图标路径 | 是 |
| `test/player_page_test.dart` | 新增 | 8 个 Widget 测试（含无原生依赖的 FakePreviewPlayer） | 是 |

> 共享文件改动摘要（供合并去重）：
> - `pubspec.yaml`：仅追加一行 `video_player: ^2.10.0`，与 Task C 的 `flutter_inappwebview` 无冲突。
> - `lib/shared/widgets/app_icons.dart`：仅在枚举尾追加 6 个新值；Task C 如需可复用 `AppIconKind`。

禁止修改文件核查：未改动 `android/**`、`lib/core/**`、`lib/features/browser/**`、`lib/features/settings/**`、`task_sheet.dart`。

## 2. 关键设计与契约对齐说明

1. **核心模块与职责划分**：
   - `preview_player.dart` 定义与 video_player 解耦的 `PreviewPlayer` 抽象（state / initialize / play / pause / seekTo / volume / speed / buildView / dispose），生产实现 `VpcPreviewPlayer` 包装官方 `VideoPlayerController`：本地 `content://`/`file://` 走 `contentUri`，其他走 `file`；网络源 `networkUrl(uri, httpHeaders: headers)` 透传嗅探捕获的 `Referer / Cookie / User-Agent`。`initialize()` 幂等，dispose 可空安全，便于重试路径复用。
   - `video_player_page.dart`：`#000000` 沉浸式画布（`immersiveSticky`），点击画面 3 秒自动隐藏控制层；顶栏返回/标题（15px 单行省略）/外部打开/分享；底栏播放暂停（≥44px 热区）、可拖动 Seek、等宽数字时长、`0.5x/1.0x/1.25x/1.5x/2.0x` 倍速选择、横竖屏切换；退出恢复状态栏与竖屏；加载态与错误态（重试）。
   - `inline_video_preview.dart`：`InlineVideoPreview(url, headers)` 轻量试播画布（16:9 黑底、播放/暂停、Seek、当前/总时长、静音），`dispose` 立即释放连接，支持 `autoplay` 与测试注入。
   - `downloads_page.dart` 已完成任务点击 → `Navigator.push(VideoPlayerPage)`；外部打开保留在 ActionSheet 与播放器右上角。

2. **与 `docs/UI_UX_SPEC.md` §5.4 / `docs/PRD.md` §5.1 对齐点**：
   - 纯黑沉浸画布、点击 3s 自动隐藏控制层、顶栏返回+文件名+外部打开/分享、底栏进度条+等宽时长+大播放钮+倍速+横竖屏切换，逐一落实。
   - 无 Emoji（全部使用 `AppIcon`）；字号仅 `18/15/13px`（`AppTypography`）；数字时长使用 `AppTypography.tabular(...)`；可点击控件尺寸 ≥44×44、按钮文案单行不折行。
   - 播放器深色 chrome 使用白/灰固定色（视频播放器惯例），不依赖浅色主题 token——黑底上的可读性高于主题色，已在 UI 自检中确认。

3. **需下游或集成阶段（Task D）配合的接口**：
   - `PreviewPlayer` 抽象 + `buildPreviewPlayer(PlayerTarget, {headers})` 已暴露；Task C `preview_modal.dart` 通过 `InlineVideoPreview(url: item.url, headers: item.headers)` 即可真实播放。
   - `InlineVideoPreview` 不依赖 `lib/features/browser/**`，Task C 可安全引入。
   - video_player_android 2.13.0 携带 media3 **1.9.2**（高于 Task A 的 1.4.1）；已在 Task A 中确认两版本对应 API 一致（`Extractor.read(input, holder)`、`TrackOutput`、`MatroskaExtractor` 等签名相同），Task D 负责最终版本对齐回归。

## 3. 自动化验证（真实命令与完整结论）

- `flutter pub get`：`+ video_player 2.14.1` 等 7 个依赖变更成功。
- `flutter analyze`：**No issues found!**（0 warnings / 0 info）
- `flutter test`：**18 / 18 全部通过**（`All tests passed!`）
  - `test/player_page_test.dart`（新增 8 例）：展示标题并初始化、播放/暂停切换、3 秒自动隐藏与点击恢复、拖动进度条触发 `seekTo`、倍速选择调用 `setPlaybackSpeed(1.5)`、外部打开/分享回调、`InlineVideoPreview` 初始化与静音、`autoplay`、加载失败重试恢复。
  - 既有 `downloads_ui_test.dart` / `formatters_and_models_test.dart` / `widget_test.dart` 保持通过（10 例，无改动断言）。

- **未覆盖的真机/端到端验证项及原因**：`VideoPlayerPage` 的本地 `content://`/文件播放、横竖屏物理旋转、系统栏沉浸效果需真机验证（本机无连接设备）；`video_player` 与 media3 的实际渲染与播放由 Task D `flutter build apk` + 真机回归覆盖。

## 4. 已知风险与待审核确认项

- video_player 网络源依赖 Android 网络权限（`INTERNET`）已存在于 Manifest（M1），无需改动。
- 播放器 chrome 使用固定白/灰而非 `AppColors`，如主审核方要求严格主题化可再调整（播放页黑底场景不建议）。
- `VideoPlayerPage` 外接回调（`onOpenExternal/onShareFile`）优先于 `downloadsController`，downloads_page 仍走 controller 路径，行为未变。

## 5. 主控模型统一审核清单（由审核方勾选）

- [x] 文件边界未越界，未破坏 M1 冻结接口
- [x] 无重复造轮子（复用 `AppTypography`/`AppIcon`/`formatDuration`）
- [x] UI 符合 Precision Optical Utility（无 Emoji、字号 18/15/13px、热区 ≥44×44、按钮不折行、tabular 时长）
- [x] 全部测试与静态检查真实验收通过（analyze 0 issues；test 18/18），无放宽断言或跳过标记
- [x] 对共享文件的修改无合入冲突（pubspec / app_icons 均为追加式）