---
name: litedl-device-verify
description: >-
  Use this skill whenever an ADB Android device is connected and you need to
  capture live UI screenshots, verify native Intent/WebView/button interactions,
  or profile idle CPU and frame jank (SurfaceFlinger / gfxinfo) for LiteDL on
  Windows PowerShell 5.1.
---

# LiteDL Live Device Verification Runbook

Run real-device checks alongside offline gates whenever UI layout, icons,
WebView behavior, native Intent launches, or animation smoothness change.

## Prerequisites

- Resolve `adb` portably and check device status first (try sandboxed `adb` first; switch to `BypassSandbox: true` only if `adb` reports no devices):
  ```powershell
  $adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
  if (-not (Test-Path $adb)) { $adb = 'adb' }
  & $adb devices -l
  ```
- Install the freshly built ARM64 APK before measuring (`BypassSandbox: true` for Flutter/Gradle builds):
  ```powershell
  & $adb install -r build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
  ```

## Workflows

### 1. Lossless Screenshot Capture & Visual Audit
Never pipe `adb shell screencap -p` through PowerShell `>` redirection (text encoding corrupts PNG bytes). Pull from `/sdcard/` and inspect every image with `read_file`:
```powershell
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
if (-not (Test-Path $adb)) { $adb = 'adb' }
$out = '.\scratch\verify_screen.png'
& $adb shell screencap -p /sdcard/litedl_v.png
& $adb pull /sdcard/litedl_v.png $out
& $adb shell rm -f /sdcard/litedl_v.png
```
Verify: contrast in Light/Dark mode, no clipped `CustomPainter` icons, alignment of ruler labels (e.g. `8 推荐`), ripple/hover feedback, and no blank/corrupted WebView frames.

### 2. System Intent & Foreground Activity Verification
When testing buttons that open Android system settings (battery optimization, SAF picker, external player):
```powershell
& $adb shell "dumpsys window | grep -E 'mCurrentFocus|mFocusedApp'"
```
Confirm focus actually transitioned out of `com.litedl.app/.MainActivity` to the target system dialog/settings activity, then capture a screenshot and test returning with `input keyevent 4` (`BACK`).

### 3. Idle CPU & Frame Spin Audit
Detect hidden rebuild loops (e.g. continuous `AnimatedTheme` lerps or background timers) after cold start + 5s settle:
```powershell
& $adb shell am force-stop com.litedl.app
Start-Sleep -Milliseconds 500
& $adb shell am start -n com.litedl.app/.MainActivity | Out-Null
Start-Sleep -Seconds 5
$pid = (& $adb shell pidof com.litedl.app).Trim()
& $adb shell "top -b -n 2 -d 1 -H -p $pid" | Select-String -Pattern "$pid |\.raster|\.ui|Dart"
$sv = (& $adb shell "dumpsys SurfaceFlinger --list | grep 'SurfaceView.*litedl.*BLAST'").Trim()
& $adb shell "dumpsys SurfaceFlinger --latency '$sv'" | Select-Object -Last 3
Start-Sleep -Seconds 1
& $adb shell "dumpsys SurfaceFlinger --latency '$sv'" | Select-Object -Last 3
```
**Pass criteria**: UI + `*.raster` CPU near `0.0%` at idle, and last `SurfaceFlinger` frame timestamps remain unchanged over 1 second.

### 4. Drawer / Modal Transition Jank Profiling (Before vs. After)
Measure actual GPU/SurfaceView and Android HWUI overlay frame drops across animations:
- Clear both `gfxinfo` and the SurfaceFlinger BLAST layer before triggering the tap/back action:
  ```powershell
  & $adb shell dumpsys gfxinfo com.litedl.app reset | Out-Null
  & $adb shell "dumpsys SurfaceFlinger --latency-clear '$sv'" | Out-Null
  & $adb shell input tap <x> <y>
  Start-Sleep -Milliseconds 1200
  & $adb shell dumpsys gfxinfo com.litedl.app | Select-String -Pattern "Total frames|Janky frames|percentile|Number Missed"
  & $adb shell "dumpsys SurfaceFlinger --latency '$sv'"
  ```
- Inspect frame deltas (`(t[i] - t[i-1]) / 1e6`): flag intervals `> 20ms` as jank and `> 34ms` as severe stalls on 60Hz displays. Also confirm `com.litedl.app/com.litedl.app.MainActivity` overlay window does not rack up `FlutterImageView` HWUI stalls.

## Pitfalls on Test Devices

- **Gboard Chinese IME**: `adb shell input text "<url>"` gets mangled if Pinyin mode is active; switch keyboard layout first or open pages from History/Clipboard when driving `BrowserPage` via ADB.
- **No `python` binary**: Use PowerShell arithmetic/scripts when parsing `SurfaceFlinger` timestamps.
- **Truthful Reporting**: Always state the exact device model, Android SDK, tested flows, inspected screenshots, measured metrics, and any untested edge cases (e.g. lower Android versions or concurrent multi-task downloading).
