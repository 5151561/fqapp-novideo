import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/services/app_theme.dart';
import 'package:fqapp/services/reader_preferences.dart';
import 'package:fqapp/widgets/reader/reader_theme.dart';

/// Locks the #15/#9 contract: e-ink surfaces are pure white #FFFFFF with
/// pure black #000000 text, never a tonal / seed-derived grey.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('reader e-ink preset is pure black on pure white', () {
    const preset = ReaderThemePreset.eink;
    expect(preset.backgroundColor, Colors.white);
    expect(preset.textColor, Colors.black);
    expect(preset.accentColor, Colors.black);
    expect(preset.selectionAccentColor, Colors.black);
    expect(preset.mutedTextColor, Colors.black);
    expect(preset.panelColor, Colors.white);
    expect(preset.fieldColor, Colors.white);
    expect(preset.borderColor, Colors.black);
  });

  test('reader e-ink theme does not use a tonal seed palette', () {
    final base = ThemeData.light();
    final theme = ReaderThemePreset.eink.theme(base);
    expect(theme.colorScheme.surface, Colors.white);
    expect(theme.colorScheme.onSurface, Colors.black);
    expect(theme.colorScheme.primary, Colors.black);
    expect(theme.scaffoldBackgroundColor, Colors.white);
  });

  test('global theme is always pure B&W e-ink with crisp 1dp borders', () {
    for (final brightness in Brightness.values) {
      final theme = AppTheme.createTheme(brightness);
      expect(theme.brightness, Brightness.light);
      expect(theme.colorScheme.surface, Colors.white);
      expect(theme.colorScheme.onSurface, Colors.black);
      expect(theme.colorScheme.primary, Colors.black);
      expect(theme.scaffoldBackgroundColor, Colors.white);
      expect(theme.splashFactory, NoSplash.splashFactory);

      final cardShape = theme.cardTheme.shape! as RoundedRectangleBorder;
      expect(cardShape.side, const BorderSide(color: Colors.black, width: 1.0));
      final dialogShape = theme.dialogTheme.shape! as RoundedRectangleBorder;
      expect(
        dialogShape.side,
        const BorderSide(color: Colors.black, width: 1.0),
      );
      final popupShape = theme.popupMenuTheme.shape! as RoundedRectangleBorder;
      expect(
        popupShape.side,
        const BorderSide(color: Colors.black, width: 1.0),
      );
      final sheetShape = theme.bottomSheetTheme.shape! as RoundedRectangleBorder;
      expect(
        sheetShape.side,
        const BorderSide(color: Colors.black, width: 1.0),
      );
      expect(theme.dividerTheme.color, Colors.black);
      expect(theme.dividerTheme.thickness, 1.0);
    }
    expect(einkModeNotifier.value, isTrue);
  });

  test('e-ink reader preset survives a save / load round-trip', () async {
    const expected = ReaderPreferences(themePreset: ReaderThemePreset.eink);
    await expected.save();
    final restored = await ReaderPreferences.load();
    expect(restored.themePreset, ReaderThemePreset.eink);
  });
}
