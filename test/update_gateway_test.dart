import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/gateway/update_gateway.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.litedl.app/updates');

  void mockVersion(Map<String, Object>? payload) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getCurrentVersion') return payload;
      return null;
    });
  }

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('getCurrentVersion 剥离 Flutter 分 ABI 叠加偏移（arm64 2004 → 4）', () async {
    mockVersion({'versionName': '1.0.3', 'versionCode': 2004});
    final info =
        await MethodChannelUpdateGateway(methodChannel: channel).getCurrentVersion();
    expect(info.versionName, '1.0.3');
    expect(info.versionCode, 4);
    expect(info.isKnown, isTrue);
  });

  test('getCurrentVersion 兼容 v7a / x86_64 / 通用包 versionCode', () async {
    final gateway = MethodChannelUpdateGateway(methodChannel: channel);
    mockVersion({'versionName': '1.0.2', 'versionCode': 1003});
    expect((await gateway.getCurrentVersion()).versionCode, 3);
    mockVersion({'versionName': '1.0.2', 'versionCode': 4003});
    expect((await gateway.getCurrentVersion()).versionCode, 3);
    mockVersion({'versionName': '1.0.2', 'versionCode': 3});
    expect((await gateway.getCurrentVersion()).versionCode, 3);
  });

  test('getCurrentVersion 对空返回值保持 unknown', () async {
    mockVersion(null);
    final info =
        await MethodChannelUpdateGateway(methodChannel: channel).getCurrentVersion();
    expect(info.isKnown, isFalse);
  });
}
