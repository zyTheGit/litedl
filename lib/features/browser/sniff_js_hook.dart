import 'package:litedl/features/browser/sniff_media_rules.dart';

/// DOCUMENT_START 注入的 JS Hook 静态脚本集合。
///
/// 第二道无侵入嗅探：Hook `window.fetch`、`XMLHttpRequest` 与动态 `<video>/<source>` 节点，
/// 专抓无文件后缀视频流与 hls.js 动态请求。
///
/// **准入在 JS 侧先做一遍**（口径见 [SniffMediaRules]）：后缀或响应 Content-Type 命中
/// 媒体才上报，`.json/.js/.css/.png` 等静态资源与 `/api/xxx` 接口不再进候选，
/// 避免每条子请求都跨进程回调、白白占用探测并发；`.ts`/`.m4s` 单分片同样丢弃。
///
/// 通过 `window.flutter_inappwebview.callHandler('sniffCapture', {...})` 上报。
class SniffJsHook {
  const SniffJsHook._();

  static const handlerName = 'sniffCapture';

  static const String source = r'''
(function () {
  'use strict';
  if (window.__sniffHookInstalled) { return; }
  window.__sniffHookInstalled = true;

  var pending = [];

  function deliver(payload) {
    try {
      payload.pageUrl = window.location.href;
      if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
        window.flutter_inappwebview.callHandler('sniffCapture', payload);
      } else {
        pending.push(payload);
        if (pending.length > 0 && !window.__sniffRetrySet) {
          window.__sniffRetrySet = true;
          setTimeout(function () {
            window.__sniffRetrySet = false;
            var p = pending.splice(0, pending.length);
            p.forEach(function (x) { deliver(x); });
          }, 300);
        }
      }
    } catch (e) {}
  }

  // ---- 准入正则：与 Dart 侧 SniffMediaRules 保持同一口径 ----
  var RE_PLAYLIST = /^(m3u8|m3u|mpd)$/;
  var RE_VIDEO = /^(mp4|m4v|mkv|webm|mov|flv|f4v|3gp|3g2|avi|wmv|wmv3|mpg|mpeg|ogv|rmvb|rm|vob|asf)$/;
  var RE_SEGMENT = /^(ts|m4s)$/;
  var RE_AUDIO = /^(mp3|m4a|m4b|aac|flac|wav|ogg|oga|opus|wma)$/;
  var RE_ASSET = /^(js|mjs|css|map|json|html|htm|xhtml|xml|txt|csv|md|pdf|png|jpg|jpeg|gif|webp|svg|ico|bmp|avif|heic|woff|woff2|ttf|otf|eot|zip|rar|7z|gz|apk|wasm)$/;

  function extOf(u) {
    var p = String(u || '').split('#')[0].split('?')[0].toLowerCase();
    var slash = p.lastIndexOf('/');
    var name = slash < 0 ? p : p.substring(slash + 1);
    var dot = name.lastIndexOf('.');
    if (dot < 0 || dot === name.length - 1) { return ''; }
    return name.substring(dot + 1);
  }

  function isMediaExt(x) { return RE_PLAYLIST.test(x) || RE_VIDEO.test(x); }

  function isSegment(u) { return RE_SEGMENT.test(extOf(u)); }

  function looksLikeVideoType(t) {
    if (!t) { return false; }
    t = String(t).toLowerCase().split(';')[0].trim();
    return t.indexOf('video/') === 0 || t.indexOf('mpegurl') >= 0 ||
           t.indexOf('matroska') >= 0 || t.indexOf('mp2t') >= 0 ||
           t.indexOf('dash+xml') >= 0 || t.indexOf('quicktime') >= 0;
  }

  function isGenericType(t) {
    t = String(t || '').toLowerCase().split(';')[0].trim();
    return t.indexOf('octet-stream') >= 0 || t.indexOf('force-download') >= 0 ||
           t.indexOf('application/download') >= 0 || t.indexOf('application/x-download') >= 0;
  }

  // trust：来自 <video>/<source> 的 src，元素本身即媒体，允许无后缀。
  function absoluteUrl(u) {
    try { return new URL(String(u), window.location.href).href; }
    catch (e) { return String(u); }
  }

  function sniff(url, type, mime, trust) {
    if (!url) { return; }
    // 相对路径（fetch('/hls/master.m3u8')、<video src="...">）必须先按页面地址解析，
    // 否则会被 /^https?:/i 直接过滤。
    var u = absoluteUrl(url);
    if (!/^https?:/i.test(u)) { return; }
    var ext = extOf(u);
    if (RE_SEGMENT.test(ext)) { return; }
    var m = mime ? String(mime).toLowerCase().split(';')[0].trim() : '';
    if (m) {
      if (looksLikeVideoType(m)) { deliver({ url: u, type: type || 'video', mime: m }); return; }
      if (isGenericType(m) && isMediaExt(ext)) { deliver({ url: u, type: type || 'video', mime: m }); return; }
      return;
    }
    if (isMediaExt(ext)) { deliver({ url: u, type: type || 'video', mime: '' }); return; }
    if (RE_AUDIO.test(ext) || RE_ASSET.test(ext)) { return; }
    if (ext === '' && trust) { deliver({ url: u, type: type || 'video', mime: '' }); }
  }

  // ---- fetch ----
  var origFetch = window.fetch;
  if (origFetch) {
    window.fetch = function (input, init) {
      var u = typeof input === 'string' ? input : (input && input.url);
      var p = origFetch.apply(this, arguments);
      try {
        if (isMediaExt(extOf(u))) {
          sniff(u, 'fetch');
        } else if (p && typeof p.then === 'function') {
          // 无媒体后缀：等响应头确认是视频才上报，避免 /api/* 接口污染候选
          p.then(function (res) {
            try {
              var ct = (res && res.headers && res.headers.get('content-type')) || '';
              if (ct) { sniff(u, 'fetch-response', ct); }
            } catch (e) {}
          }).catch(function () {});
        }
      } catch (e) {}
      return p;
    };
  }

  // ---- XMLHttpRequest：后缀或响应头 Content-Type 命中才上报 ----
  var XHR = XMLHttpRequest.prototype;
  XHR.__sniffOpen = XHR.open;
  XHR.open = function (method, url, async, user, password) {
    try {
      this.__sniffUrl = url;
      if ('get' === String(method).toLowerCase()) { sniff(url, 'xhr'); }
    } catch (e) {}
    return XHR.__sniffOpen.apply(this, arguments);
  };
  XHR.__sniffSend = XHR.send;
  XHR.send = function (body) {
    var thiz = this;
    try {
      this.addEventListener('load', function () {
        try {
          if (thiz.__sniffDelivered) { return; }
          var ct = (thiz.getResponseHeader('Content-Type') || '').toLowerCase();
          if (looksLikeVideoType(ct)) {
            thiz.__sniffDelivered = true;
            // responseURL 是浏览器给出的最终绝对地址（含重定向），优先于 open() 的原始参数。
            sniff(thiz.responseURL || thiz.__sniffUrl, 'xhr-response', ct);
          }
        } catch (e) {}
      });
    } catch (e) {}
    return XHR.__sniffSend.apply(this, arguments);
  };

  // ---- 动态 <video>/<source> ----
  function injectMedia(el) {
    if (!el || el.__sniffMediaInjected) { return; }
    el.__sniffMediaInjected = true;
    var src = el.getAttribute && el.getAttribute('src');
    if (src) { sniff(src, 'video', '', true); }
    try {
      el.addEventListener('loadedmetadata', function () {
        var cur = el.currentSrc || el.getAttribute('src');
        if (cur) { sniff(cur, 'video', '', true); }
      });
      el.addEventListener('loadeddata', function () {
        var cur = el.currentSrc || el.getAttribute('src');
        if (cur) { sniff(cur, 'video', '', true); }
      });
    } catch (e) {}
  }

  function scan(root) {
    if (!root || !root.querySelectorAll) { return; }
    try {
      var list = root.querySelectorAll('video, source');
      for (var i = 0; i < list.length; i++) { injectMedia(list[i]); }
    } catch (e) {}
  }

  try { scan(document); } catch (e) {}
  try {
    new MutationObserver(function (entries) {
      for (var i = 0; i < entries.length; i++) {
        var nodes = entries[i].addedNodes;
        for (var j = 0; j < nodes.length; j++) {
          var n = nodes[j];
          if (n && n.nodeType === 1) {
            var tag = n.tagName;
            if (tag === 'VIDEO') { injectMedia(n); }
            scan(n);
          }
        }
      }
    }).observe(document.documentElement || document, { childList: true, subtree: true });
  } catch (e) {}
})();
''';

  /// 判断原生层捕获的请求是否需要进入候选列表（口径见 [SniffMediaRules]）。
  static bool shouldCaptureNative(String url, {String? mimeType}) =>
      SniffMediaRules.rejectReason(url, mimeType: mimeType) == null;
}

/// 由 URL 推断候选来源类型（探测前展示用）。
String? inferSourceTypeFromUrl(String url) {
  final ext = SniffMediaRules.extensionOf(url);
  if (ext.isEmpty) return null;
  if (SniffMediaRules.playlistExtensions.contains(ext)) return 'M3U8';
  if (SniffMediaRules.videoExtensions.contains(ext)) return ext.toUpperCase();
  return null;
}
