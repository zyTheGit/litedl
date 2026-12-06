/// 嗅探候选的「是不是视频」准入判定（纯 Dart、无框架依赖、可单测）。
///
/// 三处共用同一口径，避免「JS 侧放行、原生侧拒绝」的分裂：
/// 1. [SniffJsHook.shouldCaptureNative]：原生旁路 `shouldInterceptRequest`；
/// 2. [SniffController.capture]：落列表前兜底；
/// 3. [SniffJsHook.source] 内联 JS：同名正则集合（改动时两边同步）。
///
/// 核心原则：**只有拿到媒体证据才准入**——
/// - 后缀命中播放列表/视频容器；
/// - 或响应 `Content-Type` 明确是视频 / HLS / DASH；
/// - `<video>/<source>` 的 `src` 额外受信任（元素本身即媒体，允许无后缀）。
///
/// 无后缀、无 MIME、无元素上下文的请求（典型是 `/api/play/info?id=1` 这类接口）
/// 一律丢弃，不再进候选、不再浪费探测并发。
class SniffMediaRules {
  const SniffMediaRules._();

  /// 播放列表：HLS / DASH 清单，是本项目的首要下载目标。
  static const Set<String> playlistExtensions = {'m3u8', 'm3u', 'mpd'};

  /// 视频容器后缀（不含单分片）。
  static const Set<String> videoExtensions = {
    'mp4', 'm4v', 'mkv', 'webm', 'mov', 'flv', 'f4v',
    '3gp', '3g2', 'avi', 'wmv', 'wmv3', 'mpg', 'mpeg',
    'ogv', 'rmvb', 'rm', 'vob', 'asf',
  };

  /// 单分片后缀：HLS/DASH 切片单独入列表会刷屏，统一丢弃。
  static const Set<String> segmentExtensions = {'ts', 'm4s'};

  /// 纯音频后缀：属于媒体但不是视频。
  static const Set<String> audioExtensions = {
    'mp3', 'm4a', 'm4b', 'aac', 'flac', 'wav', 'ogg', 'oga', 'opus', 'wma',
  };

  /// 明确的静态资源 / 文档后缀：命中即丢，不落调试流水。
  static const Set<String> assetExtensions = {
    'js', 'mjs', 'css', 'map', 'json', 'html', 'htm', 'xhtml', 'xml',
    'txt', 'csv', 'md', 'pdf', 'png', 'jpg', 'jpeg', 'gif', 'webp',
    'svg', 'ico', 'bmp', 'avif', 'heic', 'woff', 'woff2', 'ttf', 'otf',
    'eot', 'zip', 'rar', '7z', 'gz', 'apk', 'wasm',
  };

  /// 取 URL 路径末段的扩展名（小写、不含点）；无扩展名返回空串。
  static String extensionOf(String url) {
    final path = url.split('#').first.split('?').first.toLowerCase();
    final slash = path.lastIndexOf('/');
    final name = slash < 0 ? path : path.substring(slash + 1);
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1);
  }

  static bool hasMediaExtension(String url) {
    final ext = extensionOf(url);
    return playlistExtensions.contains(ext) || videoExtensions.contains(ext);
  }

  /// `Content-Type` 是否是视频 / 播放列表（`; charset=...` 已剥离）。
  static bool isMediaMime(String mime) {
    final m = mime.toLowerCase().split(';').first.trim();
    if (m.isEmpty) return false;
    return m.startsWith('video/') ||
        m.contains('mpegurl') ||
        m.contains('matroska') ||
        m.contains('mp2t') ||
        m.contains('dash+xml') ||
        m.contains('quicktime');
  }

  static bool isAudioMime(String mime) =>
      mime.toLowerCase().split(';').first.trim().startsWith('audio/');

  /// 传输层「不分类型」的通用 MIME：此时可信度交还给后缀。
  static bool isGenericMime(String mime) {
    final m = mime.toLowerCase().split(';').first.trim();
    return m.contains('octet-stream') ||
        m == 'binary/octet-stream' ||
        m.contains('force-download') ||
        m.contains('application/download') ||
        m.contains('application/x-download');
  }

  /// 返回 `null` 表示准入；否则返回丢弃原因（直接作为调试流水 detail）。
  ///
  /// [fromMediaElement] 为真时表示 URL 来自 `<video>/<source>` 的 `src`，
  /// 允许「无后缀且无 MIME」的形态（常见的 `/stream/12345` 直出流）。
  static String? rejectReason(
    String url, {
    String? mimeType,
    bool fromMediaElement = false,
  }) {
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return '非 HTTP(S) 资源';
    }
    final ext = extensionOf(url);
    if (segmentExtensions.contains(ext)) return 'HLS 分片 .$ext';

    final mediaExt = playlistExtensions.contains(ext) || videoExtensions.contains(ext);
    final mime = (mimeType ?? '').toLowerCase().split(';').first.trim();

    if (mime.isNotEmpty) {
      if (isMediaMime(mime)) return null;
      if (isAudioMime(mime)) return '音频流 $mime';
      // CDN 常把 mp4/m3u8 统一标成 octet-stream，这种情况下后缀更可信。
      if (isGenericMime(mime) && mediaExt) return null;
      return 'MIME $mime 非视频';
    }

    if (mediaExt) return null;
    if (audioExtensions.contains(ext)) return '音频 .$ext';
    if (assetExtensions.contains(ext)) return '静态资源 .$ext';
    if (ext.isNotEmpty) return '非视频后缀 .$ext';
    if (fromMediaElement) return null;
    return '无后缀且无媒体 MIME';
  }
}
