import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('跨站跳转确认默认开启，且读写往返一致', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = await AppSettingsStore.create();

    expect(store.loadConfirmCrossSiteNavigation(), isTrue);

    await store.saveConfirmCrossSiteNavigation(false);
    expect(store.loadConfirmCrossSiteNavigation(), isFalse);

    final reopened = await AppSettingsStore.create();
    expect(reopened.loadConfirmCrossSiteNavigation(), isFalse);
  });

  test('已写入的关闭状态不会被默认值覆盖', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'cfg_confirm_cross_site': false,
    });
    final store = await AppSettingsStore.create();
    expect(store.loadConfirmCrossSiteNavigation(), isFalse);
  });
}
