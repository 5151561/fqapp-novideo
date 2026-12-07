import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/main.dart';
import 'package:fqapp/models/homepage_page.dart';
import 'package:fqapp/pages/home_provider.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/shelf_group_store.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:fqapp/services/shelf_view_store.dart';
import 'package:fqapp/services/tablet_preferences.dart';
import 'package:fqapp/ui/features/shell/app_shell_scaffold.dart';
import 'package:fqapp/ui/features/shell/shell_visibility.dart';
import 'package:fqapp/widgets/shell_dock.dart';
import 'package:fqapp/widgets/tablet_layout.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Reads the active branch index from [AppShellScaffold]'s [StatefulNavigationShell].
int rootTab(WidgetTester tester) {
  final shell = tester.widget<AppShellScaffold>(find.byType(AppShellScaffold));
  return shell.navigationShell.currentIndex;
}

/// 壳层发给下面页面的「当前可见 tab」（派生状态，见 shellVisibleTabProvider）。
int? _shellVisibleTab(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(StatefulNavigationShell)),
).read(shellVisibleTabProvider);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory hiveDirectory;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    // Isolated, empty local data. Boxes are opened outside the widget test's
    // fake-async zone so the injected AppBootstrap initializer can finish.
    hiveDirectory = await Directory.systemTemp.createTemp('fqapp-ui-nav-');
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

  testWidgets('tablet navigation follows the preference and window width', (
    tester,
  ) async {
    final preferences = TabletPreferences.instance;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 768);
    addTearDown(() {
      preferences.enabled.value = false;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      _withFakeHome(
        FqApp(
          initializer: _isolatedStartup,
          backendStarter: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final shell = tester.state(find.byType(AppShellScaffold));
    expect(find.byType(ShellDock), findsOneWidget);

    await preferences.setEnabled(true);
    await tester.pumpAndSettle();
    expect(find.byType(ShellDock), findsNothing);
    final rail = find.byType(TabletNavigation);
    expect(rail, findsOneWidget);
    await tester.tap(find.descendant(of: rail, matching: find.text('书架')));
    await tester.pumpAndSettle();
    expect(rootTab(tester), 1);
    expect(_shellVisibleTab(tester), 1);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(500, 768);
    await tester.pumpAndSettle();
    expect(rail, findsNothing);
    expect(find.byType(ShellDock), findsOneWidget);
    expect(rootTab(tester), 1);
    expect(identical(tester.state(find.byType(AppShellScaffold)), shell), isTrue);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _isolatedStartup() async {
  await LibraryStore.instance.init();
  await ShelfStore.instance.init();
  await ShelfGroupStore.instance.init();
  await ShelfViewStore.instance.load();
}

Widget _withFakeHome(Widget child) => ProviderScope(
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
  child: child,
);
