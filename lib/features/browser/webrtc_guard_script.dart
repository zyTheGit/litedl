/// DOCUMENT_START 注入脚本：禁用 WebRTC 连接，防止在使用分流或代理时通过 STUN/ICE
/// 泄漏设备真实公网或局域网 IP。
class WebRtcGuardScript {
  const WebRtcGuardScript._();

  static const String source = r'''
(function () {
  'use strict';
  if (window.__litedlWebRtcGuard) { return; }
  window.__litedlWebRtcGuard = true;

  function BlockedPeerConnection() {
    throw new Error('WebRTC disabled by LiteDL privacy guard');
  }
  BlockedPeerConnection.prototype = {};

  ['RTCPeerConnection', 'webkitRTCPeerConnection', 'mozRTCPeerConnection',
   'RTCDataChannel', 'RTCSessionDescription', 'RTCIceCandidate'].forEach(function (name) {
    try {
      Object.defineProperty(window, name, {
        configurable: false,
        enumerable: false,
        get: function () { return BlockedPeerConnection; }
      });
    } catch (e) {
      try { window[name] = BlockedPeerConnection; } catch (_) {}
    }
  });

  try {
    if (navigator.mediaDevices && navigator.mediaDevices.getUserMedia) {
      Object.defineProperty(navigator.mediaDevices, 'getUserMedia', {
        configurable: false,
        value: function () {
          return Promise.reject(new Error('MediaDevices disabled by LiteDL privacy guard'));
        }
      });
    }
  } catch (e) {}
})();
''';
}
