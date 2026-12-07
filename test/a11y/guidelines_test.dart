// 无障碍基线：主要入口页面上的可点击区域要有读屏标签、够大的触控热区，文字对比度
// 达标。墨水屏触控精度偏低，48dp 热区在这里比普通手机更要紧。

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/app/router.dart';
import 'package:fqapp/models/homepage_page.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/models/search_discovery.dart';
import 'package:fqapp/pages/about_page.dart';
import 'package:fqapp/pages/home_provider.dart';
import 'package:fqapp/pages/settings_page.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/shelf_group_store.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:fqapp/services/shelf_view_store.dart';
import 'package:fqapp/ui/core/theme/app_theme.dart';
import 'package:fqapp/ui/features/shelf/shelf.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/a11y.dart';
import '../support/routed_app.dart';

void main() {
  late Directory hiveDirectory;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    hiveDirectory = await Directory.systemTemp.createTemp('fqapp-a11y-test-');
    Hive.init(hiveDirectory.path);
    await LibraryStore.instance.init();
    await ShelfStore.instance.init();
    await ShelfGroupStore.instance.init();
    await ShelfViewStore.instance.load();
  });

  tearDown(() async {
    await Hive.close();
    if (hiveDirectory.existsSync()) {
      await hiveDirectory.delete(recursive: true);
    }
  });

  MediaItem book(String id, String title) => MediaItem(
    id: id,
    title: title,
    cover: '',
    author: '作者',
    badge: '',
    ep: '',
    kind: 'book',
  );

  Future<GoRouter> pumpShell(
    WidgetTester tester,
    String location, {
    List<MediaItem> homeItems = const [],
  }) async {
    final homeScroll = ScrollController();
    final router = createAppRouter(
      homeScrollController: homeScroll,
      backendStarter: () async {},
      initialLocation: location,
      cueLoader: () async => SearchCue.empty,
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      homeScroll.dispose();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          homeProvider.overrideWith(
            () => HomeNotifier(
              usesLocalTabs: true,
              homepageLoader:
                  ({
                    int tabType = 2,
                    int offset = 0,
                    String? sessionId,
                  }) async => HomepagePage(
                    items: homeItems,
                    cells: const [],
                    nextOffset: null,
                    sessionId: null,
                  ),
              searchLoader: (query, {int page = 1}) async => const [],
            ),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.createTheme(Brightness.light),
          themeAnimationDuration: Duration.zero,
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  void useSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  // 手机竖屏与平板横屏各跑一遍：两档下顶栏、列表行和翻页条的排法不一样。
  for (final (label, size) in const [
    ('手机 390×844', Size(390, 844)),
    ('平板 1024×768', Size(1024, 768)),
  ]) {
    testWidgets('首页（空）与底部导航 @$label', (tester) async {
      final handle = tester.ensureSemantics();
      useSize(tester, size);
      await pumpShell(tester, AppRoutes.home);
      await expectAccessible(tester);
      // 搜索胶囊与「分类」画出来仍是 40dp 高，多出来的只是可点范围。
      for (final key in ['home_search_button', 'home_category_button']) {
        expect(tester.getSize(find.byKey(Key(key))).height, 40);
      }
      handle.dispose();
    });

    testWidgets('首页有书卡时 @$label', (tester) async {
      final handle = tester.ensureSemantics();
      useSize(tester, size);
      await pumpShell(
        tester,
        AppRoutes.home,
        homeItems: [for (var i = 0; i < 6; i++) book('home-$i', '书城第 $i 本')],
      );
      expect(find.text('书城第 0 本'), findsWidgets);
      await expectAccessible(tester);
      handle.dispose();
    });

    testWidgets('书架（空） @$label', (tester) async {
      final handle = tester.ensureSemantics();
      useSize(tester, size);
      await pumpShell(tester, AppRoutes.library);
      await expectAccessible(tester);
      handle.dispose();
    });

    testWidgets('书架有书时 @$label', (tester) async {
      final handle = tester.ensureSemantics();
      useSize(tester, size);
      await tester.runAsync(() async {
        await ShelfStore.instance.add(book('shelf-1', '书架上的第一本'));
        await ShelfStore.instance.add(book('shelf-2', '书架上的第二本'));
      });
      await pumpShell(tester, AppRoutes.library);
      final title = find.descendant(
        of: find.byType(LibraryPage),
        matching: find.text('书架上的第一本'),
      );
      expect(title, findsOneWidget);
      // 网格卡片的语义节点连封面一起框住，准则估出来的是占位封面上的两种底色
      // （平板档报 1.16），不是书名。对比度改为直接查书名的文字颜色。
      await expectAccessible(tester, contrast: false);
      final canvas = Theme.of(tester.element(title)).scaffoldBackgroundColor;
      final ink = tester.widget<Text>(title).style!.color!;
      expect(contrastRatio(ink, canvas), greaterThanOrEqualTo(4.5));
      handle.dispose();
    });

    testWidgets('我的 @$label', (tester) async {
      final handle = tester.ensureSemantics();
      useSize(tester, size);
      await pumpShell(tester, AppRoutes.mine);
      await expectAccessible(tester);
      handle.dispose();
    });

    testWidgets('设置首页 @$label', (tester) async {
      final handle = tester.ensureSemantics();
      useSize(tester, size);
      await tester.pumpWidget(
        RoutedTestApp(
          theme: AppTheme.createTheme(Brightness.light),
          home: const SettingsPage(),
        ),
      );
      await tester.pumpAndSettle();
      await expectAccessible(tester);
      handle.dispose();
    });

    testWidgets('关于 @$label', (tester) async {
      final handle = tester.ensureSemantics();
      useSize(tester, size);
      await tester.pumpWidget(
        RoutedTestApp(
          theme: AppTheme.createTheme(Brightness.light),
          home: const AboutPage(),
        ),
      );
      await tester.pumpAndSettle();
      await expectAccessible(tester);
      handle.dispose();
    });
  }
}
