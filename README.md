# LiteDL

面向 Android 7.0+（`minSdk 24`）的轻量无损视频下载器，采用 **Flutter UI + Android Kotlin 单主写原生下载引擎** 架构，零 FFmpeg、零转码、`arm64-v8a` Release 安装包体积严格控制在 **≤ 18 MiB**。

---

## 核心特性

### 1. 并发下载与无损封装
- **协议与格式**：支持 HLS（`.m3u8`，含 AES-128 解密、Discontinuity / 多码率自适应与 fMP4/TS 分片）与直链下载；支持无损封装为 `MP4`、`MKV` 或 `TS`（仅选流与解复用重构，不二次重编码）。
- **画质与调度**：默认优先选择 `H.265` 编码流；支持 `1～32` 单任务线程数、并发任务队列与拖拽/置顶抢占、全局令牌桶限速（预设与自定义 `KB/s`）以及 SAF 自定义下载保存目录。
- **单主写引擎**：Kotlin `DownloadEngine` 独占 SQLite 写入，通过前台服务（`DownloadService`）与唤醒锁保活，锁屏息屏稳定续传。

### 2. 内置嗅探浏览器与播放器
- **双层无侵入嗅探**：原生 `shouldInterceptRequest` 旁路采集请求与 `Referer` / `Cookie` / `User-Agent`，叠加 `DOCUMENT_START` JS Hook 捕获动态媒体地址；支持黑白名单实时过滤与推荐流标记。
- **轻量化交互**：空态占位按需懒加载 WebView，切离「嗅探」Tab 或最小化应用自动冻结媒体与 JS 定时器，点击「关闭页面」卸载释放内存；支持下拉刷新、跨站跳转与弹窗（`window.open` / `target="_blank"`）拦截。
- **在线试播与全屏播放**：透传防盗链请求头试播验证，支持画布左右滑切进度、倍速（`0.5x～2.0x`）与横屏画幅自适应全屏切换。

### 3. 安全与隐私加固
- 禁用系统备份（`android:allowBackup="false"`）与 WebView 本地文件/地理定位访问，默认开启 Safe Browsing。
- 默认开启「防 WebRTC 泄露 IP」（`DOCUMENT_START` 屏蔽 `RTCPeerConnection` 与 `getUserMedia`）。
- 跨主域跳转与 `HTTPS → HTTP` 降级重定向自动剥离敏感头（`Cookie` / `Authorization` / 降级 `Referer`）；下载完成后自动脱敏数据库中的 `Cookie`。
- 监听默认网络与 VPN 切换并自动清空 `OkHttp` 连接池；内置 `直连 / HTTP / SOCKS5` 应用内代理开关，统一作用于嗅探 WebView、下载引擎与在线试播。

---

## 下载与安装

前往 GitHub Releases 获取构建产物：<https://github.com/zyTheGit/litedl/releases>

- **主流真机推荐**：`LiteDL-<tag>-arm64-v8a.apk`（64 位 ARM，约 9.8 MiB）
- **老旧 32 位设备**：`LiteDL-<tag>-armeabi-v7a.apk`
- **x86_64 模拟器**：`LiteDL-<tag>-x86_64.apk`
- **完整性校验**：发布页附带 `SHA256SUMS.txt`，可在下载目录执行 `sha256sum -c SHA256SUMS.txt` 校验。

> **发布状态（2026-12-06）**：`v1.0.0` Tag 已推送，但首次自动发布在 verify 阶段失败（CI runner 上缺少 `gradlew` / `gradlew.bat` / `gradle-wrapper.jar` 包装脚本，未随仓库提交），Releases 暂无附件。当前可按下方「本地开发与验证」自行构建；补齐 Gradle Wrapper 后重跑发布工作流即可恢复自动分包。

> 注：当前工程 Release 包使用侧载签名（debug keystore），首次安装或从其他签名版本覆盖时如提示签名冲突，需先卸载旧版本。

---

## 目录结构

```text
lib/
├── main.dart / app.dart                    # 应用入口与 3-Tab 主壳（下载 / 嗅探 / 设置）
├── core/{models,gateway,storage}/          # 数据模型、Platform Channel 网关与 SharedPreferences 存储
├── features/{downloads,browser,player,settings}/  # 业务域页面、控制器与弹窗组件
└── shared/{theme,utils,widgets}/           # 双主题 Token、格式化工具与线性矢量图标
android/app/src/main/kotlin/com/litedl/app/
├── MainActivity.kt                         # Channel 桥接、SAF 目录授权与电池优化设置跳转
├── engine/                                 # 探测、调度、限速、网络安全支持与前台下载服务
└── muxer/                                  # Media3 无损解复用、同步偏移修正与 MKV/MP4 封装
test/                                       # Dart 单测与 Widget 测试
android/app/src/test/kotlin/com/litedl/app/ # 原生 JVM 单测
.github/workflows/release.yml               # Tag (v*) 触发验证、分包构建与自动发布流程
.agents/skills/litedl-release/SKILL.md      # 项目发版操作规范技能
```

---

## 本地开发与验证

### 环境要求
- Flutter `3.47.5`（stable，Dart `3.13.4`）
- JDK 17 与 Android SDK（`minSdk 24` / `targetSdk 36`）

### 常用命令

**Windows PowerShell 5.1**：
```powershell
flutter pub get
flutter analyze; if ($LASTEXITCODE -eq 0) { flutter test }
Push-Location android; .\gradlew.bat :app:testDebugUnitTest --tests "com.litedl.app.*" -x compileFlutterBuildDebug; $c = $LASTEXITCODE; Pop-Location; exit $c
flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols
```

**macOS / Linux (bash)**：
```bash
flutter pub get
flutter analyze && flutter test
(cd android && chmod +x gradlew && ./gradlew :app:testDebugUnitTest --tests "com.litedl.app.*" -x compileFlutterBuildDebug)
flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols
```

### 发版流程
1. 更新 [pubspec.yaml](pubspec.yaml) 中的 `version: <versionName>+<versionCode>` 并提交；
2. 创建保留 Markdown 标题的附注 Tag（`git tag -a --cleanup=verbatim v<versionName> -F release-notes.md`）；
3. 推送分支与 Tag（`git push origin master` 与 `git push origin v<versionName>`），由 [release.yml](.github/workflows/release.yml) 自动跑完校验并发布至 GitHub Releases；完整规范见 [litedl-release 技能](.agents/skills/litedl-release/SKILL.md)。

---

## 相关文档

- 需求规格与验收判据：[docs/PRD.md](docs/PRD.md)
- 系统架构与协议契约：[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- 视觉与交互规范：[docs/UI_UX_SPEC.md](docs/UI_UX_SPEC.md)
- 阶段交接与基线：[docs/HANDOFF.md](docs/HANDOFF.md)
- 仓库开发规范：[AGENTS.md](AGENTS.md)

