# LiteDL 专项需求文档：HLS 独立音轨解析与双轨无损合流（PRD v1.0 Draft）

> 关联基线：[PRD.md](PRD.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [UI_UX_SPEC.md](UI_UX_SPEC.md)  
> 版本状态：`v1.0 Draft`（P1 / 下一迭代通用协议能力增强）

---

## 1. 背景、目标与架构约束

### 1.1 问题背景
以 X（Twitter `video.twimg.com`）及大量现代流媒体站为代表的 HLS 源普遍采用**音画分离传输**：Master Playlist 中 `#EXT-X-STREAM-INF` 仅承载视频轨，并通过 `AUDIO="<group-id>"` 属性指向独立的 `#EXT-X-MEDIA:TYPE=AUDIO` 媒体清单。

当前 LiteDL 基线存在两处协议短板，导致此类站点在内置浏览器嗅探或粘贴链接下载后**成品无声**：
1. `SourceProber.kt` 仅解析 `#EXT-X-STREAM-INF`，未解析 `#EXT-X-MEDIA:TYPE=AUDIO` 及其关联的音频清单。
2. `MuxPipeline.kt` 仅接受单一 `MuxInput` 流，尚不支持「独立视频流 + 独立音频流」双轨解复用与无损合流输出。

### 1.2 核心目标
在不引入平台特化爬虫、不破坏轻量定位的前提下，补齐 HLS（RFC 8216）协议层通用能力：
- 支持 Master Playlist 中 `#EXT-X-MEDIA:TYPE=AUDIO` 音轨组解析与变体关联；
- 支持视频轨 + 独立音频轨统一队列并发下载、全局限速与断点续传；
- 复用 Android Media3 Extractor + `MediaMuxer` / `SimpleMkvMuxer` 实现零 FFmpeg 双轨无损合流（输出 `.mp4` 或 `.mkv`），使内置浏览器嗅探天然兼容 X 等音画分离 HLS 站点。

### 1.3 架构硬约束（不可突破）
- **零 FFmpeg 与零本地转码**：严禁引入 FFmpeg 或软件重编码库，全程无损透传。
- **包体积红线**：Android `arm64-v8a` Release APK 严格控制 **≤ 18 MB**（仅复用已有 Media3 Extractor 能力）。
- **冻结契约向后兼容**：`MethodChannel("com.litedl.app/engine")`、`EventChannel("com.litedl.app/engine/events")` 仅允许向后兼容的增量可选字段扩展；`LosslessRemuxer.exportTask(task, units, tempDir): RemuxOutcome` 方法签名保持不变，重封装失败必须保留 `tempDir` 临时分片。
- **单文件规模棘轮规则**：对存量超 400 行文件（`SourceProber.kt`、`MuxPipeline.kt`、`DownloadEngine.kt`、`download_models.dart`、`task_sheet.dart`）实行**只减不增**；新增解析、合流与 UI 选择逻辑必须拆入新文件（单文件 ≤ 400 行）。

### 1.4 明确非目标（Non-Goals）
- **不做站点专属解析器**：不内置 YouTube（InnerTube / JS 签名解密 / PO Token）或 X 推文页面爬虫（GraphQL / Syndication）。
- **本期不含 DASH（`.mpd`）解析**：专注标准 HLS 音画分离场景。
- **不扩展非主流编码矩阵**：本期聚焦 HLS 主流编码 **H.264 / H.265 + AAC**，不新增 VP9 / AV1 / Opus 封装器适配。
- **不破坏存量单轨任务**：既有普通 M3U8、MP4 直链、MKV 直链任务及历史 SQLite 数据必须零回归兼容。

---

## 2. 功能需求（FR-1 ~ FR-6）

### FR-1：HLS Master Playlist 独立音轨解析（RFC 8216）
1. **解析 `#EXT-X-MEDIA:TYPE=AUDIO` 标签**：
   - 提取并规范化属性：`GROUP-ID`、`URI`（执行相对路径/根路径 URL 归一化）、`NAME`、`LANGUAGE`、`DEFAULT`（`YES`/`NO`）、`AUTOSELECT`（`YES`/`NO`）、`CHANNELS`、`CODECS`。
   - 按 `GROUP-ID` 分组保存候选音轨集合；同一 `GROUP-ID` 内按原始声明顺序保留。
2. **绑定 `#EXT-X-STREAM-INF` 与音轨组**：
   - 读取变体 `AUDIO="..."` 属性，将对应 `GROUP-ID` 的音轨列表关联到该视频变体。
   - **默认选轨优先级**（同一 `GROUP-ID` 内）：
     1. `DEFAULT=YES` 且含有效 `URI` 的音轨；
     2. `AUTOSELECT=YES` 且含有效 `URI` 的音轨；
     3. 组内首个含有效 `URI` 的音轨；
     4. 若该组所有音轨均省略 `URI`（RFC 8216 允许以此声明音频已复用在视频流内），或变体未声明 `AUDIO` 属性，则视作**普通单轨流**，按既有单轨流程处理。
3. **变体排序兼容**：保留既有「按分辨率降序，同分辨率下优先 H.265（`hvc1`/`hev1`），再按码率降序」的选流逻辑。

### FR-2：独立音轨 Media Playlist 解析与校验
1. **支持的音频分片形态**：
   - **fMP4 音频**：`#EXT-X-MAP` + `.m4s` / `.mp4` 切片（现代站点与 X 常见形态）；
   - **MPEG-TS 音频**：`.ts` 切片（含伪装头跳过兼容）；
   - **纯 ADTS 音频**：`.aac` 切片。
2. **加密与 DRM 一致性校验**：
   - 独立音轨可自带 `#EXT-X-KEY:METHOD=AES-128`（Key URL 与 IV 独立于视频轨管理，支持边下边解密）。
   - 视频轨或音频轨任一方出现 `SAMPLE-AES` / Widevine / FairPlay 等 DRM 标记，整条任务标记 `isDrm = true` 并阻断创建，提示「暂不支持 DRM 受保护视频」。
3. **直播流与体积估算**：
   - 任一轨缺少 `#EXT-X-ENDLIST`（且非 VOD）即视为直播流（`isLive = true`），阻断下载防止无限拉取。
   - 体积估算：当变体具备 `BANDWIDTH` 与时长时，优先累加视频估算字节与选中音轨估算字节（音轨若无独立码率信息可不虚报）。

### FR-3：双轨并发下载、统一进度与断点续传
1. **统一工作单元与共享调度**：
   - 视频分片与音频分片统一写入 `download_units` 表（通过轨道类型与所属索引区分），共用同一任务的单任务并发线程上限（1～32）、全局最大同时任务数（1～5）、队列置顶抢占及 `GlobalTokenBucket` 全局实时限速。
   - 下载前分别准备视频轨与音频轨分片清单：若音频轨清单拉取失败（如 403/404），任务创建或初始化立即失败报错，**严禁静默退化为无声任务**。
2. **临时目录隔离命名**：
   - 在 `temp/{taskId}/` 下严格隔离视频与音频的 init map 与分片文件路径（例如 `v_init.mp4` / `v_{index}.seg` 与 `a_init.mp4` / `a_{index}.seg`），避免覆盖冲突。
3. **统一进度聚合**：
   - `totalUnits = videoUnits + audioUnits`，`completedUnits = completedVideoUnits + completedAudioUnits`。
   - 对 UI 展示单一平滑总进度条，直至双轨全部 `DONE` 后统一进入 `MERGING` 阶段。
4. **中途切换画质（`switchQuality`）联动**：
   - 当用户切换至新画质变体时，同步检查新变体绑定的 `AUDIO` 组：
     - 若用户此前选择了特定语言/名称的音轨，优先在新 `AUDIO` 组中匹配同 `LANGUAGE` + `NAME`（其次同 `LANGUAGE`），无匹配时回落至新组默认音轨；
     - 事务清理旧 `temp/{taskId}/` 分片与旧 `download_units` 后，重建新视频轨 + 新音频轨单元并恢复调度，全程保留任务名称、请求头与输出格式。

### FR-4：零 FFmpeg 双轨无损合流
1. **双轨合流输出矩阵**：

| 视频轨输入 | 音频轨输入 | 输出 `.mp4`（默认） | 输出 `.mkv`（单选） | 输出 `.ts`（单选） |
| --- | --- | --- | --- | --- |
| `fMP4` | `fMP4` | 双路 `FragmentedMp4Extractor` → `MediaMuxer` | 双路 `FragmentedMp4Extractor` → `SimpleMkvMuxer` | **禁用**（提示不支持） |
| `TS` | `TS` / `ADTS` / `fMP4` | 对应 Media3 Extractor（`TsExtractor` / `AdtsExtractor` / `FragmentedMp4Extractor`）双路解复用 → `MediaMuxer` | 对应 Media3 Extractor 双路解复用 → `SimpleMkvMuxer` | **禁用**（提示不支持） |
| `fMP4` | `TS` / `ADTS` | 对应 Media3 Extractor 双路解复用 → `MediaMuxer` | 对应 Media3 Extractor 双路解复用 → `SimpleMkvMuxer` | **禁用**（提示不支持） |

2. **时间戳对齐与单调保护**：
   - 双轨解复用后分别提取首帧 PTS，统一归零（或取双轨较小起始 PTS 为基准偏移），防止双轨首帧时间戳差距过大导致播放器起播静音或画面卡顿。
   - 对每条轨道写入样本执行 PTS 非递减钳位保护，避免个别异常分片触发 Android `MediaMuxer.writeSampleData()` 抛时间戳异常。
3. **编码合法性门禁**：
   - 支持视频 `H.264`（`video/avc`）/ `H.265`（`video/hevc`）+ 音频 `AAC`（`audio/mp4a-latm`）。
   - 若独立音轨实际编码为非 AAC 格式（如 AC-3、E-AC-3、Opus 等当前 `MediaMuxer` / `SimpleMkvMuxer` 未支持的编码），合流阶段必须明确返回失败提示并**保留 `tempDir`**，严禁丢弃音轨静默输出无声视频。

### FR-5：内置浏览器嗅探与双层预览协同
1. **嗅探降噪规则不变**：
   - [sniff_media_rules.dart](../lib/features/browser/sniff_media_rules.dart) 继续执行「仅准入视频/Master Playlist」原则，持续拦截纯音频 URL（`.m4a`/`.aac`/`audio/*`）与单分片（`.ts`/`.m4s`），避免 X 等页面播放时嗅探列表被碎片与单独音轨刷屏。
2. **第一层元信息速览与第二层试播预览**：
   - `probeSniffSummary` 增加可选音画分离标识（如 `hasSeparateAudio`），便于提示多轨特性。
   - 点击「预览」时仍将 Master Playlist URL 与捕获的 `Referer / User-Agent / Cookie` 透传给内置 `video_player`（Media3/ExoPlayer 原生即支持播放带 `#EXT-X-MEDIA:TYPE=AUDIO` 的 Master Playlist），确保预览有声。

### FR-6：UI 与交互规范（Precision Optical Utility）
严格遵循 [UI_UX_SPEC.md](UI_UX_SPEC.md)（18/15/13px 字号层级、平面分组 + `1px` 分隔线、禁止列表项胶囊徽章、热区 ≥ 44×44px、按钮单行不折行）：
1. **零噪音默认体验（单音轨场景）**：
   - 当选中视频变体仅关联 0 或 1 条独立音轨（如 X 绝大多数视频）时，静默默认选中，**不额外增加表单控件**。
2. **多音轨选择器（≥ 2 条音轨时显示）**：
   - 在新建任务与切换画质底部弹窗中，当当前选中变体关联 `≥ 2` 条有效独立音轨时，展示紧凑的「音轨」选择行（展示 `NAME · LANGUAGE`，如 `English · en`），默认选中 FR-1 规则选出的主音轨。
3. **输出容器联动校验**：
   - 当选中变体为音画分离流时：
     - 若全局默认输出格式为 `TS`，新建弹窗自动回退选中 `MP4`；
     - `TS` 格式分段项置灰不可选，并在格式说明区域给出简洁提示：「音画分离流不支持 TS 直拼，请选择 MP4 或 MKV」。

---

## 3. 跨层契约、持久化与模块化设计

### 3.1 Platform Channel 向后兼容扩展（`com.litedl.app/engine`）
所有新增字段均采用**可选增量扩展**，保证旧调用方与现有测试零破坏：
- **`VideoVariant`（`probeUrl` 返回及 `variantsJson` 持久化）**：
  - 新增 `hasSeparateAudio: bool`（默认 `false`）；
  - 新增 `audioGroupId: String?`；
  - 新增 `audioTracks: List<AudioTrackOption>`（包含 `groupId`、`url`、`name`、`language`、`isDefault`、`autoSelect`、`channels`、`codecs`）。
- **`SniffSummary`（`probeSniffSummary` 返回）**：
  - 新增 `hasSeparateAudio: bool`（默认 `false`）。
- **`createTask` / `switchQuality` 请求参数**：
  - 新增可选 `selectedAudioUrl: String?`（未传或为空时由原生按 FR-1 默认策略自动选取）。
- **`DownloadTaskRecord`（`listTasks` 与 `EventChannel` 快照）**：
  - 新增可选 `selectedAudioUrl: String?`、`audioLabel: String?`（无独立音轨时为 `null` / 空）。

### 3.2 SQLite Schema 演进（`TaskDatabase.kt`）
- 需将 `DB_VERSION` 从 `1` 升级为 `2`，通过 `onUpgrade` 执行幂等增量 `ALTER TABLE`（不重建/清空用户现有任务）：
  - `download_tasks` 新增：`selected_audio_url TEXT DEFAULT ''`、`audio_label TEXT DEFAULT ''`；
  - `download_units` 新增：`track_type TEXT NOT NULL DEFAULT 'VIDEO'`（取值 `VIDEO` / `AUDIO`）及 `init_map_path TEXT DEFAULT ''`（隔离视频与音频各自 `init.mp4`）。
- > **执行提醒**：进入开发阶段真正修改 `TaskDatabase` 表结构与 `onUpgrade` 迁移前，须按安全规范先向用户确认 Schema 变更方案。

### 3.3 模块拆分建议（遵循 >400 行文件只减不增）
- **Kotlin 原生侧新增模块**：
  - `engine/HlsAudioParser.kt`：纯 Kotlin 解析 `#EXT-X-MEDIA:TYPE=AUDIO`、音轨组映射、默认选轨与切换画质时的音轨偏好匹配（无 Android 依赖，可完整 JVM 单测）。
  - `muxer/DualTrackMuxPipeline.kt`：双路 `Extractor` 协同解复用、PTS 归零对齐与 `MediaMuxer` / `SimpleMkvMuxer` 输出管线。
- **Flutter UI 侧新增模块**：
  - `features/downloads/audio_track_selector.dart`：多音轨紧凑选择组件与 `TS` 格式互斥提示。

---

## 4. 边界场景与容错矩阵

| 场景 | 预期行为 | 失败保留策略 |
| --- | --- | --- |
| `#EXT-X-MEDIA:TYPE=AUDIO` 无 `URI` 字段 | 视作音频已内嵌在视频流，按既有单轨逻辑下载与导出（保留 `MP4/MKV/TS` 全选） | 不适用 |
| 视频分片为 `TS`、音轨为 `fMP4` 或 `ADTS`（异构混搭） | `DualTrackMuxPipeline` 按各自轨道形态独立匹配 Extractor，统一合流为 `.mp4` / `.mkv` | 合流失败保留 `tempDir` |
| 仅视频加密、或仅音频加密、或双轨各自独立 AES-128 Key | `download_units` 按分片独立携带 `key_url` 与 `key_iv`，`UnitWorker` 各自解密 | 单分片失败重试 3 次，超限标 `FAILED` 保留断点 |
| 音频轨地址 403 / 404 / 过期 | 立即失败并报错（含轨道标识），禁止静默忽略音轨产出无声成品 | 保留已下载视频分片与任务状态供重试 |
| 音轨与视频轨总时长存在轻微差异（如 0.2s～1.0s） | 双轨均正常写完各自全部样本至 EOS 后结束封装，不因先结束的短轨提前截断长轨 | 正常完成 |
| 音频编码为 AC-3 / E-AC-3 / Opus 等非 AAC 编码 | 在创建/解复用轨道校验阶段明确提示「暂不支持该音频编码，当前仅支持 AAC 音轨合流」 | 保留 `tempDir` |
| 强制杀进程或网络中断恢复 | 已完成 `VIDEO` 与 `AUDIO` 单元维持 `DONE`，重启仅续传剩余 `PENDING` 单元并正常进入双轨合流 | 断点完整保留 |

---

## 5. 可验证验收标准（AC-1 ~ AC-5）

1. **AC-1（解析与选轨单测）**：新增 Kotlin JVM 单测覆盖标准 X 风格 Master Playlist（音画分离 fMP4）、多语言音轨 `DEFAULT/AUTOSELECT` 优先级、无 `URI` 内嵌回退、`AUDIO` DRM/LIVE 拦截，全部通过。
2. **AC-2（双轨合流单测）**：新增 Kotlin JVM/Robolectric 单测覆盖 `fMP4+fMP4 → MP4/MKV`、`TS+ADTS/fMP4 → MP4/MKV`、PTS 偏移对齐，以及异常音频编码失败时保留 `tempDir` 不删除，全部通过。
3. **AC-3（双轨下载与断点续传）**：使用 `MockWebServer` 验证双轨加密分片并发下载、进度单调递增至 100%、`pause/resume` 跳过已完成音视频分片及 `switchQuality` 联动切换音轨。
4. **AC-4（工程门禁与包体积）**：`flutter analyze` 无告警、`flutter test` 全通过、`:app:testDebugUnitTest` 全通过；`flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols` 生成的 `app-arm64-v8a-release.apk` **≤ 18 MB**。
5. **AC-5（真机端到端实测）**：连接 Android 真机安装验证包，在内置浏览器打开含音画分离 HLS 流的真实视频页（含 X 视频推文）：
   - 嗅探列表不出现碎片/纯音频刷屏；
   - 在线试播预览画面与声音正常；
   - 分别导出 `.mp4` 与 `.mkv`，实机播放音画同步且无声画错位；
   - 按 `litedl-device-verify` 留存真机截图与核验结果。

---

## 6. 建议迭代拆分

| 阶段 | 范围与核心交付 | 阶段门禁 |
| --- | --- | --- |
| **Phase 1：纯逻辑解析层** | `HlsAudioParser.kt` + 扩展 `EngineModels.kt` / `SourceProber.kt` 对接 Master Playlist 音轨解析 | `SourceProber` / `HlsAudioParser` JVM 单测通过 |
| **Phase 2：双轨调度与持久化** | `TaskDatabase` 增量升级（确认后执行）、`DownloadEngine` 双轨单元生成/进度聚合/切换画质联动 | `MockWebServer` 双轨下载与断点续传单测通过 |
| **Phase 3：双轨无损合流** | `DualTrackMuxPipeline.kt` + `LosslessRemuxer` 路由接入双轨合流（`.mp4` / `.mkv`）与 PTS 对齐 | 双轨 Muxer 单测与异常保留 `tempDir` 验证通过 |
| **Phase 4：Flutter 契约与 UI** | `download_models.dart`、`audio_track_selector.dart`、弹窗多音轨选择与 `TS` 格式互斥联动 | `flutter analyze` + `flutter test` 全通过 |
| **Phase 5：体积门禁与真机验收** | Release 分包体积检查 + 真机浏览器 X 视频嗅探、有声预览与 `.mp4`/`.mkv` 导出播放实测 | APK ≤ 18 MB 且真机实测通过 |
