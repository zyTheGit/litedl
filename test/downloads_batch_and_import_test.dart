import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/models/download_models.dart';
import 'package:litedl/features/downloads/batch_import_sheet.dart';
import 'package:litedl/features/downloads/downloads_search_bar.dart';
import 'package:litedl/features/downloads/storage_preflight.dart';
import 'package:litedl/shared/theme/app_theme.dart';

Widget _wrapWithApp(Widget child) {
  return MaterialApp(
    theme: buildAppTheme(Brightness.light),
    home: Scaffold(body: child),
  );
}

void main() {
  group('parseBatchVideoUrls', () {
    test('trims lines, drops blanks and non-http/https, and deduplicates', () {
      const raw = '''
        
        https://cdn.example.com/a.m3u8
        ftp://example.com/file.mp4
        not-a-url
        http://cdn.example.com/b.mp4
        https://cdn.example.com/a.m3u8
        magnet:?xt=urn:btih:12345
        http://
          HTTPS://cdn.example.com/c.mkv  
      ''';
      expect(
        parseBatchVideoUrls(raw),
        equals([
          'https://cdn.example.com/a.m3u8',
          'http://cdn.example.com/b.mp4',
          'HTTPS://cdn.example.com/c.mkv',
        ]),
      );
    });
  });

  group('isStorageLow', () {
    const mb = 1024 * 1024;

    test('returns false when availableBytes or estimatedTaskBytes <= 0', () {
      expect(
        isStorageLow(availableBytes: 0, estimatedTaskBytes: 100 * mb),
        isFalse,
      );
      expect(
        isStorageLow(availableBytes: 100 * mb, estimatedTaskBytes: 0),
        isFalse,
      );
      expect(
        isStorageLow(availableBytes: -1, estimatedTaskBytes: 100 * mb),
        isFalse,
      );
    });

    test('triggers when availableBytes is below 200 MB floor', () {
      expect(
        isStorageLow(availableBytes: 199 * mb, estimatedTaskBytes: 10 * mb),
        isTrue,
      );
      expect(
        isStorageLow(availableBytes: 200 * mb, estimatedTaskBytes: 10 * mb),
        isFalse,
      );
    });

    test('triggers when availableBytes is below 2.2x estimatedTaskBytes', () {
      expect(
        isStorageLow(availableBytes: 219 * mb, estimatedTaskBytes: 100 * mb),
        isTrue,
      );
      expect(
        isStorageLow(availableBytes: 220 * mb, estimatedTaskBytes: 100 * mb),
        isFalse,
      );
    });
  });

  group('showBatchImportSheet', () {
    testWidgets('parses urls, selects format, submits, and shows count', (
      tester,
    ) async {
      List<String>? submittedUrls;
      TargetFormat? submittedFormat;

      await tester.pumpWidget(
        _wrapWithApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showBatchImportSheet(
                  context,
                  defaultFormat: TargetFormat.mp4,
                  onImport: (urls, format) async {
                    submittedUrls = urls;
                    submittedFormat = format;
                    return urls.length;
                  },
                );
              },
              child: const Text('打开批量导入'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开批量导入'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('batchImportUrlInput')),
        'https://a.com/1.m3u8\ninvalid\nhttp://b.com/2.mp4\nhttps://a.com/1.m3u8',
      );
      await tester.pump();

      expect(find.text('已识别 2 条有效链接'), findsOneWidget);

      await tester.tap(find.text('MKV'));
      await tester.pump();

      await tester.tap(find.byKey(const Key('batchImportSubmitBtn')));
      await tester.pumpAndSettle();

      expect(
        submittedUrls,
        equals(['https://a.com/1.m3u8', 'http://b.com/2.mp4']),
      );
      expect(submittedFormat, TargetFormat.mkv);
      expect(find.text('成功加入 2 个任务到下载队列'), findsOneWidget);
    });
  });

  group('DownloadsMultiSelectBar & DownloadsSearchBar', () {
    testWidgets('triggers multi-select callbacks and disables when empty', (
      tester,
    ) async {
      var selectAllCalls = 0;
      var clearCalls = 0;
      var pauseCalls = 0;
      var resumeCalls = 0;
      var retryCalls = 0;
      var deleteCalls = 0;

      await tester.pumpWidget(
        _wrapWithApp(
          DownloadsMultiSelectBar(
            selectedCount: 0,
            totalCount: 3,
            onSelectAll: () => selectAllCalls++,
            onClearSelection: () => clearCalls++,
            onPauseSelected: () => pauseCalls++,
            onResumeSelected: () => resumeCalls++,
            onRetrySelected: () => retryCalls++,
            onDeleteSelected: () => deleteCalls++,
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('multiPauseBtn')));
      await tester.tap(find.byKey(const Key('multiDeleteBtn')));
      await tester.tap(find.byKey(const Key('multiSelectAllBtn')));
      expect(pauseCalls, 0);
      expect(deleteCalls, 0);
      expect(selectAllCalls, 1);

      await tester.pumpWidget(
        _wrapWithApp(
          DownloadsMultiSelectBar(
            selectedCount: 2,
            totalCount: 3,
            onSelectAll: () => selectAllCalls++,
            onClearSelection: () => clearCalls++,
            onPauseSelected: () => pauseCalls++,
            onResumeSelected: () => resumeCalls++,
            onRetrySelected: () => retryCalls++,
            onDeleteSelected: () => deleteCalls++,
          ),
        ),
      );

      expect(find.text('已选 2 / 3 项'), findsOneWidget);
      await tester.tap(find.byKey(const Key('multiClearSelectBtn')));
      await tester.tap(find.byKey(const Key('multiPauseBtn')));
      await tester.tap(find.byKey(const Key('multiResumeBtn')));
      await tester.tap(find.byKey(const Key('multiRetryBtn')));
      await tester.tap(find.byKey(const Key('multiDeleteBtn')));

      expect(clearCalls, 1);
      expect(pauseCalls, 1);
      expect(resumeCalls, 1);
      expect(retryCalls, 1);
      expect(deleteCalls, 1);
    });

    testWidgets('search bar emits query and clears', (tester) async {
      final queries = <String>[];
      var toggled = 0;

      await tester.pumpWidget(
        _wrapWithApp(
          DownloadsSearchBar(
            onChanged: queries.add,
            onToggleMultiSelect: () => toggled++,
          ),
        ),
      );

      await tester.enterText(
        find.byKey(const Key('downloadsSearchInput')),
        '1080p',
      );
      await tester.pump();
      expect(queries.last, '1080p');

      await tester.tap(find.byKey(const Key('downloadsSearchClearBtn')));
      await tester.pump();
      expect(queries.last, '');

      await tester.tap(find.byKey(const Key('downloadsMultiSelectToggleBtn')));
      expect(toggled, 1);
    });
  });

  group('confirmLowStorageIfNeeded', () {
    testWidgets('shows confirmation dialog when storage is low', (
      tester,
    ) async {
      bool? result;
      const mb = 1024 * 1024;

      await tester.pumpWidget(
        _wrapWithApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await confirmLowStorageIfNeeded(
                  context,
                  availableBytes: 150 * mb,
                  estimatedTaskBytes: 100 * mb,
                );
              },
              child: const Text('检查空间'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('检查空间'));
      await tester.pumpAndSettle();

      expect(find.text('存储空间预警'), findsOneWidget);
      await tester.tap(find.byKey(const Key('lowStorageContinueBtn')));
      await tester.pumpAndSettle();

      expect(result, isTrue);
    });
  });
}
