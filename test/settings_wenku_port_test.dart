import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fqapp/services/app_theme.dart';
import 'package:fqapp/widgets/settings/settings_archive_rows.dart';
import 'package:fqapp/widgets/wenku/glass_controls.dart';
import 'package:fqapp/widgets/wenku/wenku_segments.dart';
import 'package:fqapp/widgets/wenku/wenku_theme.dart';

/// 设置单元保留的控件回归：`SettingsToggleRow` 与 `glass_controls.dart` 的 `AppGlassSwitch`。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    einkModeNotifier.value = true;
  });

  testWidgets('SettingsToggleRow 整行可点并渲染玻璃开关', (tester) async {
    bool? changed;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.createTheme(Brightness.light),
        home: Scaffold(
          body: SettingsToggleRow(
            icon: Icons.tune,
            title: '测试开关',
            description: '说明文字',
            value: false,
            onChanged: (value) => changed = value,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppGlassSwitch), findsOneWidget);
    await tester.tap(find.text('测试开关'));
    await tester.pumpAndSettle();
    expect(changed, isTrue);
  });

  testWidgets('禁用态玻璃开关只由控件降一次透明度', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.createTheme(Brightness.light),
        home: WenkuScope(
          child: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  GlassControls.toggle(
                    context,
                    value: false,
                    onChanged: (_) {},
                  ),
                  GlassControls.toggle(context, value: false, onChanged: null),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final switches = tester
        .widgetList<AppGlassSwitch>(find.byType(AppGlassSwitch))
        .toList();
    expect(switches, hasLength(2));
    // 适配器传原值；禁用态的 .4/.5/.55 由 AppGlassSwitch 自己叠加一次。
    expect(switches[1].activeColor, switches[0].activeColor);
    expect(switches[1].inactiveColor, switches[0].inactiveColor);
    expect(switches[1].thumbColor, switches[0].thumbColor);
  });

  testWidgets('非乐观开关在回调提交前保持原值', (tester) async {
    final gate = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.createTheme(Brightness.light),
        home: Scaffold(
          body: SettingsToggleRow(
            icon: Icons.tune,
            title: '需要授权',
            description: '权限返回后才生效',
            value: false,
            optimistic: false,
            onChanged: (_) => gate.future,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AppGlassSwitch));
    await tester.pump();
    await tester.pump();
    // 回调还挂着时，开关呈现的仍是持久化的 false。
    Semantics switchSemantics() => tester.widget<Semantics>(
      find
          .descendant(
            of: find.byType(AppGlassSwitch),
            matching: find.byType(Semantics),
          )
          .first,
    );
    expect(switchSemantics().properties.toggled, isFalse);

    gate.complete();
    await tester.pumpAndSettle();
    expect(switchSemantics().properties.toggled, isFalse);
  });

  testWidgets('墨水屏下玻璃开关仍是黑白两态', (tester) async {
    einkModeNotifier.value = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.createTheme(Brightness.light),
        home: WenkuScope(
          child: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: GlassControls.toggle(
                  context,
                  value: false,
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final off = tester.widget<AppGlassSwitch>(find.byType(AppGlassSwitch));
    expect(off.thumbColor, isNot(off.inactiveColor));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.createTheme(Brightness.light),
        home: WenkuScope(
          child: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: GlassControls.toggle(
                  context,
                  value: true,
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final on = tester.widget<AppGlassSwitch>(find.byType(AppGlassSwitch));
    // 开态拇指与关态轨道同色：两态在灰度上完全相反。
    expect(on.thumbColor, off.inactiveColor);
    expect(on.activeColor, off.thumbColor);
  });

  testWidgets('墨水屏下 WenkuControls.toggle 开关两态轨道区分清晰', (tester) async {
    einkModeNotifier.value = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.createTheme(Brightness.light),
        home: WenkuScope(
          child: Scaffold(
            body: Builder(
              builder: (context) => Row(
                children: [
                  WenkuControls.toggle(
                    context,
                    key: const ValueKey('wenku-toggle-off'),
                    value: false,
                    onChanged: (_) {},
                  ),
                  WenkuControls.toggle(
                    context,
                    key: const ValueKey('wenku-toggle-on'),
                    value: true,
                    onChanged: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final off = tester.widget<AppGlassSwitch>(
      find.byKey(const ValueKey('wenku-toggle-off')),
    );
    final on = tester.widget<AppGlassSwitch>(
      find.byKey(const ValueKey('wenku-toggle-on')),
    );
    expect(off.inactiveColor, Colors.white);
    expect(off.thumbColor, Colors.black);
    expect(on.activeColor, Colors.black);
    expect(on.thumbColor, Colors.white);
    expect(on.activeColor, isNot(off.inactiveColor));
  });

  testWidgets('墨水屏下 GlassControls.chip 选中态反色填充且与未选中态清晰区分', (
    tester,
  ) async {
    einkModeNotifier.value = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.createTheme(Brightness.light),
        home: WenkuScope(
          child: Scaffold(
            body: Builder(
              builder: (context) => Row(
                children: [
                  GlassControls.chip(
                    context,
                    key: const ValueKey('chip-selected'),
                    selected: true,
                    onPressed: () {},
                    child: const Text('已选中'),
                  ),
                  GlassControls.chip(
                    context,
                    key: const ValueKey('chip-unselected'),
                    selected: false,
                    onPressed: () {},
                    child: const Text('未选中'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Material chipPlate(Key key) => tester
        .widgetList<Material>(
          find.descendant(of: find.byKey(key), matching: find.byType(Material)),
        )
        .firstWhere((m) => m.shape is RoundedRectangleBorder);

    final selectedPlate = chipPlate(const ValueKey('chip-selected'));
    final unselectedPlate = chipPlate(const ValueKey('chip-unselected'));
    expect(selectedPlate.color, Colors.black);
    expect(unselectedPlate.color, Colors.white);
    expect(
      (unselectedPlate.shape! as RoundedRectangleBorder).side.color,
      Colors.black,
    );

    final selectedTextStyle = DefaultTextStyle.of(
      tester.element(find.text('已选中')),
    ).style;
    final unselectedTextStyle = DefaultTextStyle.of(
      tester.element(find.text('未选中')),
    ).style;
    expect(selectedTextStyle.color, Colors.white);
    expect(unselectedTextStyle.color, Colors.black);
  });
}
