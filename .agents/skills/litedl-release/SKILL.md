---
name: litedl-release
description: >-
  Use this skill when the user asks to cut a LiteDL release ("发版"), bump the
  Flutter version/build number in pubspec.yaml, run Dart + Android + APK size
  release gates, create an annotated tag with structured Chinese release notes,
  and push to trigger GitHub Releases.
---

# LiteDL Release Runbook

Follow this sequence strictly whenever cutting a LiteDL release.

## Steps

1. **Inspect Working Tree and Commit History**
   - Run `git status -s` to check for uncommitted changes.
   - If dirty changes exist, ask the user whether to commit/include them before releasing.
   - Review commits since the previous tag (`git log <last-tag>..HEAD --oneline`, or `git log -n 20 --oneline` on first release) to prepare accurate Chinese release notes.

2. **Confirm Target Version and Build Number**
   - Read `version:` in `pubspec.yaml` (`<versionName>+<versionCode>`, e.g. `1.0.0+1`).
   - If the user did not specify both target semantic version (`1.0.1`) and incremented Android `versionCode` (`+2`), ask for explicit confirmation before editing `pubspec.yaml`.

3. **Sync Documentation / Changelog (Pre-Bump Commit)**
   - If `docs/CHANGELOG.md` or `docs/HANDOFF.md` needs a release summary update, update and commit docs first so the version-bump commit stays clean (modifying only `pubspec.yaml`).

4. **Bump `pubspec.yaml` and Run Full Release Gate**
   - Update `version: <ver>+<code>` in `pubspec.yaml` (preserving existing CRLF line endings).
   - Verify with `git status -s` that only `pubspec.yaml` changed for the bump.
   - Run the complete gate (all checks must exit `0`; `app-arm64-v8a-release.apk` must be **≤ 18 MiB**):
     - **Windows (PowerShell 5.1, `BypassSandbox: true` for flutter/gradle)**:
       ```powershell
       flutter analyze; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
       flutter test; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
       Push-Location android; .\gradlew.bat :app:testDebugUnitTest --tests "com.litedl.app.*" -x compileFlutterBuildDebug; $c = $LASTEXITCODE; Pop-Location; if ($c -ne 0) { exit $c }
       flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
       Get-Item build\app\outputs\flutter-apk\app-arm64-v8a-release.apk | ForEach-Object { if ($_.Length -gt 18874368) { throw "APK exceeds 18 MiB: $($_.Length)" }; "arm64 APK: $($_.Length) bytes" }
       ```
     - **macOS / Linux (bash)**:
       ```bash
       flutter analyze && flutter test && \
       (cd android && chmod +x gradlew && ./gradlew :app:testDebugUnitTest --tests "com.litedl.app.*" -x compileFlutterBuildDebug) && \
       flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols
       ```

5. **Commit Version Bump & Create Annotated Tag (Preserve Markdown Headings)**
   - Prepare two UTF-8 (no BOM) + LF scratch files (e.g. `<scratch-dir>/commit-v<ver>.md` and `<scratch-dir>/release-v<ver>.md`):
     - `commit-v<ver>.md`: First line `发布：v<ver>`, blank line, then grouped Chinese sections (`## 新增功能` / `## 安全与隐私` / `## 体验与界面改进` / `## 问题修复` as applicable).
     - `release-v<ver>.md`: Same grouped sections **without** the `发布：v<ver>` title line (since GitHub Release uses `LiteDL v<ver>` as title, and `.github/workflows/release.yml` prepends the tag body ahead of APK selection notes).
   - Commit `pubspec.yaml`:
     ```bash
     git add pubspec.yaml
     git commit -F "<scratch-dir>/commit-v<ver>.md"
     ```
   - Create annotated tag with `--cleanup=verbatim` so Git preserves `#` / `##` headings:
     ```bash
     git tag -a --cleanup=verbatim v<ver> -F "<scratch-dir>/release-v<ver>.md"
     git tag -l v<ver> -n30
     ```

6. **Push & Verify GitHub Actions Release Trigger**
   - Push `master` and `v<ver>` separately (avoid shell-specific `&&` assumptions in PowerShell 5.1):
     ```powershell
     git push origin master
     git push origin v<ver>
     ```
   - **Do NOT** run `gh release create` locally before CI finishes; `.github/workflows/release.yml` creates the release and attaches the 3 split APKs + `SHA256SUMS.txt`.
   - Confirm CI triggered and report both the Actions run URL and target Release URL (`https://github.com/zyTheGit/litedl/releases/tag/v<ver>`):
     ```powershell
     gh run list --workflow=release.yml --limit 3
     ```
   - After CI completes, inspect `gh release view v<ver>` (or adjust notes via `gh release edit` if needed).

## OS / Shell Differences & Pitfalls

- **Windows Sandbox**: `git` write operations (`add` / `commit` / `tag` / `push`), `gh` CLI (`APPDATA` config access), `flutter`, and `.\gradlew.bat` are blocked inside the Windows sandbox; run them with `BypassSandbox: true`.
- **Windows Gradle Locks**: If `flutter build apk --release` fails with `FileSystemException` on `classes.dex` or exit code `5`, run `Push-Location android; .\gradlew.bat --stop; Pop-Location` before retrying.
- **Android Unit Test Task Flag**: Always pass `-x compileFlutterBuildDebug` to `:app:testDebugUnitTest --tests "com.litedl.app.*"` (avoids `:shared_preferences_android` Robolectric baseline failure and Flutter debug bundle failure under Gradle).
- **Line Endings & Signing**: Preserve CRLF when editing `pubspec.yaml`; keep scratch message files, `.github/workflows/release.yml`, and skills as UTF-8 (no BOM) + LF. Note `android/app/build.gradle.kts` currently signs `release` with debug keys for sideload builds unless a release keystore is configured.
