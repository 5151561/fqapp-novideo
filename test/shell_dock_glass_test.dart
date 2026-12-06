import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fqapp/services/app_theme.dart';
import 'package:fqapp/widgets/shell_dock.dart';

void main() {
  setUp(() {
    einkModeNotifier.value = true;
  });
  tearDown(() {
    einkModeNotifier.value = true;
  });

  testWidgets('dock reports the shell index of each destination', (
    tester,
  ) async {
    var selected = -1;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.createTheme(Brightness.light),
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
  });

  testWidgets('dock renders flat opaque surface without backdrop blur', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.createTheme(Brightness.light),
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
}
