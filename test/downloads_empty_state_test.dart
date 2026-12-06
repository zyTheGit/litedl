import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/core/storage/app_settings_store.dart';
import 'package:litedl/features/downloads/downloads_controller.dart';
import 'package:litedl/features/downloads/downloads_empty_state.dart';
import 'package:litedl/features/downloads/downloads_page.dart';
import 'package:litedl/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_ui_test.dart';

void main() {
  testWidgets('DownloadsPage shows quick add button when active list is empty and opens task sheet',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppSettingsStore.create();
    final controller = DownloadsController(
      gateway: FakeDownloadEngineGateway(),
      settingsStore: store,
    );
    await controller.init();

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(body: DownloadsPage(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DownloadsEmptyState), findsOneWidget);
    expect(find.text('暂无进行中任务'), findsOneWidget);
    expect(find.byKey(const Key('emptyNewTaskBtn')), findsOneWidget);
    expect(find.byKey(const Key('openNewTaskBtn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('emptyNewTaskBtn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('taskUrlInput')), findsOneWidget);
  });
}
