import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/features/player/player_device_controls.dart';

const _channel = MethodChannel('com.litedl.app/player');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final calls = <MethodCall>[];

  void mockChannel(Object? Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return handler(call);
    });
  }

  tearDown(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test('setKeepScreenOn 去重且转发 enabled 参数', () async {
    mockChannel((_) => null);
    final controls = PlayerDeviceControls();

    await controls.setKeepScreenOn(true);
    await controls.setKeepScreenOn(true);
    await controls.setKeepScreenOn(false);

    expect(
      calls.where((c) => c.method == 'setKeepScreenOn').length,
      2,
    );
    expect(calls.first.arguments, {'enabled': true});
    expect(calls.last.arguments, {'enabled': false});
  });

  test('亮度与音量读写转发并钳制范围', () async {
    mockChannel((call) => switch (call.method) {
          'getBrightness' => 0.42,
          'getVolume' => 0.66,
          _ => null,
        });
    final controls = PlayerDeviceControls();

    expect(await controls.getBrightness(), 0.42);
    expect(await controls.getVolume(), 0.66);

    await controls.setBrightness(0.0);
    expect(calls.last.arguments, {'value': 0.01});
    await controls.setVolume(1.5);
    expect(calls.last.arguments, {'fraction': 1.0});
  });

  test('缺少原生实现时静默降级', () async {
    // 不注册 mock handler：invokeMethod 抛 MissingPluginException，应被吞掉。
    final controls = PlayerDeviceControls();
    expect(await controls.getBrightness(), 1.0);
    expect(await controls.getVolume(), 0.5);
    await controls.setKeepScreenOn(true);
    await controls.setBrightness(0.3);
    await controls.setVolume(0.3);
    await controls.clearBrightnessOverride();
  });
}
