import 'package:litedl/core/models/download_models.dart';

/// 跨站跳转守卫：判断一次导航是否需要用户二次确认或直接静默拦截。
///
/// 纯 Dart 逻辑（不依赖 Flutter / WebView），便于单测。判定口径：
/// - 比较「可注册域名」而不是完整 host：`m.baidu.com` 与 `www.baidu.com` 同为
///   `baidu.com`，站内跳子域不打断浏览；
/// - IP、`localhost`、单段内网主机名整体比较；
/// - 只对 http/https 生效，`about:` / `intent://` 等交给协议白名单处理；
/// - 当前页面还没落到任何站点（`about:blank`）时，首个导航直接放行；
/// - 本次会话已访问过（或用户显式输入过）的站点不再重复询问，这样前进/后退
///   不会被弹框挡住；而拒绝过的站点下次点击仍会再次询问；
/// - 若目标域名或其所属主域（同类域名）已启用在黑名单中，则直接静默拦截。
enum CrossSiteVerdict { allow, ask, block }

class CrossDomainGuard {
  CrossDomainGuard({this.enabled = true});

  /// 是否启用跨站确认；由设置开关实时写入，关闭后一律放行（黑名单除外）。
  bool enabled;

  /// 常见多段公共后缀：命中时取最后三段作为站点（`news.sina.com.cn` → `sina.com.cn`）。
  ///
  /// 只收录确定的多段后缀，遇到未知后缀按最后两段处理——宁可把两个不同站点
  /// 判成同站（少弹框），也不要反过来把同站判成跨站（频繁打扰）。
  static const Set<String> multiPartSuffixes = <String>{
    'com.cn',
    'net.cn',
    'org.cn',
    'gov.cn',
    'edu.cn',
    'ac.cn',
    'com.hk',
    'com.tw',
    'com.mo',
    'co.jp',
    'co.uk',
    'co.kr',
    'com.au',
    'com.sg',
    'com.my',
    'com.br',
  };

  static final RegExp _ipv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');

  /// 默认自带的媒体文件名过滤词，不参与导航域名黑名单匹配以免误伤正常站点。
  static const Set<String> _mediaOnlyDefaultIds = <String>{'b1', 'b2'};

  /// 会话级已访问站点；只存站点键，规模与浏览过的站点数同阶。
  final Set<String> _visited = <String>{};

  String? _site;

  /// 当前页面所属站点键（如 `baidu.com`）；停在空文档时为 `null`。
  String? get currentSite => _site;

  /// 本次会话是否访问过该地址所在站点。
  bool hasVisited(String url) {
    final key = siteKeyOfUrl(url);
    return key != null && _visited.contains(key);
  }

  /// 主文档开始加载后调用：把当前站点迁到新地址并记为已访问。
  void enter(String url) {
    final key = siteKeyOfUrl(url);
    if (key == null) return;
    _site = key;
    _visited.add(key);
  }

  /// 判断目标 URL 的主机名是否命中启用的黑名单域名/同类主域或关键词规则。
  static bool matchesBlacklist(
    String targetUrl,
    Iterable<FilterRule> blacklist,
  ) {
    final uri = Uri.tryParse(targetUrl);
    if (uri == null) return false;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return false;
    final targetHost = uri.host.toLowerCase();
    if (targetHost.isEmpty) return false;
    final targetSite = siteKeyOfHost(targetHost);

    for (final rule in blacklist) {
      if (!rule.enabled) continue;
      if (_mediaOnlyDefaultIds.contains(rule.id)) continue;
      final normalized = _normalizeBlacklistToken(rule.keyword);
      if (normalized.isEmpty) continue;

      if (normalized.contains('.') && !normalized.contains(' ')) {
        if (targetHost == normalized ||
            targetHost.endsWith('.$normalized')) {
          return true;
        }
        final ruleSite = siteKeyOfHost(normalized);
        if (ruleSite != null &&
            targetSite != null &&
            ruleSite == targetSite) {
          return true;
        }
        continue;
      }

      if (normalized.length < 3) continue;
      if (targetHost.contains(normalized)) return true;
    }
    return false;
  }

  static String _normalizeBlacklistToken(String raw) {
    var value = raw.trim().toLowerCase();
    if (value.isEmpty) return '';
    if (value.contains('://')) {
      final parsed = Uri.tryParse(value);
      if (parsed != null && parsed.host.isNotEmpty) {
        value = parsed.host.toLowerCase();
      }
    }
    if (value.startsWith('*.')) {
      value = value.substring(2);
    } else if (value.startsWith('.')) {
      value = value.substring(1);
    }
    return value;
  }

  /// 判定是否要弹框或静默拦截。
  ///
  /// [userInitiated] 为 `true` 表示地址栏输入、点浏览记录、切 UA 等用户明确
  /// 发起的导航，直接放行并记为已访问，不打扰用户。
  CrossSiteVerdict check(
    String targetUrl, {
    bool userInitiated = false,
    Iterable<FilterRule> blacklist = const <FilterRule>[],
  }) {
    final target = siteKeyOfUrl(targetUrl);
    if (target == null) return CrossSiteVerdict.allow;
    if (userInitiated) {
      _visited.add(target);
      return CrossSiteVerdict.allow;
    }
    final current = _site;
    if (current == null || target == current) return CrossSiteVerdict.allow;
    if (_visited.contains(target)) return CrossSiteVerdict.allow;
    if (matchesBlacklist(targetUrl, blacklist)) return CrossSiteVerdict.block;
    if (!enabled) return CrossSiteVerdict.allow;
    return CrossSiteVerdict.ask;
  }

  /// URL → 站点键；非 http/https 或解析不出 host 时返回 `null`。
  static String? siteKeyOfUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    return siteKeyOfHost(uri.host);
  }

  /// host → 站点键。入参应已小写；空 host 返回 `null`。
  static String? siteKeyOfHost(String host) {
    final normalized = host.toLowerCase();
    if (normalized.isEmpty) return null;
    // IPv4 与 IPv6（`Uri.host` 已剥掉方括号，形如 `::1`）：整体比较，不做后缀归并。
    if (normalized.contains(':') || _ipv4.hasMatch(normalized)) {
      return normalized;
    }
    if (!normalized.contains('.')) return normalized;
    final parts = normalized.split('.');
    final lastTwo = parts.sublist(parts.length - 2).join('.');
    if (parts.length >= 3 && multiPartSuffixes.contains(lastTwo)) {
      return parts.sublist(parts.length - 3).join('.');
    }
    return lastTwo;
  }
}
