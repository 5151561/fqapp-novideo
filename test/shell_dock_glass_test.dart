import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fqapp/services/app_theme.dart';
import 'package:fqapp/services/app_theme_style.dart';
import 'package:fqapp/widgets/shell_dock.dart';
import 'package:fqapp/widgets/wenku/glass_dock.dart';
import 'package:fqapp/widgets/wenku/wenku_glass.dart';

void main() {
  setUp(() {
    einkModeNotifier.value = false;
    oledModeNotifier.value = false;
  });
  tearDown(() {
    einkModeNotifier.value = false;
    oledModeNotifier.value = false;
  });

  Widget app(ValueNotifier<bool> animating) => MaterialApp(
    theme: AppTheme.createTheme(Brightness.light, style: AppThemeStyle.archive),
    themeAnimationDuration: Duration.zero,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: child!,
    ),
    home: Scaffold(
      bottomNavigationBar: ValueListenableBuilder<bool>(
        valueListenable: animating,
        builder: (context, value, _) => ShellDock(
          selectedIndex: 0,
          onSelected: (_) {},
          staticMaterial: false,
          animating: value,
        ),
      ),
    ),
  );

  for (final style in AppThemeStyle.values) {
    testWidgets(
      'dock reports the shell index of each destination in $style',
      (tester) async {
        var selected = -1;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.createTheme(Brightness.light, style: style),
            home: Scaffold(
              bottomNavigationBar: ShellDock(
                selectedIndex: 1,
                onSelected: (index) => selected = index,
                staticMaterial: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('书架'));
        expect(selected, 1);
        await tester.tap(find.text('我的'));
        expect(selected, 2);
      },
    );
  }

  testWidgets('classic dock renders flat opaque surface without backdrop blur', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.createTheme(
          Brightness.light,
          style: AppThemeStyle.classic,
        ),
        home: Scaffold(
          bottomNavigationBar: ShellDock(
            selectedIndex: 2,
            onSelected: (_) {},
            staticMaterial: false,
            animating: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byKey(const ValueKey('classic-dock-surface')), findsOneWidget);
  });

  testWidgets('档案 dock 切页期间保持扁平实色底板与状态不丢失', (tester) async {
    final animating = ValueNotifier<bool>(false);
    addTearDown(animating.dispose);
    await tester.pumpWidget(app(animating));
    await tester.pumpAndSettle();

    // 无边缘模糊和折射着色器，保留扁平实色底板。
    expect(find.byKey(const ValueKey('dock-underlay')), findsNothing);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(LiquidGlass), findsOneWidget);
    final stateBefore = tester.state(find.byType(GlassDock));

    animating.value = true;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dock-underlay')), findsNothing);
    expect(find.byType(LiquidGlass), findsOneWidget);
    // 切换期间保留 dock 的 State（选中/拖动状态不丢失）。
    expect(tester.state(find.byType(GlassDock)), same(stateBefore));

    // The same dock stays mounted after the transition.
    animating.value = false;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dock-underlay')), findsNothing);
    expect(find.byType(LiquidGlass), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('档案 dock 动画期间仍可点按切换，staticMaterial 行为不变', (tester) async {
    final animating = ValueNotifier<bool>(true);
    addTearDown(animating.dispose);
    var selected = -1;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.createTheme(
          Brightness.light,
          style: AppThemeStyle.archive,
        ),
        themeAnimationDuration: Duration.zero,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          bottomNavigationBar: ValueListenableBuilder<bool>(
            valueListenable: animating,
            builder: (context, value, _) => ShellDock(
              selectedIndex: 0,
              onSelected: (index) => selected = index,
              staticMaterial: false,
              animating: value,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Navigation stays interactive during the transition.
    await tester.tap(
      find.descendant(of: find.byType(GlassDock), matching: find.text('书架')),
    );
    await tester.pumpAndSettle();
    expect(selected, 1);

    // staticMaterial 单独成立时（视频流 / OLED）同样没有 underlay，
    // 与 animating 无关——既有契约不被本次改动破坏。
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.createTheme(
          Brightness.light,
          style: AppThemeStyle.archive,
        ),
        themeAnimationDuration: Duration.zero,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          bottomNavigationBar: ShellDock(
            selectedIndex: 0,
            onSelected: (_) {},
            staticMaterial: true,
            animating: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dock-underlay')), findsNothing);
    expect(find.byType(GlassDock), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
