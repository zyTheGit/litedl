import 'package:flutter/foundation.dart';

enum ProxyMode {
  none('NONE', '直连'),
  http('HTTP', 'HTTP'),
  socks5('SOCKS5', 'SOCKS5');

  const ProxyMode(this.wire, this.label);
  final String wire;
  final String label;

  static ProxyMode fromWire(String? raw) => switch (raw?.toUpperCase()) {
        'HTTP' => ProxyMode.http,
        'SOCKS5' => ProxyMode.socks5,
        _ => ProxyMode.none,
      };
}

@immutable
class ProxyConfig {
  const ProxyConfig({
    this.mode = ProxyMode.none,
    this.host = '',
    this.port = 0,
  });

  final ProxyMode mode;
  final String host;
  final int port;

  bool get isActive =>
      mode != ProxyMode.none && host.trim().isNotEmpty && port >= 1 && port <= 65535;

  /// Android WebView `ProxyConfig` 接受 `http://` 与 `socks://` 前缀。
  String get webViewProxyUrl {
    final cleanHost = host.trim();
    return switch (mode) {
      ProxyMode.http => 'http://$cleanHost:$port',
      ProxyMode.socks5 => 'socks://$cleanHost:$port',
      ProxyMode.none => '',
    };
  }

  String get summaryLabel {
    if (!isActive) return '直连（系统默认）';
    return '${mode.label} ${host.trim()}:$port';
  }

  String? validate() {
    if (mode == ProxyMode.none) return null;
    final clean = host.trim();
    if (clean.isEmpty || clean.contains(RegExp(r'\s'))) {
      return '请输入有效代理地址（如 127.0.0.1）';
    }
    if (port < 1 || port > 65535) {
      return '端口范围需在 1 ～ 65535 之间';
    }
    return null;
  }

  ProxyConfig copyWith({
    ProxyMode? mode,
    String? host,
    int? port,
  }) {
    return ProxyConfig(
      mode: mode ?? this.mode,
      host: host ?? this.host,
      port: port ?? this.port,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProxyConfig &&
          runtimeType == other.runtimeType &&
          mode == other.mode &&
          host == other.host &&
          port == other.port;

  @override
  int get hashCode => Object.hash(mode, host, port);
}
