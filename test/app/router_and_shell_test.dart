import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/app/router.dart';
import 'package:fqapp/models/homepage_page.dart';
import 'package:fqapp/models/search_discovery.dart';
import 'package:fqapp/pages/about_page.dart';
import 'package:fqapp/pages/api_service_page.dart';
import 'package:fqapp/pages/cached_books_page.dart';
import 'package:fqapp/pages/home_page.dart';
import 'package:fqapp/pages/home_provider.dart';
import 'package:fqapp/pages/mine_page.dart';
import 'package:fqapp/pages/settings_page.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/shelf_group_store.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:fqapp/services/shelf_view_store.dart';
import 'package:fqapp/services/tablet_preferences.dart';
import 'package:fqapp/ui/core/theme/app_theme.dart';
import 'package:fqapp/ui/features/book_detail/book_detail.dart';
import 'package:fqapp/ui/features/shelf/shelf.dart';
import 'package:fqapp/ui/features/shell/app_shell_scaffold.dart';
import 'package:fqapp/ui/features/shell/shell_visibility.dart';
import 'package:fqapp/widgets/shell_dock.dart';
import 'package:fqapp/widgets/tablet_layout.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/book_detail_fakes.dart';

/// 壳层发给下面页面的「当前可见 tab」（派生状态，见 shellVisibleTabProvider）。
int? _shellVisibleTab(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(StatefulNavigationShell)),
).read(shellVisibleTabProvider);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory hiveDirectory;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    hiveDirectory = await Directory.systemTemp.createTemp('fqapp-router-test-');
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

  Widget buildRoutedApp(GoRouter router) => ProviderScope(
    overrides: [
      homeProvider.overrideWith(
        () => HomeNotifier(
          usesLocalTabs: true,
          homepageLoader:
              ({int tabType = 2, int offset = 0, String? sessionId}) async =>
                  const HomepagePage(
                    items: [],
                    cells: [],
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
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: TabletLayout(
          preference: TabletPreferences.instance.enabled,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    ),
  );

  testWidgets(
    'StatefulShellRoute switches across /home, /library, /mine with zero animation and publishes the visible tab',
    (tester) async {
      final homeScroll = ScrollController();
      final router = createAppRouter(
        homeScrollController: homeScroll,
        backendStarter: () async {},
        cueLoader: () async => SearchCue.empty,
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        router.dispose();
        homeScroll.dispose();
      });

      await tester.pumpWidget(buildRoutedApp(router));
      await tester.pumpAndSettle();

      expect(find.byType(AppShellScaffold), findsOneWidget);
      expect(find.byType(ShellDock), findsOneWidget);
      expect(find.byType(HomePage), findsOneWidget);
      expect(_shellVisibleTab(tester), 0);
      expect(router.state.uri.path, AppRoutes.home);

      final shellContext = tester.element(find.byType(AppShellScaffold));
      expect(
        ModalRoute.of(shellContext)?.settings,
        isA<NoTransitionPage<void>>(),
      );

      // Switch to Library tab (single frame — no transition animation).
      await tester.tap(
        find.descendant(of: find.byType(ShellDock), matching: find.text('书架')),
      );
      await tester.pump();
      expect(_shellVisibleTab(tester), 1);
      expect(router.state.uri.path, AppRoutes.library);
      expect(find.byType(LibraryPage), findsOneWidget);
      final shellState = tester.widget<AppShellScaffold>(
        find.byType(AppShellScaffold),
      );
      expect(shellState.navigationShell.currentIndex, 1);

      // Switch to Mine tab.
      await tester.tap(
        find.descendant(of: find.byType(ShellDock), matching: find.text('我的')),
      );
      await tester.pump();
      expect(_shellVisibleTab(tester), 2);
      expect(router.state.uri.path, AppRoutes.mine);
      expect(find.byType(MinePage), findsOneWidget);

      // Switch back to Home tab.
      await tester.tap(
        find.descendant(of: find.byType(ShellDock), matching: find.text('首页')),
      );
      await tester.pump();
      expect(_shellVisibleTab(tester), 0);
      expect(router.state.uri.path, AppRoutes.home);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'declarative top-level routes use NoTransitionPage and pop cleanly back to shell',
    (tester) async {
      final homeScroll = ScrollController();
      final router = createAppRouter(
        homeScrollController: homeScroll,
        backendStarter: () async {},
        cueLoader: () async => SearchCue.empty,
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        router.dispose();
        homeScroll.dispose();
      });

      await tester.pumpWidget(buildRoutedApp(router));
      await tester.pumpAndSettle();

      Future<void> verifyRoute(String path, Type pageType) async {
        unawaited(router.push(path));
        await tester.pump();
        expect(find.byType(pageType), findsOneWidget);
        final pageContext = tester.element(find.byType(pageType));
        expect(
          ModalRoute.of(pageContext)?.settings,
          isA<NoTransitionPage<void>>(),
        );

        router.pop();
        await tester.pump();
        expect(find.byType(pageType), findsNothing);
        expect(find.byType(AppShellScaffold), findsOneWidget);
      }

      await verifyRoute(AppRoutes.settings, SettingsPage);
      await verifyRoute(AppRoutes.apiService, ApiServicePage);
      await verifyRoute(AppRoutes.about, AboutPage);
      await verifyRoute(AppRoutes.cachedBooks, CachedBooksPage);

      // CachedBooksPage starts a SecureKeyProvider timeout timer in test envs.
      await tester.pump(const Duration(seconds: 11));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('MinePage settings button navigates declaratively via GoRouter', (
    tester,
  ) async {
    final homeScroll = ScrollController();
    final router = createAppRouter(
      homeScrollController: homeScroll,
      backendStarter: () async {},
      initialLocation: AppRoutes.mine,
      cueLoader: () async => SearchCue.empty,
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      homeScroll.dispose();
    });

    await tester.pumpWidget(buildRoutedApp(router));
    await tester.pumpAndSettle();

    expect(find.byType(MinePage), findsOneWidget);
    expect(_shellVisibleTab(tester), 2);

    await tester.tap(find.byKey(const ValueKey('classic-mine-settings')));
    await tester.pump();
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(router.state.uri.path, AppRoutes.settings);

    router.pop();
    await tester.pump();
    expect(find.byType(SettingsPage), findsNothing);
    expect(find.byType(MinePage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // 分页里打开的整页（分类、详情、阅读器……）走根导航栈：它盖住整个壳层，
  // 底部 dock 不会还露在页面上。
  testWidgets('从首页分页打开的页面盖住底部 dock，返回后 dock 回来', (tester) async {
    final homeScroll = ScrollController();
    final router = createAppRouter(
      homeScrollController: homeScroll,
      backendStarter: () async {},
      cueLoader: () async => SearchCue.empty,
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      homeScroll.dispose();
    });

    await tester.pumpWidget(buildRoutedApp(router));
    await tester.pumpAndSettle();
    expect(find.byType(ShellDock).hitTestable(), findsOneWidget);

    // 从分页自己的 context 发起，和首页里点「设置/分类」是同一条路径。
    unawaited(
      tester.element(find.byType(HomePage)).push<void>(AppRoutes.about),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AboutPage), findsOneWidget);
    expect(find.byType(ShellDock).hitTestable(), findsNothing);

    router.pop();
    await tester.pumpAndSettle();
    expect(find.byType(AboutPage), findsNothing);
    expect(find.byType(ShellDock).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'declarative /book/:bookId deep link without extra mounts BookDetailPage instead of _RouteErrorPage',
    (tester) async {
      final homeScroll = ScrollController();
      final router = createAppRouter(
        homeScrollController: homeScroll,
        backendStarter: () async {},
        initialLocation: '/book/12345',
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
            ...bookDetailOverrides(
              detailLoader: (bookId, {String tab = '小说'}) async => {
                'data': {
                  'book_id': bookId,
                  'book_name': '深链测试书籍',
                  'abstract': '无需 extra 也能从 /book/:bookId 恢复详情页。',
                },
              },
              directoryLoader: (bookId, {String tab = '小说'}) async => const [],
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            theme: AppTheme.createTheme(Brightness.light),
            themeAnimationDuration: Duration.zero,
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: TabletLayout(
                preference: TabletPreferences.instance.enabled,
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('页面不存在'), findsNothing);
      expect(find.byType(BookDetailPage), findsOneWidget);
      final page = tester.widget<BookDetailPage>(find.byType(BookDetailPage));
      expect(page.bookId, '12345');
      expect(page.initialItem, isNull);
      expect(find.text('深链测试书籍'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unknown route renders error fallback page and recovers to /home',
    (tester) async {
      final homeScroll = ScrollController();
      final router = createAppRouter(
        homeScrollController: homeScroll,
        backendStarter: () async {},
        initialLocation: '/does-not-exist',
        cueLoader: () async => SearchCue.empty,
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        router.dispose();
        homeScroll.dispose();
      });

      await tester.pumpWidget(buildRoutedApp(router));
      await tester.pumpAndSettle();

      expect(find.text('页面不存在'), findsOneWidget);
      expect(find.text('/does-not-exist'), findsOneWidget);
      expect(find.text('返回首页'), findsOneWidget);

      await tester.tap(find.text('返回首页'));
      await tester.pumpAndSettle();

      expect(find.byType(AppShellScaffold), findsOneWidget);
      expect(find.byType(HomePage), findsOneWidget);
      expect(router.state.uri.path, AppRoutes.home);
      expect(_shellVisibleTab(tester), 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AppShellScaffold backend failure navigates to /api-service via GoRouter and recovers on retry',
    (tester) async {
      var attempts = 0;
      final homeScroll = ScrollController();
      final router = createAppRouter(
        homeScrollController: homeScroll,
        backendStarter: () async {
          attempts++;
          if (attempts == 1) throw StateError('backend failed');
        },
        cueLoader: () async => SearchCue.empty,
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        router.dispose();
        homeScroll.dispose();
      });

      await tester.pumpWidget(buildRoutedApp(router));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('启动失败'), findsOneWidget);
      expect(find.textContaining('backend failed'), findsOneWidget);

      await tester.tap(find.text('服务面板'));
      await tester.pump();
      expect(find.byType(ApiServicePage), findsOneWidget);
      expect(router.state.uri.path, AppRoutes.apiService);

      router.pop();
      await tester.pump();
      expect(find.text('启动失败'), findsOneWidget);

      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(attempts, 2);
      expect(find.text('启动失败'), findsNothing);
      expect(find.byType(HomePage), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
