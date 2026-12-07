import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/widgets/wenku/src/glass_overlay_motion.dart';
import 'package:fqapp/widgets/wenku/src/performance_preferences.dart';
import 'package:fqapp/widgets/wenku/wenku_overlay.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(
  Widget child, {
  ThemeData? theme,
  bool disableAnimations = false,
  bool highContrast = false,
}) => MaterialApp(
  theme: theme,
  builder: (context, widget) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        disableAnimations: disableAnimations,
        highContrast: highContrast,
      ),
      child: widget!,
    );
  },
  home: Scaffold(
    body: Center(
      child: Builder(
        builder: (context) => SizedBox(
          key: const Key('anchor'),
          width: 60,
          height: 40,
          child: child,
        ),
      ),
    ),
  ),
);

class _RouteObserver extends NavigatorObserver {
  final List<Route<dynamic>> pushed = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route);
    super.didPush(route, previousRoute);
  }
}

Future<Future<T?>> _openSheet<T>(
  WidgetTester tester,
  WidgetBuilder builder, {
  bool reduceMotion = false,
}) async {
  final context = tester.element(find.byKey(const Key('anchor')));
  final future = showJellySheet<T>(
    context: context,
    reduceMotion: reduceMotion,
    builder: builder,
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  return future;
}

Future<Future<T?>> _openMenu<T>(
  WidgetTester tester,
  WidgetBuilder builder, {
  bool reduceMotion = false,
  bool preferBelow = false,
}) async {
  final context = tester.element(find.byKey(const Key('anchor')));
  final future = showGlassMenu<T>(
    context: context,
    reduceMotion: reduceMotion,
    preferBelow: preferBelow,
    builder: builder,
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  return future;
}

void main() {
  testWidgets('showJellySheet returns the selected value and ignores taps '
      'outside the sheet', (tester) async {
    await tester.pumpWidget(_host(const SizedBox.shrink()));
    final confirmed = await _openSheet<bool>(
      tester,
      (sheet) => Padding(
        padding: const EdgeInsets.all(24),
        child: TextButton(
          onPressed: () => Navigator.pop(sheet, true),
          child: const Text('确定'),
        ),
      ),
    );
    expect(find.text('确定'), findsOneWidget);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('确定'), findsNothing);
    expect(await confirmed, isTrue);

    final cancelled = await _openSheet<bool>(
      tester,
      (sheet) => const Padding(padding: EdgeInsets.all(24), child: Text('不能点')),
    );
    expect(find.text('不能点'), findsOneWidget);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.text('不能点'), findsNothing);
    expect(await cancelled, isNull);
  });

  testWidgets('overlay route duration follows reduceMotion', (tester) async {
    final observer = _RouteObserver();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        home: const Scaffold(
          body: Center(
            child: SizedBox(key: Key('anchor'), child: Text('源')),
          ),
        ),
      ),
    );
    final context = tester.element(find.byKey(const Key('anchor')));
    unawaited(
      showJellySheet<void>(
        context: context,
        reduceMotion: true,
        builder: (_) => const SizedBox(height: 80, child: Text('弹层')),
      ),
    );
    await tester.pump();
    expect(observer.pushed, isNotEmpty);
    final route = observer.pushed.whereType<TransitionRoute<dynamic>>().last;
    expect(route.transitionDuration, Duration.zero);
    expect(route.reverseTransitionDuration, Duration.zero);
    await tester.pumpAndSettle();
    expect(find.text('弹层'), findsOneWidget);
  });

  testWidgets('host disableAnimations also yields a zero-duration route', (
    tester,
  ) async {
    final observer = _RouteObserver();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        builder: (context, widget) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: widget!,
        ),
        home: const Scaffold(
          body: Center(
            child: SizedBox(key: Key('anchor'), child: Text('源')),
          ),
        ),
      ),
    );
    final context = tester.element(find.byKey(const Key('anchor')));
    final future = showJellySheet<void>(
      context: context,
      builder: (_) => const SizedBox(height: 80, child: Text('弹层')),
    );
    await tester.pump();
    final route = observer.pushed.whereType<TransitionRoute<dynamic>>().last;
    expect(route.transitionDuration, Duration.zero);
    await tester.pumpAndSettle();
    expect(find.text('弹层'), findsOneWidget);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    await future;
  });

  testWidgets('page-level reduce motion reaches the sheet contents', (
    tester,
  ) async {
    bool? disableAnimations;
    bool? reduceMotion;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (outer) => MediaQuery(
              data: MediaQuery.of(outer).copyWith(disableAnimations: true),
              child: const Center(
                child: SizedBox(key: Key('anchor'), width: 60, height: 40),
              ),
            ),
          ),
        ),
      ),
    );
    final context = tester.element(find.byKey(const Key('anchor')));
    final future = showJellySheet<void>(
      context: context,
      builder: (sheetContext) {
        disableAnimations = MediaQuery.disableAnimationsOf(sheetContext);
        reduceMotion = PerformanceScope.reduceMotionOf(sheetContext);
        return const SizedBox(height: 80, child: Text('弹层'));
      },
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    // The route is pushed on the root Navigator, so the page-level MediaQuery
    // would otherwise not reach the builder.
    expect(disableAnimations, isTrue);
    expect(reduceMotion, isTrue);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    await future;
  });

  testWidgets('a page PerformanceScope reduce motion reaches the route', (
    tester,
  ) async {
    final observer = _RouteObserver();
    bool? disableAnimations;
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        home: const Scaffold(
          body: PerformanceScope(
            preferences: PerformancePreferences(),
            explicitReduceMotion: true,
            child: Center(
              child: SizedBox(key: Key('anchor'), width: 60, height: 40),
            ),
          ),
        ),
      ),
    );
    final context = tester.element(find.byKey(const Key('anchor')));
    final future = showJellySheet<void>(
      context: context,
      builder: (sheetContext) {
        disableAnimations = MediaQuery.disableAnimationsOf(sheetContext);
        return const SizedBox(height: 80, child: Text('弹层'));
      },
    );
    await tester.pump();
    final route = observer.pushed.whereType<TransitionRoute<dynamic>>().last;
    expect(route.transitionDuration, Duration.zero);
    await tester.pumpAndSettle();
    expect(disableAnimations, isTrue);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    await future;
  });

  testWidgets('a second menu from the same context returns null', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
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
    final first = showGlassMenu<void>(
      context: context,
      builder: (_) => const SizedBox(height: 80, child: Text('一')),
    );
    final second = await showGlassMenu<Object?>(
      context: context,
      builder: (_) => const SizedBox(height: 80, child: Text('二')),
    );
    expect(second, isNull);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('一'), findsOneWidget);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    await first;
  });

  testWidgets('disableAnimations skips the stretch transition', (tester) async {
    await tester.pumpWidget(
      _host(const SizedBox.shrink(), disableAnimations: true),
    );
    // Verify the rendered tree: no stretch paint plane is installed.
    await _openMenu<void>(
      tester,
      (_) => const SizedBox(height: 80, child: Text('菜单内容')),
      reduceMotion: true,
    );
    expect(find.byType(GlassMenuStretch), findsNothing);
    expect(find.text('菜单内容'), findsOneWidget);
  });

  testWidgets('a short drag rebounds and a long drag dismisses a sheet', (
    tester,
  ) async {
    await tester.pumpWidget(_host(const SizedBox.shrink()));
    await _openSheet<void>(
      tester,
      (_) => const SizedBox(height: 200, child: Text('可拖弹层')),
    );
    await tester.drag(find.text('可拖弹层'), const Offset(0, 20));
    await tester.pumpAndSettle();
    expect(find.text('可拖弹层'), findsOneWidget);

    await tester.drag(find.text('可拖弹层'), const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(find.text('可拖弹层'), findsNothing);
  });

  testWidgets('menu items expose selection semantics', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_host(const SizedBox.shrink()));
    await _openMenu<void>(
      tester,
      (context) => SizedBox(
        height: 120,
        child: Column(
          children: [
            GlassMenuItem(label: '当前', selected: true, onPressed: () {}),
            GlassMenuItem(label: '其他', onPressed: () {}),
          ],
        ),
      ),
    );
    expect(
      tester.getSemantics(find.text('当前')),
      isSemantics(isSelected: true, label: '当前'),
    );
    expect(
      tester.getSemantics(find.text('其他')),
      isSemantics(isSelected: false, label: '其他'),
    );
    semantics.dispose();
  });

  testWidgets('desktop keyboard activates and traverses menu items', (
    tester,
  ) async {
    final presses = <String>[];
    await tester.pumpWidget(_host(const SizedBox.shrink()));
    await _openMenu<void>(
      tester,
      (context) => SizedBox(
        height: 160,
        child: Column(
          children: [
            GlassMenuItem(
              label: '首页',
              order: 0,
              autofocus: true,
              onPressed: () => presses.add('first'),
            ),
            GlassMenuItem(
              label: '设置',
              order: 1,
              onPressed: () => presses.add('second'),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(presses, ['first']);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(presses, ['first', 'second']);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(presses, ['first', 'second', 'first']);
  });

  testWidgets('a disabled menu item is dimmed, inert and cannot take focus', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var pressed = 0;
    await tester.pumpWidget(_host(const SizedBox.shrink()));
    await _openMenu<void>(
      tester,
      (context) => SizedBox(
        height: 160,
        child: Column(
          children: [
            GlassMenuItem(
              label: '清空历史',
              enabled: false,
              autofocus: true,
              order: 0,
              onPressed: () => pressed++,
            ),
            GlassMenuItem(label: '导入', order: 1, onPressed: () {}),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final opacity = tester.widget<Opacity>(
      find.ancestor(of: find.text('清空历史'), matching: find.byType(Opacity)),
    );
    expect(opacity.opacity, lessThan(1));
    expect(
      tester.getSemantics(find.text('清空历史')),
      isSemantics(hasEnabledState: true, isEnabled: false),
    );
    // `autofocus: true` must not win focus while disabled.
    final node = Focus.maybeOf(tester.element(find.text('清空历史')));
    expect(node, isNotNull);
    expect(node!.hasFocus, isFalse);
    await tester.tap(find.text('清空历史'));
    await tester.pump();
    expect(pressed, 0);
    semantics.dispose();
  });
}
