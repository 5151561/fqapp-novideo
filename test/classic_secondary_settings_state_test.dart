import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/pages/about_page.dart';
import 'package:fqapp/pages/library_backup_page.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/shelf_group_store.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:fqapp/services/shelf_view_store.dart';
import 'package:fqapp/widgets/settings/settings_widgets.dart';

import 'support/app_ui_host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp(
      'fqapp-secondary-state-',
    );
    Hive.init(directory.path);
    await LibraryStore.instance.init();
    await ShelfStore.instance.init();
    await ShelfGroupStore.instance.init();
    await ShelfViewStore.instance.load();
  });

  tearDown(() async {
    await Hive.close();
    try {
      await directory.delete(recursive: true);
    } catch (_) {}
  });

  Future<void> pumpStyled(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(400, 700),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppUiHost(home: page));
    await tester.pumpAndSettle();
  }

  void mockBackupChannel(WidgetTester tester) {
    const channel = MethodChannel('fqapp/library_backup');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
  }

  testWidgets('备份帮助块在滚出视口后再滚回仍保持展开', (tester) async {
    mockBackupChannel(tester);
    await pumpStyled(
      tester,
      const LibraryBackupPage(),
      size: const Size(400, 700),
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('backup-help')),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('备份包含哪些内容？'));
    await tester.pumpAndSettle();
    expect(find.textContaining('书架分组'), findsOneWidget);
  });

  testWidgets('经典关于页在窄屏大字号下不溢出且许可/赞赏可达', (tester) async {
    for (final width in [320.0, 360.0]) {
      for (final scale in [1.0, 1.5, 2.0]) {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1.0;
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              size: Size(width, 900),
              textScaler: TextScaler.linear(scale),
            ),
            child: const AppUiHost(home: AboutPage()),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: '${width}dp × $scale 不得有 RenderFlex 溢出',
        );
        expect(find.text(AboutPage.versionText), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('微信赞赏'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('开源许可'), findsOneWidget);
        expect(find.text('微信赞赏'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }
    tester.view.reset();
  });

  testWidgets('1280 桌面宽度下经典关于页布局正常', (tester) async {
    await pumpStyled(tester, const AboutPage(), size: const Size(1280, 900));
    expect(find.byType(SettingsGroupCard), findsOneWidget);
    expect(find.text(AboutPage.versionText), findsOneWidget);
    expect(find.text('支持作者'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
