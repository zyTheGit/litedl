import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/models/update_manifest.dart';

const _validJson = '''
{
  "versionName": "1.0.2",
  "versionCode": 3,
  "changelog": "## 新增功能\\n- 支持应用内更新",
  "apks": {
    "arm64-v8a": {
      "url": "https://example.org/LiteDL-v1.0.2-arm64-v8a.apk",
      "sha256": "ABC123",
      "size": 1200
    },
    "armeabi-v7a": {
      "url": "https://example.org/LiteDL-v1.0.2-armeabi-v7a.apk",
      "sha256": "def456",
      "size": 1000
    }
  }
}
''';

void main() {
  group('UpdateManifest.tryParse', () {
    test('解析合法清单并归一化 sha256 大小写', () {
      final manifest = UpdateManifest.tryParse(_validJson);
      expect(manifest, isNotNull);
      expect(manifest!.versionName, '1.0.2');
      expect(manifest.versionCode, 3);
      expect(manifest.apks.keys, containsAll(['arm64-v8a', 'armeabi-v7a']));
      expect(manifest.apks['arm64-v8a']!.sha256, 'abc123');
      expect(manifest.apks['arm64-v8a']!.size, 1200);
    });

    test('非法 JSON 返回 null', () {
      expect(UpdateManifest.tryParse('not-json'), isNull);
      expect(UpdateManifest.tryParse('[]'), isNull);
    });

    test('缺少 versionName / versionCode 或 versionCode 非正数返回 null', () {
      expect(UpdateManifest.tryParse('{"versionCode": 3}'), isNull);
      expect(UpdateManifest.tryParse('{"versionName": "1.0.2"}'), isNull);
      expect(
        UpdateManifest.tryParse('{"versionName": "1.0.2", "versionCode": 0}'),
        isNull,
      );
    });

    test('忽略缺少 url 的 ABI 项，缺失 changelog 时回退默认通知文案', () {
      final manifest = UpdateManifest.tryParse('''
      {
        "versionName": "1.0.2",
        "versionCode": 3,
        "apks": {"arm64-v8a": {"sha256": "abc"}}
      }
      ''');
      expect(manifest, isNotNull);
      expect(manifest!.apks, isEmpty);
      expect(manifest.changelog, '');
      expect(manifest.notificationText, '点击查看更新内容并升级');
    });
  });

  group('版本比较与选包', () {
    final manifest = UpdateManifest.tryParse(_validJson)!;

    test('isNewerThan 以 versionCode 为准', () {
      expect(manifest.isNewerThan(2), isTrue);
      expect(manifest.isNewerThan(3), isFalse);
      expect(manifest.isNewerThan(4), isFalse);
    });

    test('apkForAbis 按设备 ABI 优先级取包', () {
      expect(manifest.apkForAbis(['armeabi-v7a', 'arm64-v8a'])!.size, 1000);
      expect(manifest.apkForAbis(['arm64-v8a'])!.size, 1200);
    });

    test('设备 ABI 无匹配时返回 null', () {
      expect(manifest.apkForAbis(['x86_64', 'x86']), isNull);
      expect(manifest.apkForAbis(const []), isNull);
    });

    test('清单 versionCode 带 +4000 兼容偏移时归一化为基础版本号', () {
      final manifest = UpdateManifest.tryParse(
        '{"versionName":"1.0.4","versionCode":4005}',
      )!;
      expect(manifest.versionCode, 5);
      expect(manifest.isNewerThan(5), isFalse);
      expect(manifest.isNewerThan(4), isTrue);
      // 分 ABI 原始码（arm64 2005）与纯基础码（5）解析结果一致。
      expect(
        UpdateManifest.tryParse('{"versionName":"1.0.4","versionCode":2005}')!
            .versionCode,
        5,
      );
      expect(
        UpdateManifest.tryParse('{"versionName":"1.0.4","versionCode":5}')!
            .versionCode,
        5,
      );
      // 偏移后基础值为 0（如 4000）视为非法清单。
      expect(
        UpdateManifest.tryParse('{"versionName":"1.0.4","versionCode":4000}'),
        isNull,
      );
    });

    test('旧版 v1.0.2 设备（arm64 原始 versionCode 2003）可识别 1.0.4 清单', () {
      final current = normalizeVersionCode(2003);
      expect(current, 3);
      final manifest = UpdateManifest.tryParse(
        '{"versionName":"1.0.4","versionCode":4005}',
      )!;
      expect(manifest.isNewerThan(current), isTrue);
      // 安装 1.0.4（arm64 原始 2005）后不再提示更新。
      expect(manifest.isNewerThan(normalizeVersionCode(2005)), isFalse);
    });

    test('notificationText 取首个非空行并去掉 Markdown 标题符号', () {
      expect(manifest.notificationText, '新增功能');
      final body = UpdateManifest.tryParse(
        '{"versionName":"2.0.0","versionCode":9,"changelog":"\\n  \\n### 修复问题\\n- 细节"}',
      )!;
      expect(body.notificationText, '修复问题');
    });
  });
}
