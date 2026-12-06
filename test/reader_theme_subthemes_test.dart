import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/services/app_style_tokens.dart';
import 'package:fqapp/services/app_theme.dart';
import 'package:fqapp/services/reader_preferences.dart';
import 'package:fqapp/widgets/reader/reader_theme.dart';
import 'package:fqapp/widgets/wenku/wenku_ui.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    einkModeNotifier.value = true;
  });
  tearDown(() {
    einkModeNotifier.value = true;
  });

  test('app and wenku themes carry unified e-ink tokens', () {
    for (final brightness in Brightness.values) {
      final theme = AppTheme.createTheme(brightness);
      expect(theme.brightness, Brightness.light);
      expect(theme.scaffoldBackgroundColor, Colors.white);
      expect(theme.colorScheme.onSurface, Colors.black);
      expect(theme.extension<AppStyleTokens>(), const AppStyleTokens());
      final ported = WenkuTheme.create(brightness);
      expect(ported.extension<AppStyleTokens>(), const AppStyleTokens());
      expect(ported.extension<WenkuAppearance>(), isNotNull);
      expect(ported.extension<WenkuTonalColors>(), isNotNull);
    }
    final eink = WenkuTheme.create(Brightness.dark, eink: true);
    expect(eink.brightness, Brightness.light);
    expect(eink.scaffoldBackgroundColor, Colors.white);
    expect(eink.colorScheme.onSurface, Colors.black);
    expect(eink.extension<AppStyleTokens>(), const AppStyleTokens());
  });

  test('reader chip colours follow the preset, not the app theme', () {
    final darkBase = AppTheme.createTheme(Brightness.dark);
    final lightBase = AppTheme.createTheme(Brightness.light);
    for (final preset in ReaderThemePreset.values) {
      final onDarkApp = preset.theme(darkBase);
      final onLightApp = preset.theme(lightBase);
      for (final theme in [onDarkApp, onLightApp]) {
        expect(theme.canvasColor, preset.backgroundColor);
        expect(theme.chipTheme.backgroundColor, preset.fieldColor);
        expect(
          theme.chipTheme.selectedColor,
          preset.accentColor.withValues(alpha: 0.12),
        );
        expect(
          theme.chipTheme.secondarySelectedColor,
          preset.accentColor.withValues(alpha: 0.12),
        );
        expect(theme.chipTheme.labelStyle?.color, preset.textColor);
        expect(theme.dialogTheme.backgroundColor, preset.sheetColor);
        expect(theme.dialogTheme.titleTextStyle?.color, preset.textColor);
        expect(
          theme.dialogTheme.contentTextStyle?.color,
          preset.mutedTextColor,
        );
        expect(theme.cardTheme.color, preset.panelColor);
        expect(theme.popupMenuTheme.color, preset.panelColor);
        expect(theme.dividerTheme.color, preset.borderColor);
      }
      expect(onDarkApp.chipTheme.backgroundColor, preset.fieldColor);
      expect(onLightApp.chipTheme.backgroundColor, preset.fieldColor);
    }
  });

  testWidgets('reader subthemes reach the rendered widgets', (tester) async {
    final darkBase = AppTheme.createTheme(Brightness.dark);
    for (final preset in [ReaderThemePreset.light, ReaderThemePreset.dark]) {
      Color? dividerColor;
      Color? popupColor;
      await tester.pumpWidget(
        MaterialApp(
          theme: darkBase,
          home: Theme(
            data: preset.theme(darkBase),
            child: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    const Card(
                      key: ValueKey('probe-card'),
                      child: SizedBox(height: 24),
                    ),
                    const Dialog(
                      key: ValueKey('probe-dialog'),
                      child: SizedBox(height: 24),
                    ),
                    const Divider(key: ValueKey('probe-divider')),
                    const ChoiceChip(
                      key: ValueKey('probe-chip'),
                      label: Text('选中'),
                      selected: true,
                    ),
                    Builder(
                      builder: (context) {
                        dividerColor = DividerTheme.of(context).color;
                        popupColor = PopupMenuTheme.of(context).color;
                        return const SizedBox.shrink();
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Material painted(String key) => tester.widget<Material>(
        find
            .descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(painted('probe-card').color, preset.panelColor);
      expect(painted('probe-dialog').color, preset.sheetColor);
      final chipInk = tester.widget<Ink>(
        find
            .descendant(
              of: find.byKey(const ValueKey('probe-chip')),
              matching: find.byType(Ink),
            )
            .first,
      );
      expect(
        (chipInk.decoration! as ShapeDecoration).color,
        preset.accentColor.withValues(alpha: 0.12),
      );
      expect(
        (chipInk.decoration! as ShapeDecoration).color,
        isNot(Colors.black),
      );
      final chipSurface = tester.widget<PhysicalShape>(
        find.descendant(
          of: find.byKey(const ValueKey('probe-chip')),
          matching: find.byType(PhysicalShape),
        ),
      );
      expect(chipSurface.color, preset.backgroundColor);
      expect(dividerColor, preset.borderColor);
      expect(popupColor, preset.panelColor);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  test('reader leaves the snackbar theme to the app', () {
    for (final base in [
      AppTheme.createTheme(Brightness.dark),
      AppTheme.createTheme(Brightness.light),
    ]) {
      for (final preset in ReaderThemePreset.values) {
        expect(preset.theme(base).snackBarTheme, same(base.snackBarTheme));
      }
    }
  });
}
