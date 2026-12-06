/// 地址栏输入归一化：补全协议、识别裸域名、按 UA 模式选搜索引擎与移动站点。
///
/// 纯字符串逻辑，不依赖 Flutter/WebView，便于单测。
class UrlInputNormalizer {
  const UrlInputNormalizer._();

  /// 桌面版搜索引擎（与抓取端一致）。
  static const String desktopSearchPrefix = 'https://www.baidu.com/s?wd=';

  /// 手机版搜索引擎：手机版 UA 下走移动站，避免百度返回桌面版结果页。
  static const String mobileSearchPrefix = 'https://m.baidu.com/s?wd=';

  /// 已知站点的移动版域名。键为去掉 `www.` 后的基名。
  ///
  /// 只收录确定存在的移动站，避免用通用 `www → m` 猜测导致 404。
  static const Map<String, String> mobileHosts = <String, String>{
    'baidu.com': 'm.baidu.com',
    'bilibili.com': 'm.bilibili.com',
    'iqiyi.com': 'm.iqiyi.com',
    'youku.com': 'm.youku.com',
    'v.qq.com': 'm.v.qq.com',
    'sohu.com': 'm.sohu.com',
    'weibo.com': 'm.weibo.com',
    'douban.com': 'm.douban.com',
    'kuaishou.com': 'm.kuaishou.com',
    'mgtv.com': 'm.mgtv.com',
    'acfun.cn': 'm.acfun.cn',
    '1905.com': 'm.1905.com',
    'cctv.com': 'm.cctv.com',
    '163.com': 'm.163.com',
    'taobao.com': 'm.taobao.com',
    'jd.com': 'm.jd.com',
  };

  /// 把原始输入解析为最终要加载的 URL；空输入返回 `null`。
  ///
  /// - 完整 `http(s)://` 地址原样使用；
  /// - 裸域名（含 `.` 且无空格）补 `https://`；
  /// - 其余按关键词搜索，手机版模式用移动搜索站；
  /// - 手机版模式下命中 [mobileHosts] 时替换为移动站域名。
  static String? normalize(String raw, {required bool desktopUa}) {
    final input = raw.trim();
    if (input.isEmpty) return null;

    final direct = asDirectUrl(input);
    if (direct == null) {
      final prefix = desktopUa ? desktopSearchPrefix : mobileSearchPrefix;
      return '$prefix${Uri.encodeComponent(input)}';
    }
    return desktopUa ? direct : toMobileUrl(direct);
  }

  /// 识别「可直接访问的地址」，识别不出返回 `null`（交给搜索引擎）。
  static String? asDirectUrl(String input) {
    final parsed = Uri.tryParse(input);
    if (parsed != null &&
        (parsed.scheme == 'http' || parsed.scheme == 'https') &&
        parsed.host.isNotEmpty) {
      return input;
    }
    // 裸域名：必须含点、无空格、无 Scheme，且形如 host.tld 或 host.tld/path。
    if (input.contains(' ') || input.contains('\n')) return null;
    if (!input.contains('.')) return null;
    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(input)) return null;

    final candidate = Uri.tryParse('https://$input');
    if (candidate == null || candidate.host.isEmpty) return null;
    if (!_hostPattern.hasMatch(candidate.host)) return null;
    return 'https://$input';
  }

  /// 命中已知站点时换成移动版域名；无匹配或已是移动站则原样返回。
  static String toMobileUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return url;
    final mapped = mobileHost(uri.host);
    if (mapped == null || mapped == uri.host) return url;
    return uri.replace(host: mapped).toString();
  }

  /// 求出某个 host 对应的移动站域名；无需替换返回 `null`。
  static String? mobileHost(String host) {
    final lower = host.toLowerCase();
    if (lower.startsWith('m.')) return null;
    final bare = lower.startsWith('www.') ? lower.substring(4) : lower;
    return mobileHosts[bare];
  }

  /// 命中移动站时换回桌面站；无匹配或本就不是移动站则原样返回。
  ///
  /// 基名含子域（如 `v.qq.com`）直接还原为键本身，二段域名补 `www.`。
  static String toDesktopUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return url;
    final host = uri.host.toLowerCase();
    if (!host.startsWith('m.')) return url;

    String? key;
    for (final entry in mobileHosts.entries) {
      if (entry.value == host) {
        key = entry.key;
        break;
      }
    }
    if (key == null) return url;
    final target = key.split('.').length >= 3 ? key : 'www.$key';
    if (target == host) return url;
    return uri.replace(host: target).toString();
  }

  static final RegExp _hostPattern =
      RegExp(r'^[a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?)*\.[a-zA-Z]{2,}$');
}
