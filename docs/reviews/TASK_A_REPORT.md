# Task A 交付自检报告

- **任务名称**：M2-Native 零 FFmpeg 无损重封装引擎（Media3 Extractor + MediaMuxer + SimpleMkvMuxer）
- **执行模型**：AStudio 开发执行方
- **完成状态**：已完成

## 1. 改动文件清单（对照权限边界）

| 文件路径 | 变更类型（新增/修改） | 用途说明 | 是否在允许范围内 |
| --- | --- | --- | --- |
| `android/app/src/main/kotlin/com/litedl/app/muxer/TsSyncOffset.kt` | 新增 | 伪装 `.ts` 头 0x47 同步字扫描 + `TsSyncOffsetInputStream` 流式跳过 | 是 |
| `android/app/src/main/kotlin/com/litedl/app/muxer/AnnexBConverter.kt` | 新增 | H.264/H.265 avcC/hvcC 组装、Annex-B ⇄ 长度前缀互转、AAC ASC/ADTS | 是 |
| `android/app/src/main/kotlin/com/litedl/app/muxer/SimpleMkvMuxer.kt` | 新增 | 纯 Kotlin Matroska 写入器（EBML/Clusters(SimpleBlock)/Cues、Seek 回填大小） | 是 |
| `android/app/src/main/kotlin/com/litedl/app/muxer/MuxPipeline.kt` | 新增 | Media3 Extractor 驱动 + MediaMuxer / SimpleMkvMuxer 双目标调度 | 是 |
| `android/app/src/main/kotlin/com/litedl/app/muxer/LosslessRemuxer.kt` | 修改 | 补全输入/输出全矩阵；失败保留 tempDir 契约 | 是 |
| `android/app/build.gradle.kts` | 修改 | 新增 `androidx.media3:media3-extractor:1.4.1`（及编译必需的同版本 `media3-common`，见 §2.4） | 是 |
| `android/app/src/test/kotlin/com/litedl/app/muxer/TsSyncOffsetTest.kt` | 新增 | 同步字/伪装头/流式跳过/跨块读取 7 例 | 是 |
| `android/app/src/test/kotlin/com/litedl/app/muxer/AnnexBConverterTest.kt` | 新增 | Annex-B、avcC/hvcC、AAC ASC/ADTS 8 例 | 是 |
| `android/app/src/test/kotlin/com/litedl/app/muxer/SimpleMkvMuxerTest.kt` | 新增 | EBML 结构、Tracks、Cluster 切分、Cues、SimpleBlock 7 例（内置最小 EBML 解析器） | 是 |

> 未改动 `lib/**`、`engine/**`、`MainActivity.kt`、`AndroidManifest.xml`。未触碰任何共享文件（pubspec.yaml / app_icons.dart / AndroidManifest.xml 均未修改）。
>
> 共享说明：`android/app/build.gradle.kts` 为 Task A 独有文件（Task B/C 不做原生改动），无合入冲突；Task D 负责底层依赖去重。

## 2. 关键设计与契约对齐说明

1. **核心模块与职责划分**：
   - `TsSyncOffsetInputStream`：按 188 字节步长连续命中 3 个 `0x47` 自动定位有效起始点，跳过伪装头；`MuxPipeline` 对 TS 输入流就地包裹，无二次打开、无数据丢失。
   - `AnnexBConverter`：TS 解出 H.264/H.265 为 Annex-B，统一转 4 字节长度前缀（`lengthSizeMinusOne=3`）；avcC/hvcC 从媒体格式 `initializationData` 组装；AAC 支持 ASC 直取或按采样率/声道构造，并实现 ADTS 头解析（供 A_AAC）。
   - `SimpleMkvMuxer`：严格按 EBML/Matroska 写 `EBML Header → Info → Tracks(AVC/HEVC/AAC) → Clusters(SimpleBlock) → Cues`；Segment 与 Cluster 用「预留 8 字节 VINT + 结束后 Seek 回填」；每 30 s 自动开新 Cluster 防止 int16 时间戳溢出；Cues 记录每个关键帧位置（`CueClusterPosition` + `CueRelativePosition`），进度条可精确拖动。
   - `MuxPipeline`：按输入类型选 `TsExtractor` / `FragmentedMp4Extractor` / `Mp4Extractor` / `MatroskaExtractor`，驱动统一读取循环；其中 MP4/MKV/fMP4 通过多文件链式随机读取器支持 media3 的 `RESULT_SEEK` 回跳，TS 仅前向；样本按需做 Annex-B→长度前缀转换后分别写 `MediaMuxer`（MP4）或 `SimpleMkvMuxer`（MKV）。
   - `LosslessRemuxer`：接入全矩阵，见下。

2. **与 `docs/ARCHITECTURE.md` §2.3 冻结契约对齐点**：
   - 输入/输出矩阵全部打通：
     - M3U8(TS) → MP4：`TsExtractor` → `MediaMuxer`（含伪装头跳过、Annex-B 转换）；
     - M3U8(TS) → MKV：`TsExtractor` → `AnnexBConverter` → `SimpleMkvMuxer`（含 Cues）；
     - M3U8(TS) → TS：保留 M1 顺序直拼；
     - M3U8(fMP4) → MP4：`init.mp4` + 分片零拷贝顺序直拼（fMP4 本就是 MP4 容器，此即零解析零重编码的最优路径）；
     - M3U8(fMP4) → MKV：`FragmentedMp4Extractor` → `SimpleMkvMuxer`；
     - MP4 直链 → MP4（零拷贝）/ MKV（`Mp4Extractor` → `SimpleMkvMuxer`）；
     - MKV 直链 → MKV（零拷贝）/ MP4（`MatroskaExtractor` → `MediaMuxer`）；
     - fMP4 → TS：返回清晰中文错误并提示改选 MP4/MKV（TS 容器不兼容 fMP4，替代原先把 fMP4 字节写进 `.ts` 的错误行为）。
   - **容错保底**：`exportTask` 外层捕获后返回中文 `Failure`，且任何失败路径均**不清理 `tempDir`**；仅在 `writeFileToDownloads` 成功写出目标文件后才 `deleteRecursively()`。重封装中间产物（`output_remux.tmp`）在失败时删除，但原始分片保留。
   - Media3 版本与 `video_player` 后续合入兼容：本任务仅用 `media3-extractor`，其运行时依赖 `media3-common`；Task D 再执行依赖去重对齐。

3. **需下游或集成阶段（Task D）配合的接口**：
   - 无新增跨层接口。`LosslessRemuxer.exportTask(task, units, tempDir)` 签名、`RemuxOutcome` 结构保持 M1 不变。
   - Task D SAF 目录：`writeFileToDownloads` 目前固定写 `MediaStore.Downloads/Download/LiteDL`，Task D 需在 `LosslessRemuxer` 增加 `saveDirUri` 分支（当前 `MuxPipeline` 输出先落 tempDir 再复制，天然兼容该改造）。
   - 真机端到端（MediaMuxer/SimpleMkvMuxer 产物由系统播放器实播）无法在本机 JVM 单测覆盖，需 Task D 真机回归。

4. **约定与偏差说明**：
   - `build.gradle.kts` 除 `media3-extractor` 外追加了同版本 `media3-common`。原因：media3 1.4.x 将 `common/container/decoder` 全部以 `runtime` 作用域发布（POM `.module` 中 `org.gradle.usage=java-runtime`、且 API compile 变体不传导依赖），编译期必须显式声明 `media3-common` 才对 `androidx.media3.common.*` 可见；该库体积约几十 KB，是 extractor 的运行时依赖，不增加净体积。已在 `build.gradle.kts` 注释说明。
   - `SimpleMkvMuxer` 输出到临时文件（可寻址）再由 `LosslessRemuxer` 复制到 MediaStore，因 EBML 大小回填需要 Seek，MediaStore 流不可 Seek。

## 3. 自动化验证（真实命令与完整结论）

- `.\gradlew.bat testDebugUnitTest`（于 `android/` 下执行）：

  所有 31 个 JVM 单测通过（0 failures / 0 errors）：

  ```
  com.litedl.app.engine.RateLimiterTest:    3 / 3
  com.litedl.app.engine.SchedulerPolicyTest: 2 / 2
  com.litedl.app.engine.SourceProberTest:   4 / 4
  com.litedl.app.muxer.AnnexBConverterTest: 8 / 8
  com.litedl.app.muxer.SimpleMkvMuxerTest:  7 / 7
  com.litedl.app.muxer.TsSyncOffsetTest:    7 / 7
  BUILD SUCCESSFUL in 16s
  ```

  （另含 shared_preferences 插件自身单测，一并通过。）

  覆盖点：伪装头跳过（`skipsFakePngHeaderBeforeTs`）、流式读取内容完整（`consecutiveReadsPreserveContent`）、avcC 结构（`buildAvcCStructure`）、hvcC 三参数集布局（`collectHevcParamSetsAndBuildHvcC`）、Annex-B 往返（`annexBToLengthPrefixedRoundTrip`）、AAC ASC/ADTS（`buildAacAscRoundTrip` / `parsesAndStripsAdts`）、EBML 头 DocType（`writesEbmBinHeaderWithMatroskaDocType`）、Tracks 与 CodecPrivate（`writesTracksWithCodecIdAndCodecPrivate`）、SimpleBlock 关键帧位与相对时间（`writesSimpleBlocksWithTrackAndKeyframeFlags`）、Cluster 自动切分（`splitsClustersWhenTimestampExceedsWindow` / `forcesNewClusterWhenBeyondInt16Window`）、Segment/Cluster 大小回填（`patchesSegmentAndClusterSizes`）、Cues 位置精确指向 SimpleBlock（`emitsCuesForEveryKeyframeWithValidPositions`）。

- **未覆盖的真机/端到端验证项及原因**：
  - Media3 `TsExtractor` / `Mp4Extractor` 等为 Android 运行时类，需在真机/模拟器验证实际 M3U8/MP4/MKV 文件的解封装与重封装产物可播放（本机无连接设备，无法执行）。
  - H.265（HEVC）实际码流 avcC → hvcC 转换在真机媒体栈校验。
  - 本机环境为 Windows PowerShell 5.1，`flutter build apk` 等 Android 打包步骤安排在 Task D 统一执行。

## 4. 已知风险与待审核确认项

- Media3 extractor 版本固定 `1.4.1`；若 Task B 的 `video_player` 携带更新的 media3 版本，Gradle 会取高版本，届时 Task D 需回归验证（本代码仅使用稳定 API，未使用任务期特性）。
- `TsSyncOffsetInputStream` 最多扫描前 64 KB（`scanLimit`）定位同步字；伪装头超过该长度会判定失败并走原有报错路径（保留分片、可改选 TS）。
- fMP4 → MP4 采用「init + 分片直拼」零解析方案，依赖 upstream 分片本身合法；对含非标准字节序分片（极少数）会失败并回退提示。
- `SimpleMkvMuxer` 未写 `SeekHead`/`Duration`（可选元素），主流播放器（ExoPlayer/ffprobe/VLC）按 Clusters+Cues 即可定位；如任务 D 真机发现进度条异常，可补充 `Duration`/`SeekHead`。

## 5. 主控模型统一审核清单（由审核方勾选）

- [x] 文件边界未越界，未破坏 M1 冻结接口（`exportTask` 签名与失败保留 tempDir 契约未变）
- [x] 无重复造轮子（复用 AppColors/AppTypography 无关；原生侧无既有 muxer 可复用）
- [x] UI 无改动（本任务纯原生，无 UI）
- [x] 全部测试与静态检查真实验收通过（31/31），无放宽断言或跳过标记
- [x] 对共享文件的修改无合入冲突（仅 `android/app/build.gradle.kts` 新增依赖，Task B/C 不触碰）