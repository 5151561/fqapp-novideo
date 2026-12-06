import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/pages/api_service_page.dart';
import 'package:fqapp/widgets/settings/settings_widgets.dart';
import 'package:fqapp/widgets/wenku/wenku_ui.dart';

import 'support/app_ui_host.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('a menu outside tap still cancels in the classic style', (
    tester,
  ) async {
    late BuildContext context;

    await tester.pumpWidget(
      AppUiHost(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (value) {
                context = value;
                return const SizedBox(
                  key: Key('menu-anchor'),
                  width: 80,
                  height: 40,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final result = showGlassMenu<String>(
      context: context,
      builder: (menu) => GlassMenuItem(
        label: '唯一',
        onPressed: () => Navigator.pop(menu, 'picked'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('唯一'), findsOneWidget);

    await tester.tapAt(const Offset(6, 6));
    await tester.pumpAndSettle();
    expect(await result, isNull);
    expect(find.text('唯一'), findsNothing);
  });

  testWidgets('classic confirmation is a Material dialog in the same route', (
    tester,
  ) async {
    late BuildContext context;

    await tester.pumpWidget(
      AppUiHost(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (value) {
                context = value;
                return const SizedBox(
                  key: Key('anchor'),
                  width: 60,
                  height: 40,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<bool> open() => confirmArchiveAction(
      context,
      title: '删除记录',
      message: '删除后不可恢复。',
      confirmLabel: '删除',
      confirmKey: const Key('confirm'),
      cancelKey: const Key('cancel'),
    );

    var future = open();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(GlassOverlaySurface), findsNothing);
    expect(find.byKey(const ValueKey('archive-confirm')), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm')));
    await tester.pumpAndSettle();
    expect(await future, isTrue);

    future = open();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const Key('cancel')));
    await tester.pumpAndSettle();
    expect(await future, isFalse);

    future = open();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tapAt(const Offset(6, 6));
    await tester.pumpAndSettle();
    expect(await future, isFalse);

    future = open();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    navigator.maybePop();
    await tester.pumpAndSettle();
    expect(await future, isFalse);
  });

  testWidgets('classic confirm centers inside the keyboard safe rect', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    late BuildContext context;

    await tester.pumpWidget(
      AppUiHost(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (value) {
                context = value;
                return const SizedBox(
                  key: Key('anchor'),
                  width: 60,
                  height: 40,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<bool> open() => confirmArchiveAction(
      context,
      title: '删除记录',
      message: '删除后不可恢复。',
      confirmLabel: '删除',
      confirmKey: const Key('confirm'),
      cancelKey: const Key('cancel'),
    );

    final future = open();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final openRect = tester.getRect(
      find.byKey(const ValueKey('archive-confirm')),
    );
    expect(openRect.bottom, lessThanOrEqualTo(600 - 24 + .5));

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    final keyboardRect = tester.getRect(
      find.byKey(const ValueKey('archive-confirm')),
    );
    expect(keyboardRect.bottom, lessThanOrEqualTo(300 - 24 + .5));
    expect(keyboardRect.top, greaterThanOrEqualTo(24 - .5));
    await tester.tap(find.byKey(const Key('confirm')));
    await tester.pumpAndSettle();
    expect(await future, isTrue);

    final second = open();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      tester.getRect(find.byKey(const ValueKey('archive-confirm'))).bottom,
      lessThanOrEqualTo(300 - 24 + .5),
    );
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();
    final recentred = tester.getRect(
      find.byKey(const ValueKey('archive-confirm')),
    );
    expect(recentred.bottom, lessThanOrEqualTo(600 - 24 + .5));
    expect(recentred.bottom, greaterThan(300));
    await tester.tap(find.byKey(const Key('cancel')));
    await tester.pumpAndSettle();
    expect(await second, isFalse);
  });

  testWidgets('classic confirm respects asymmetric safe areas in a nested '
      'overlay', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(
      left: 40,
      top: 20,
      right: 10,
      bottom: 30,
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);
    late BuildContext nestedContext;

    await tester.pumpWidget(
      AppUiHost(
        home: Center(
          child: SizedBox(
            width: 600,
            height: 480,
            child: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (context) {
                  nestedContext = context;
                  return const Scaffold(body: Center(child: Text('嵌套页')));
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final future = confirmArchiveAction(
      nestedContext,
      title: '嵌套确认',
      message: '确认后继续。',
      confirmLabel: '继续',
      confirmKey: const Key('nested-confirm'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final rect = tester.getRect(find.byKey(const ValueKey('archive-confirm')));
    expect(rect.left, greaterThanOrEqualTo(40 + 24 - .5));
    expect(rect.top, greaterThanOrEqualTo(20 + 24 - .5));
    expect(rect.right, lessThanOrEqualTo(790 - 24 + .5));
    expect(rect.bottom, lessThanOrEqualTo(300 - 24 + .5));
    await tester.tap(find.byKey(const Key('nested-confirm')));
    await tester.pumpAndSettle();
    expect(await future, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('classic confirm scrolls inside a short keyboard safe rect', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1.0;
    tester.view.viewInsets = const FakeViewPadding(bottom: 180);
    addTearDown(tester.view.reset);
    late BuildContext context;

    await tester.pumpWidget(
      AppUiHost(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (value) {
                context = value;
                return const SizedBox(
                  key: Key('anchor'),
                  width: 60,
                  height: 40,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final future = confirmArchiveAction(
      context,
      title: '删除记录',
      message: '删除后不可恢复。',
      confirmLabel: '删除',
      confirmKey: const Key('confirm'),
      cancelKey: const Key('cancel'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    expect(scrollable.position.maxScrollExtent, greaterThan(0));

    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm')));
    await tester.pumpAndSettle();
    expect(await future, isTrue);
  });

  testWidgets('classic confirm scrolls a long message at large text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    late BuildContext context;

    await tester.pumpWidget(
      AppUiHost(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (value) {
                context = value;
                return const SizedBox(
                  key: Key('anchor'),
                  width: 60,
                  height: 40,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final message = List.generate(
      40,
      (index) => '第 $index 行：这是一段很长的确认说明。',
    ).join('\n');
    final future = confirmArchiveAction(
      context,
      title: '清空历史',
      message: message,
      confirmLabel: '清空',
      confirmKey: const Key('confirm'),
      cancelKey: const Key('cancel'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    expect(scrollable.position.maxScrollExtent, greaterThan(0));

    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cancel')));
    await tester.pumpAndSettle();
    expect(await future, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('classic preview only makes the surface transparent', (
    tester,
  ) async {
    final previewing = ValueNotifier<bool>(false);
    addTearDown(previewing.dispose);
    var taps = 0;
    late BuildContext context;

    await tester.pumpWidget(
      AppUiHost(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (value) {
                context = value;
                return const SizedBox(
                  key: Key('anchor'),
                  width: 60,
                  height: 40,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final result = showJellySheet<void>(
      context: context,
      previewing: previewing,
      builder: (_) => _PreviewProbe(onTap: () => taps++),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_sheetCardMaterial(tester).color, isNot(Colors.transparent));
    expect(find.text('preview'), findsOneWidget);

    previewing.value = true;
    await tester.pumpAndSettle();
    expect(_sheetCardMaterial(tester).color, Colors.transparent);
    expect(find.text('preview'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('preview-tap')));
    await tester.pump();
    expect(taps, 1);

    previewing.value = false;
    await tester.pumpAndSettle();
    expect(_sheetCardMaterial(tester).color, isNot(Colors.transparent));
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    await result;
    expect(tester.takeException(), isNull);
  });

  testWidgets('classic preview keeps guarded drag semantics', (tester) async {
    final previewing = ValueNotifier<bool>(true);
    addTearDown(previewing.dispose);
    final canPop = ValueNotifier<bool>(false);
    addTearDown(canPop.dispose);
    late BuildContext context;

    await tester.pumpWidget(
      AppUiHost(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (value) {
                context = value;
                return const SizedBox(
                  key: Key('anchor'),
                  width: 60,
                  height: 40,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final result = showJellySheet<void>(
      context: context,
      previewing: previewing,
      guardDragDismiss: true,
      builder: (_) => ValueListenableBuilder<bool>(
        valueListenable: canPop,
        builder: (context, allowed, _) => PopScope(
          canPop: allowed,
          child: const SizedBox(
            height: 200,
            child: Center(child: Text('受保护面板')),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.drag(find.text('受保护面板'), const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(find.text('受保护面板'), findsOneWidget);

    canPop.value = true;
    await tester.pump();
    await tester.drag(find.text('受保护面板'), const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(find.text('受保护面板'), findsNothing);
    await result;
    expect(tester.takeException(), isNull);
  });

  testWidgets('classic API page does not reserve the archive header twice', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const AppUiHost(home: ApiServicePage()));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScaffold), findsOneWidget);
    expect(find.byType(WenkuPage), findsNothing);
    expect(find.byType(SettingsGroupCard), findsWidgets);
    expect(find.byType(AppGlassSwitch), findsNothing);
    expect(find.byType(Switch), findsWidgets);
    final appBarBottom = tester.getBottomLeft(find.byType(AppBar)).dy;
    final dot = tester
        .getTopLeft(find.byKey(const ValueKey('api-status-dot')))
        .dy;
    expect(dot, greaterThan(appBarBottom));
    expect(dot - appBarBottom, lessThan(60));
    expect(tester.takeException(), isNull);
  });
}

Material _sheetCardMaterial(WidgetTester tester) =>
    tester.widgetList<Material>(find.byType(Material)).firstWhere((material) {
      final shape = material.shape;
      return shape is RoundedRectangleBorder &&
          shape.borderRadius ==
              const BorderRadius.vertical(top: Radius.circular(16));
    });

class _PreviewProbe extends StatelessWidget {
  const _PreviewProbe({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('preview'),
        TextButton(
          key: const ValueKey('preview-tap'),
          onPressed: onTap,
          child: const Text('预览动作'),
        ),
      ],
    ),
  );
}
