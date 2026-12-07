
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/reader_device.dart';
import 'package:fqapp/services/reader_preferences.dart';
import 'package:fqapp/widgets/reader/reader_appearance_sheet.dart';
import 'package:fqapp/widgets/reader/settings/reader_settings_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';


void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('翻页 chips', () {
    testWidgets('滚动 sets scroll mode and a paged chip restores paging', (
      tester,
    ) async {
      final changes = await _openSheet(tester);

      await tester.tap(find.byKey(const ValueKey('reader-mode-scroll')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 150));
      expect(changes.last.pageMode, ReaderPageMode.scroll);

      await tester.tap(find.byKey(const ValueKey('reader-mode-paged')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 150));
      expect(changes.last.pageMode, ReaderPageMode.paged);
      expect(changes.last.pageTurnStyle, ReaderPageTurnStyle.cover);
    });

    testWidgets('无动画 chip is the only one selected with no-animation paging', (
      tester,
    ) async {
      await _openSheet(
        tester,
        initial: const ReaderPreferences(
          pageTurnStyle: ReaderPageTurnStyle.none,
          instantSwipeTurn: true,
        ),
      );

      // 「无动画翻页」开关开着时零动画已生效，这一项要跟着亮，
      // 否则用户看不出当前处于哪种翻页方式。
      expect(
        tester
            .widget<ReaderSettingsChip>(
              find.byKey(const ValueKey('reader-turn-none')),
            )
            .selected,
        isTrue,
      );
      for (final key in const [
        'reader-turn-curl',
        'reader-mode-paged',
        'reader-turn-slide',
      ]) {
        final chip = tester.widget<ReaderSettingsChip>(
          find.byKey(ValueKey(key)),
        );
        expect(chip.selected, isFalse, reason: key);
      }
      final scroll = tester.widget<ReaderSettingsChip>(
        find.byKey(const ValueKey('reader-mode-scroll')),
      );
      expect(scroll.selected, isFalse);
    });

    testWidgets('无动画 chip clears the animation and keeps paged mode', (
      tester,
    ) async {
      final changes = await _openSheet(
        tester,
        initial: const ReaderPreferences(
          pageTurnStyle: ReaderPageTurnStyle.curl,
          instantSwipeTurn: true,
        ),
      );

      final chip = find.byKey(const ValueKey('reader-turn-none'));
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 150));

      expect(changes.last.pageMode, ReaderPageMode.paged);
      expect(changes.last.pageTurnStyle, ReaderPageTurnStyle.none);
      expect(changes.last.instantSwipeTurn, isFalse);
      // 选完立刻要能看到选中态，否则等于没给入口。
      expect(tester.widget<ReaderSettingsChip>(chip).selected, isTrue);
      for (final key in const [
        'reader-turn-curl',
        'reader-mode-paged',
        'reader-turn-slide',
      ]) {
        expect(
          tester.widget<ReaderSettingsChip>(find.byKey(ValueKey(key))).selected,
          isFalse,
          reason: key,
        );
      }
    });
  });

  group('间距 presets', () {
    testWidgets('a preset sets line height, paragraph and both paddings', (
      tester,
    ) async {
      final changes = await _openSheet(tester);

      await tester.tap(find.byKey(const ValueKey('reader-spacing-loose')));
      await tester.pumpAndSettle();
      // 面板按 120ms 尾随合并写入阅读页，等合并窗口过去再取终值。
      await tester.pump(const Duration(milliseconds: 150));
      final loose = changes.last;
      expect(loose.lineHeight, 2.1);
      expect(loose.paragraphSpacing, 20);
      expect(loose.horizontalPadding, 32);
      expect(loose.verticalPadding, 28);

      await tester.tap(find.byKey(const ValueKey('reader-spacing-compact')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 150));
      final compact = changes.last;
      expect(compact.lineHeight, 1.5);
      expect(compact.paragraphSpacing, 6);
      expect(compact.horizontalPadding, 12);
      expect(compact.verticalPadding, 8);
    });

    testWidgets('标准 is selected only for the default values', (tester) async {
      await _openSheet(tester);
      final standard = tester.widget<ReaderSettingsChip>(
        find.byKey(const ValueKey('reader-spacing-standard')),
      );
      expect(standard.selected, isTrue);
    });

    testWidgets('custom spacing selects none of the presets', (tester) async {
      await _openSheet(
        tester,
        initial: const ReaderPreferences(
          lineHeight: 1.9,
          paragraphSpacing: 14,
          horizontalPadding: 22,
          verticalPadding: 20,
        ),
      );
      for (final key in const [
        'reader-spacing-compact',
        'reader-spacing-standard',
        'reader-spacing-loose',
      ]) {
        final chip = tester.widget<ReaderSettingsChip>(
          find.byKey(ValueKey(key)),
        );
        expect(chip.selected, isFalse, reason: key);
      }
    });
  });

  group('layout', () {
    testWidgets('mist blue is selectable in the reader background row', (
      tester,
    ) async {
      final changed = await _openSheet(tester);
      final blue = find.byKey(const ValueKey('reader-theme-mistBlue'));
      await tester.ensureVisible(blue);
      await tester.tap(blue);
      await tester.pumpAndSettle();
      expect(changed.last.themePreset, ReaderThemePreset.mistBlue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('自定义图片可导入、更换、删除并退回预设', (tester) async {
      const oldPath = '/private/reader-backgrounds/old.png';
      const newPath = '/private/reader-backgrounds/new.png';
      final deleted = <String>[];
      final changed = await _openSheet(
        tester,
        initial: const ReaderPreferences(
          themePreset: ReaderThemePreset.parchment,
          customImagePath: oldPath,
          useCustomImage: true,
        ),
        onPickBackgroundImage: () async =>
            const ReaderBackgroundImage(path: newPath, name: 'new.png'),
        onDeleteBackgroundImage: (path) async => deleted.add(path),
      );

      await tester.ensureVisible(
        find.byKey(const ValueKey('reader-custom-image-replace')),
      );
      await tester.tap(
        find.byKey(const ValueKey('reader-custom-image-replace')),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 150));
      expect(changed.last.useCustomImage, isTrue);
      expect(changed.last.customImagePath, newPath);
      expect(changed.last.themePreset, ReaderThemePreset.parchment);
      expect(deleted, [oldPath]);

      await tester.ensureVisible(
        find.byKey(const ValueKey('reader-custom-image-delete')),
      );
      await tester.tap(
        find.byKey(const ValueKey('reader-custom-image-delete')),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 150));
      expect(changed.last.useCustomImage, isFalse);
      expect(changed.last.customImagePath, isEmpty);
      expect(changed.last.themePreset, ReaderThemePreset.parchment);
      expect(deleted, [oldPath, newPath]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('自定义图片档位首次点击直接进入选图', (tester) async {
      const chosenPath = '/private/reader-backgrounds/first.png';
      final changed = await _openSheet(
        tester,
        onPickBackgroundImage: () async =>
            const ReaderBackgroundImage(path: chosenPath, name: 'first.png'),
      );
      await tester.tap(find.byKey(const ValueKey('reader-theme-customImage')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 150));
      expect(changed.last.useCustomImage, isTrue);
      expect(changed.last.customImagePath, chosenPath);
      expect(changed.last.customBackgroundColor, isNull);
      expect(tester.takeException(), isNull);
    });
  });
}

/// 设置测试必须改 View 的尺寸：只改 surface 时 MediaQuery 仍是默认 800x600，
/// 面板按错误屏高算出的最大高度会把内容挤进滚动区。
void _sizeView(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Builds a screen that opens the real settings sheet, and records every
/// preference value the sheet hands to the reader page.
Future<List<ReaderPreferences>> _openSheet(
  WidgetTester tester, {
  ReaderPreferences initial = const ReaderPreferences(),
  Size size = const Size(390, 844),
  double scale = 1,
  bool einkOverride = false,
  ReaderSettingsSection section = ReaderSettingsSection.all,
  Future<ReaderBackgroundImage?> Function()? onPickBackgroundImage,
  Future<void> Function(String path)? onDeleteBackgroundImage,
}) async {
  _sizeView(tester, size);
  final changes = <ReaderPreferences>[];
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showReaderSettingsSheet(
                context: context,
                initialValue: initial,
                initialSection: section,
                onChanged: changes.add,
                onPickFont: () async => null,
                onPickBackgroundImage: onPickBackgroundImage,
                onDeleteBackgroundImage: onDeleteBackgroundImage,
                deviceAvailable: true,
                systemBrightness: 0.45,
                onBrightness: (_) {},
                onBrightnessEnd: () {},
                onFollowSystem: () {},
                autoTurnActive: false,
                onAutoTurn: () {},
                einkOverride: einkOverride,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return changes;
}
