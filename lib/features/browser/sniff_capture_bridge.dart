import 'package:flutter/foundation.dart';
import 'package:litedl/features/browser/sniff_controller.dart';
import 'package:litedl/features/browser/sniff_debug_page.dart';
import 'package:litedl/features/browser/sniff_js_hook.dart';
import 'package:litedl/features/browser/sniff_media_rules.dart';

/// 在「平台回调」与「嗅探状态」之间做一次收口：
/// - 命中的请求进入 [SniffController] 候选列表；
/// - 全部判定结果写入 [SniffDebugLog]，供诊断页排查「为什么没嗅到」。
///
/// 纯 Dart（不依赖 WebView 类型），便于单测。
class SniffCaptureBridge {
  SniffCaptureBridge({required this.sniff, required this.log});

  final SniffController sniff;
  final SniffDebugLog log;

  /// 原生层 `shouldInterceptRequest` 旁路回调。
  ///
  /// 未命中的子资源（图片/脚本/样式）不落流水，仅记录「像媒体却被丢弃」的请求，
  /// 否则单页数百条子请求会瞬间冲掉 300 条环形缓冲。
  void recordNative({
    required String url,
    required String pageTitle,
    String pageName = '',
    String? mimeType,
    String? referer,
    Map<String, String> headers = const {},
  }) {
    if (url.isEmpty) return;
    final reason = SniffMediaRules.rejectReason(url, mimeType: mimeType);
    if (reason == null) {
      log.add(SniffDebugKind.nativeHit, shortenUrl(url), mimeType);
      // 合并请求头：Referer 优先取显式参数，其后是 WebView/CookieManager 补全的完整头。
      final merged = <String, String>{...headers};
      if (referer != null && referer.isNotEmpty) merged['Referer'] = referer;
      sniff.capture(
        url: url,
        pageTitle: pageTitle,
        pageName: pageName,
        mimeType: mimeType,
        headers: merged,
      );
      return;
    }
    // 只记录「看着像媒体却被丢弃」的请求，普通子资源/接口不落流水。
    if (!looksMediaLike(url, mimeType)) return;
    log.add(SniffDebugKind.nativeSkip, shortenUrl(url), reason);
  }

  /// JS Hook（[SniffJsHook.handlerName]）上报。
  ///
  /// [fromMediaElement] 为真表示来自 `<video>/<source>` 的 `src`，
  /// 允许无后缀直出流（如 `/stream/12345`）。
  void recordJs({
    required String url,
    required String pageTitle,
    String pageName = '',
    String? mimeType,
    bool fromMediaElement = false,
    Map<String, String> headers = const {},
  }) {
    if (url.isEmpty) return;
    final reason = SniffMediaRules.rejectReason(
      url,
      mimeType: mimeType,
      fromMediaElement: fromMediaElement,
    );
    if (reason != null) {
      if (looksMediaLike(url, mimeType)) {
        log.add(SniffDebugKind.jsSkip, shortenUrl(url), reason);
      }
      return;
    }
    log.add(SniffDebugKind.jsHit, shortenUrl(url), mimeType);
    sniff.capture(
      url: url,
      pageTitle: pageTitle,
      pageName: pageName,
      mimeType: mimeType,
      headers: headers,
      fromMediaElement: fromMediaElement,
    );
  }

  /// 网页 `console.*` 输出。
  void recordConsole(
    String message, {
    String? level,
    String? source,
    int? line,
  }) {
    final text = message.trim();
    if (text.isEmpty) return;
    final fileName = (source ?? '').split('/').last;
    final where = fileName.isEmpty
        ? ''
        : ' $fileName${line == null || line <= 0 ? '' : ':$line'}';
    log.add(SniffDebugKind.console, text, '${level ?? 'LOG'}$where');
  }

  void recordSystem(String message, [String? detail]) =>
      log.add(SniffDebugKind.system, message, detail);

  /// 粗筛疑似媒体请求（只服务调试流水，不参与嗅探判定）。
  @visibleForTesting
  static bool looksMediaLike(String url, String? mimeType) {
    final lower = url.toLowerCase();
    if (RegExp(r'\.(m3u8|mp4|mkv|ts|m4s|flv|mpd)(\?|#|$)').hasMatch(lower)) {
      return true;
    }
    final mime = (mimeType ?? '').toLowerCase();
    return mime.contains('mpegurl') ||
        mime.contains('video/') ||
        mime.contains('matroska');
  }

  /// 长 URL 折叠成「主机 + 路径尾部」，保证流水一行可读。
  static String shortenUrl(String url) {
    if (url.length <= 96) return url;
    final uri = Uri.tryParse(url);
    if (uri == null) return '…${url.substring(url.length - 72)}';
    final path = uri.path;
    final tail = path.length <= 48 ? path : '…${path.substring(path.length - 48)}';
    return '${uri.host}$tail';
  }
}
