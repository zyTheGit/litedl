# LiteDL 本地开发与发版指南

面向 Android 7.0+（`minSdk 24`）的轻量无损视频下载器，采用 **Flutter UI + Android Kotlin 单主写原生下载引擎** 架构，零 FFmpeg、零转码、`arm64-v8a` Release 安装包体积严格控制在 **≤ 18 MiB**。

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
├── AppLockHelper.kt                        # 系统生物识别/锁屏凭据与 FLAG_SECURE 窗口保护
├── PlayerControlChannel.kt                 # 屏幕常亮、窗口亮度与媒体音量原生通道
├── engine/                                 # 探测、调度、限速、SSRF/网络安全支持与前台下载服务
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

---

## 发版流程

1. 更新 [pubspec.yaml](../pubspec.yaml) 中的 `version: <versionName>+<versionCode>` 并提交；
2. 创建保留 Markdown 标题的附注 Tag（`git tag -a --cleanup=verbatim v<versionName> -F release-notes.md`）；
3. 推送分支与 Tag（`git push origin master` 与 `git push origin v<versionName>`），由 [release.yml](../.github/workflows/release.yml) 自动跑完校验并发布至 GitHub Releases；完整规范见 [litedl-release 技能](../.agents/skills/litedl-release/SKILL.md)。

> **版本号约定**：`<versionCode>`（build number）须保持在 **1..999**。Flutter `--split-per-abi` 会给 APK 的 versionCode 叠加 `abiVersionCode * 1000`（armeabi-v7a +1000、arm64-v8a +2000、x86_64 +4000），设备 `PackageManager` 读到的是叠加后的值。发版工作流在 `update.json` 写入 `4000 + versionCode`（如 `1.0.4+5` → `4005`）以兼容直接比较原始 versionCode 的旧客户端；客户端更新比较统一按 `versionCode % 1000` 还原基础版本号。

---

## 相关文档

- 需求规格与验收判据：[PRD.md](PRD.md)
- 系统架构与协议契约：[ARCHITECTURE.md](ARCHITECTURE.md)
- 视觉与交互规范：[UI_UX_SPEC.md](UI_UX_SPEC.md)
- 阶段交接与基线：[HANDOFF.md](HANDOFF.md)
- 仓库开发规范：[../AGENTS.md](../AGENTS.md)
