import 'dart:convert';

/// 单个 ABI 安装包信息，由发版 CI 生成在 GitHub Releases 的 `update.json` 中。
class UpdateApkAsset {
  const UpdateApkAsset({
    required this.url,
    required this.sha256,
    this.size = 0,
  });

  final String url;
  final String sha256;
  final int size;

  static UpdateApkAsset? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final url = raw['url'];
    if (url is! String || url.trim().isEmpty) return null;
    final sha = raw['sha256'];
    final size = raw['size'];
    return UpdateApkAsset(
      url: url.trim(),
      sha256: sha is String ? sha.trim().toLowerCase() : '',
      size: size is num && size > 0 ? size.toInt() : 0,
    );
  }
}

/// 取基础 versionCode：Flutter `--split-per-abi` 会给 APK 的 versionCode 叠加
/// `abiVersionCode * 1000`（armeabi-v7a +1000、arm64-v8a +2000、x86_64 +4000），
/// 所以设备上报的原始 versionCode 与 pubspec 的基础值不一致；清单也带 +4000 偏移以
/// 兼容旧版客户端。统一只取千位以下作比较，基础 versionCode 须保持在 1..999。
int normalizeVersionCode(int raw) => raw <= 0 ? raw : raw % 1000;

/// 应用更新清单：`versionCode` 是判断新旧的唯一依据，`versionName` 仅用于展示。
class UpdateManifest {
  const UpdateManifest({
    required this.versionName,
    required this.versionCode,
    required this.changelog,
    required this.apks,
  });

  final String versionName;
  final int versionCode;
  final String changelog;
  final Map<String, UpdateApkAsset> apks;

  /// 解析失败（非法 JSON / 缺关键字段）返回 null，调用方应视为本次检查失败。
  static UpdateManifest? tryParse(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final versionName = decoded['versionName'];
      final versionCode = decoded['versionCode'];
      if (versionName is! String || versionName.trim().isEmpty) return null;
      if (versionCode is! num || versionCode.toInt() <= 0) return null;
      final normalizedCode = normalizeVersionCode(versionCode.toInt());
      if (normalizedCode <= 0) return null;
      final changelog = decoded['changelog'];
      final apks = <String, UpdateApkAsset>{};
      final rawApks = decoded['apks'];
      if (rawApks is Map) {
        for (final entry in rawApks.entries) {
          final asset = UpdateApkAsset.tryParse(entry.value);
          if (asset != null) apks[entry.key.toString()] = asset;
        }
      }
      return UpdateManifest(
        versionName: versionName.trim(),
        versionCode: normalizedCode,
        changelog: changelog is String ? changelog.trim() : '',
        apks: Map.unmodifiable(apks),
      );
    } catch (_) {
      return null;
    }
  }

  bool isNewerThan(int currentVersionCode) => versionCode > currentVersionCode;

  /// 按设备声明的 ABI 优先级，取第一个存在对应安装包的架构。
  UpdateApkAsset? apkForAbis(List<String> abis) {
    for (final abi in abis) {
      final asset = apks[abi];
      if (asset != null) return asset;
    }
    return null;
  }

  /// 本地通知摘要：取更新说明第一行有效文字，并去掉 Markdown 标题符号。
  String get notificationText {
    for (final line in changelog.split('\n')) {
      final cleaned = line.trim().replaceFirst(RegExp(r'^#+\s*'), '');
      if (cleaned.isNotEmpty) return cleaned;
    }
    return '点击查看更新内容并升级';
  }
}
