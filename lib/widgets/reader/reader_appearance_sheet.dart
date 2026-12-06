// Wenku8_Flutter ebcd7f1 ReaderTools category navigation and adjustment preview.
// fqapp remains authoritative for preferences, reading engines and device I/O.
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import '../../services/reader_device.dart';
import '../../services/reader_preferences.dart';
import '../wenku/wenku_ui.dart';
import 'reader_theme.dart';
import 'settings/reader_font_picker_sheet.dart';
import 'settings/reader_more_settings_sheet.dart';
import 'settings/reader_settings_state.dart';
import 'settings/reader_settings_widgets.dart';
import 'settings/reader_turn_settings.dart';

enum ReaderSettingsSection { all, appearance, operations }

Future<void> showReaderSettingsSheet({
  required BuildContext context,
  required ReaderPreferences initialValue,
  required ValueChanged<ReaderPreferences> onChanged,
  required Future<ReaderFont?> Function() onPickFont,
  Future<ReaderBackgroundImage?> Function()? onPickBackgroundImage,
  Future<void> Function(String path)? onDeleteBackgroundImage,
  required bool deviceAvailable,
  required double? systemBrightness,
  required ValueChanged<double> onBrightness,
  required VoidCallback onBrightnessEnd,
  required VoidCallback onFollowSystem,
  required bool autoTurnActive,
  required VoidCallback? onAutoTurn,
  bool einkOverride = false,
  VoidCallback? onTextReplacement,
  ReaderSettingsSection initialSection = ReaderSettingsSection.all,
  ValueChanged<bool>? onPreviewChanged,
  VoidCallback? onMarks,
}) {
  final noMotion =
      einkOverride ||
      initialValue.themePreset == ReaderThemePreset.eink ||
      MediaQuery.disableAnimationsOf(context) ||
      PerformanceScope.reduceMotionOf(context) ||
      !PerformanceScope.of(context).motion;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    // Dragging a value must not compete with the route's dismiss gesture.
    enableDrag: false,
    sheetAnimationStyle: noMotion ? AnimationStyle.noAnimation : null,
    builder: (context) => ReaderAppearanceSheet(
      initialValue: initialValue,
      onChanged: onChanged,
      onPickFont: onPickFont,
      onPickBackgroundImage: onPickBackgroundImage,
      onDeleteBackgroundImage: onDeleteBackgroundImage,
      deviceAvailable: deviceAvailable,
      systemBrightness: systemBrightness,
      onBrightness: onBrightness,
      onBrightnessEnd: onBrightnessEnd,
      onFollowSystem: onFollowSystem,
      autoTurnActive: autoTurnActive,
      onAutoTurn: onAutoTurn,
      einkOverride: einkOverride,
      onTextReplacement: onTextReplacement,
      initialSection: initialSection,
      onPreviewChanged: onPreviewChanged,
      onMarks: onMarks,
    ),
  );
}

class ReaderAppearanceSheet extends StatefulWidget {
  const ReaderAppearanceSheet({
    super.key,
    required this.initialValue,
    required this.onChanged,
    required this.onPickFont,
    this.onPickBackgroundImage,
    this.onDeleteBackgroundImage,
    required this.deviceAvailable,
    required this.systemBrightness,
    required this.onBrightness,
    required this.onBrightnessEnd,
    required this.onFollowSystem,
    required this.autoTurnActive,
    required this.onAutoTurn,
    this.einkOverride = false,
    this.onTextReplacement,
    this.initialSection = ReaderSettingsSection.all,
    this.onPreviewChanged,
    this.onMarks,
  });

  final ReaderPreferences initialValue;
  final ValueChanged<ReaderPreferences> onChanged;
  final Future<ReaderFont?> Function() onPickFont;
  final Future<ReaderBackgroundImage?> Function()? onPickBackgroundImage;
  final Future<void> Function(String path)? onDeleteBackgroundImage;
  final bool deviceAvailable;
  final double? systemBrightness;
  final ValueChanged<double> onBrightness;
  final VoidCallback onBrightnessEnd;
  final VoidCallback onFollowSystem;
  final bool autoTurnActive;
  final VoidCallback? onAutoTurn;
  final bool einkOverride;
  final VoidCallback? onTextReplacement;
  final ReaderSettingsSection initialSection;
  final ValueChanged<bool>? onPreviewChanged;
  final VoidCallback? onMarks;

  @override
  State<ReaderAppearanceSheet> createState() => _ReaderAppearanceSheetState();
}

class _ReaderAppearanceSheetState
    extends ReaderSettingsState<ReaderAppearanceSheet> {
  @override
  ReaderPreferences get initialPreferences => widget.initialValue;
  @override
  ValueChanged<ReaderPreferences> get onPreferencesChanged => widget.onChanged;

  final _behaviorKey =
      GlobalKey<ReaderSettingsState<ReaderMoreSettingsSheet>>();
  bool _closing = false;
  bool _brightnessPending = false;

  ReaderThemePreset get _displayPreset =>
      widget.einkOverride ? ReaderThemePreset.eink : value.themePreset;
  bool get _backgroundLocked => widget.einkOverride;
  bool get _reduceMotion =>
      _displayPreset.isEink ||
      MediaQuery.disableAnimationsOf(context) ||
      PerformanceScope.reduceMotionOf(context) ||
      !PerformanceScope.of(context).motion;

  bool get _alive => mounted && !_closing;

  void _apply(ReaderPreferences next) {
    if (!_alive) return;
    commitPreferences(next);
  }

  void _flushAll() {
    _behaviorKey.currentState?.flushPreferences();
    flushPreferences();
    if (_brightnessPending) {
      _brightnessPending = false;
      widget.onBrightnessEnd();
    }
  }

  void _close([VoidCallback? action]) {
    if (!_alive) return;
    _flushAll();
    _closing = true;
    Navigator.pop(context);
    action?.call();
  }

  Future<void> _openFontPicker() async {
    _flushAll();
    final selection = await showReaderFontPicker(
      context: context,
      preset: _displayPreset,
      currentPath: value.fontPath,
      currentName: value.fontName,
      onPickFont: widget.onPickFont,
      currentBuiltinSerif: value.builtinSerifFont,
    );
    if (!_alive || selection == null) return;
    _apply(
      value.copyWith(
        fontPath: selection.path,
        fontName: selection.name,
        builtinSerifFont: selection.builtinSerif,
      ),
    );
  }

  Future<void> _openBackgroundImagePicker() async {
    _flushAll();
    try {
      final image = await widget.onPickBackgroundImage?.call();
      if (!_alive || image == null) return;
      final oldPath = value.customImagePath;
      _apply(
        value.copyWith(
          customImagePath: image.path,
          useCustomImage: true,
          clearCustomBackground: true,
        ),
      );
      if (oldPath.isNotEmpty && oldPath != image.path) {
        await widget.onDeleteBackgroundImage?.call(oldPath);
      }
    } catch (_) {
      if (mounted && !_closing) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(const SnackBar(content: Text('图片导入失败')));
      }
    }
  }

  Future<void> _deleteBackgroundImage() async {
    final path = value.customImagePath;
    _apply(value.copyWith(useCustomImage: false, clearCustomImagePath: true));
    if (path.isNotEmpty) await widget.onDeleteBackgroundImage?.call(path);
  }

  @override
  void dispose() {
    _flushAll();
    _closing = true;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final preset = _displayPreset;
    final noMotion = _reduceMotion;
    final media = MediaQuery.of(context);
    final inlineSection = switch (widget.initialSection) {
      ReaderSettingsSection.operations => ReaderBehaviorCategory.operations,
      _ => null,
    };
    Widget panel = ReaderSettingsTheme(
      preset: preset,
      child: Theme(
        data: preset.theme(Theme.of(context)),
        child: MediaQuery(
          data: media.copyWith(
            disableAnimations: noMotion,
            highContrast: media.highContrast || preset.isEink,
          ),
          child: ReaderSettingsSheetFrame(
            preset: preset,
            title: '阅读设置',
            closeTooltip: '关闭排版设置',
            scrollKey: const ValueKey('reader-appearance-scroll'),
            maxHeightFactor: .82,
            onClose: _flushAll,
            children: [
              if (widget.deviceAvailable) _classicBrightnessRow(),
              _classicNegativeBrightnessRow(),
              _classicFontSizeRow(),
              _classicBackgroundRow(preset),
              if (value.useCustomImage && !_backgroundLocked)
                _customImageSettings(),
              if (_backgroundLocked) _classicBackgroundLockNotice(preset),
              ReaderTurnSettings(value: value, onChanged: _apply),
              _spacingRow(),
              const ReaderSettingsDivider(),
              _classicActionsRow(),
              if (inlineSection != null) ...[
                const ReaderSettingsDivider(),
                _behavior(inlineSection),
              ],
            ],
          ),
        ),
      ),
    );
    panel = PerformanceScope(
      preferences: preset.isEink
          ? const PerformancePreferences(enabled: true)
          : PerformanceScope.of(context),
      explicitReduceMotion: noMotion,
      child: panel,
    );
    return PopScope<void>(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        _flushAll();
        _closing = true;
      },
      child: panel,
    );
  }

  /// Brightness: the old Material [Slider] plus 跟随系统. Dragging goes to the
  /// page immediately; release settles the device write and the last value.
  Widget _classicBrightnessRow() {
    const key = ValueKey('reader-brightness');
    void change(double level) {
      if (!_alive) return;
      setState(
        () => value = value.copyWith(
          brightness: level,
          followSystemBrightness: false,
        ),
      );
      _brightnessPending = true;
      widget.onBrightness(level);
    }

    return ReaderSettingsRow(
      label: '亮度',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final slider = Slider(
            key: key,
            value: value.followSystemBrightness
                ? widget.systemBrightness ?? value.brightness
                : value.brightness,
            min: 0.02,
            max: 1,
            onChanged: change,
            onChangeEnd: (level) {
              if (!_alive) return;
              change(level);
              _brightnessPending = false;
              widget.onBrightnessEnd();
              flushPreferences();
            },
            semanticFormatterCallback: (level) =>
                '亮度 ${(level * 100).round()}%',
          );
          final follow = TextButton(
            key: const ValueKey('reader-follow-system'),
            style: TextButton.styleFrom(
              foregroundColor: value.followSystemBrightness
                  ? _displayPreset.accentColor
                  : _displayPreset.mutedTextColor,
            ),
            onPressed: _toggleFollowSystem,
            child: const Text('跟随系统', style: TextStyle(fontSize: 12)),
          );
          if (constraints.maxWidth < 220) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [slider, follow],
            );
          }
          return Row(
            children: [
              Expanded(child: slider),
              const SizedBox(width: 4),
              follow,
            ],
          );
        },
      ),
    );
  }

  Widget _classicNegativeBrightnessRow() {
    const key = ValueKey('reader-negative-brightness');
    void change(double level, {bool finish = false}) {
      if (!_alive) return;
      _apply(value.copyWith(negativeBrightness: level));
      if (finish) flushPreferences();
    }

    return ReaderSettingsRow(
      label: '正文压暗',
      child: Slider(
        key: key,
        value: value.negativeBrightness,
        min: ReaderPreferences.minNegativeBrightness,
        max: ReaderPreferences.maxNegativeBrightness,
        divisions: 30,
        onChanged: change,
        onChangeEnd: (level) => change(level, finish: true),
        semanticFormatterCallback: (level) => '正文压暗 ${(level * 100).round()}%',
      ),
    );
  }

  Widget _classicFontSizeRow() => ReaderSettingsRow(
    label: '字号',
    child: _ClassicFontSizeStepper(
      value: value.fontSize,
      onChanged: (size) => _apply(value.copyWith(fontSize: size)),
    ),
  );

  Widget _classicBackgroundRow(ReaderThemePreset preset) => ReaderSettingsRow(
    label: '背景',
    child: LayoutBuilder(
      builder: (context, constraints) {
        final count = ReaderThemePreset.values.length + 1;
        final diameter = (constraints.maxWidth / count - 4)
            .clamp(24.0, 38.0)
            .toDouble();
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final choice in ReaderThemePreset.values)
              _classicSwatch(preset, choice, diameter),
            _classicCustomImageSwatch(preset, diameter),
          ],
        );
      },
    ),
  );

  Widget _classicBackgroundLockNotice(ReaderThemePreset preset) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Text(
      '全局墨水屏模式已开启，背景跟随全局设置',
      style: TextStyle(color: preset.mutedTextColor, fontSize: 12),
    ),
  );

  /// Background swatch: a ring on the selected choice, tap disabled while a
  /// global e-ink override owns the preset.
  Widget _classicSwatch(
    ReaderThemePreset preset,
    ReaderThemePreset choice,
    double diameter,
  ) {
    final selected =
        choice == _displayPreset &&
        (_backgroundLocked ||
            (!value.useCustomImage && value.customBackgroundColor == null));
    return Semantics(
      selected: selected,
      button: true,
      label: '${choice.label}阅读背景',
      child: InkWell(
        key: ValueKey('reader-theme-${choice.name}'),
        onTap: _backgroundLocked
            ? null
            : () => _apply(
                value.copyWith(
                  themePreset: choice,
                  clearCustomBackground: true,
                  useCustomImage: false,
                ),
              ),
        borderRadius: BorderRadius.circular(diameter / 2),
        child: Container(
          width: diameter,
          height: diameter,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? preset.accentColor : Colors.transparent,
              width: 1.3,
            ),
          ),
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: choice.backgroundColor,
              border: Border.all(color: preset.borderColor, width: 0.5),
            ),
            alignment: Alignment.center,
            child: Text(
              '阅',
              style: TextStyle(
                color: choice.textColor,
                fontSize: diameter * 13 / 38,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _classicCustomImageSwatch(ReaderThemePreset preset, double diameter) {
    final selected = value.useCustomImage && !_backgroundLocked;
    return Semantics(
      selected: selected,
      button: true,
      label: '自定义图片阅读背景',
      child: InkWell(
        key: const ValueKey('reader-theme-customImage'),
        onTap: _backgroundLocked
            ? null
            : () async {
                if (value.customImagePath.isEmpty) {
                  await _openBackgroundImagePicker();
                } else {
                  _apply(
                    value.copyWith(
                      useCustomImage: true,
                      clearCustomBackground: true,
                    ),
                  );
                }
              },
        borderRadius: BorderRadius.circular(diameter / 2),
        child: Container(
          width: diameter,
          height: diameter,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: preset.fieldColor,
            border: Border.all(
              color: selected ? preset.accentColor : preset.borderColor,
              width: selected ? 1.3 : 0.5,
            ),
          ),
          child: Icon(LucideIcons.image, size: diameter * .52),
        ),
      ),
    );
  }

  Widget _customImageSettings() => Column(
    children: [
      ReaderSettingsRow(
        label: '遮罩浓度',
        child: Slider(
          key: const ValueKey('reader-custom-image-overlay-opacity'),
          value: value.customImageOverlayOpacity,
          min: 0,
          max: .8,
          divisions: 16,
          onChanged: (opacity) =>
              _apply(value.copyWith(customImageOverlayOpacity: opacity)),
          onChangeEnd: (_) => flushPreferences(),
          semanticFormatterCallback: (opacity) =>
              '遮罩浓度 ${(opacity * 100).round()}%',
        ),
      ),
      ReaderSettingsChipRow(
        children: [
          for (final mode in ReaderImageOverlayMode.values)
            ReaderSettingsChip(
              key: ValueKey('reader-image-overlay-${mode.name}'),
              label: _overlayModeLabel(mode),
              selected: value.customImageOverlayMode == mode,
              onTap: () => _apply(value.copyWith(customImageOverlayMode: mode)),
            ),
        ],
      ),
      ReaderSettingsChipRow(
        children: [
          ReaderSettingsChip(
            key: const ValueKey('reader-image-text-dark'),
            label: '深色文字',
            selected: !value.customImageLightText,
            onTap: () => _apply(value.copyWith(customImageLightText: false)),
          ),
          ReaderSettingsChip(
            key: const ValueKey('reader-image-text-light'),
            label: '浅色文字',
            selected: value.customImageLightText,
            onTap: () => _apply(value.copyWith(customImageLightText: true)),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: TextButton.icon(
                key: const ValueKey('reader-custom-image-replace'),
                onPressed: _openBackgroundImagePicker,
                icon: const Icon(LucideIcons.replace, size: 16),
                label: const Text('更换图片'),
              ),
            ),
            Expanded(
              child: TextButton.icon(
                key: const ValueKey('reader-custom-image-delete'),
                onPressed: _deleteBackgroundImage,
                icon: const Icon(LucideIcons.trash, size: 16),
                label: const Text('删除图片'),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  static String _overlayModeLabel(ReaderImageOverlayMode mode) =>
      switch (mode) {
        ReaderImageOverlayMode.followText => '跟随文字',
        ReaderImageOverlayMode.black => '黑色遮罩',
        ReaderImageOverlayMode.white => '白色遮罩',
      };

  Widget _classicActionsRow() => Padding(
    padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
    child: Wrap(
      alignment: WrapAlignment.spaceEvenly,
      spacing: 4,
      runSpacing: 4,
      children: [
        _classicActionButton(
          key: const ValueKey('reader-auto-turn'),
          icon: widget.autoTurnActive
              ? LucideIcons.circle_pause
              : LucideIcons.circle_play,
          label: widget.autoTurnActive ? '停止自动翻页' : '自动翻页',
          onTap: widget.onAutoTurn == null
              ? null
              : () => _close(widget.onAutoTurn),
        ),
        _classicActionButton(
          key: const ValueKey('reader-font-picker'),
          icon: LucideIcons.type,
          label: '字体',
          onTap: _openFontPicker,
        ),
        _classicActionButton(
          key: const ValueKey('reader-more-appearance'),
          icon: LucideIcons.sliders_horizontal,
          label: '更多设置',
          trailing: true,
          onTap: _openMore,
        ),
        if (widget.onMarks != null)
          _classicActionButton(
            key: const ValueKey('reader-settings-marks'),
            icon: LucideIcons.bookmark,
            label: '书签',
            onTap: () => _close(widget.onMarks),
          ),
      ],
    ),
  );

  Widget _classicActionButton({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool trailing = false,
  }) {
    final preset = _displayPreset;
    final chevron = trailing
        ? Icon(
            LucideIcons.chevron_right,
            size: 16,
            color: preset.mutedTextColor,
          )
        : null;
    return TextButton(
      key: key,
      onPressed: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 13)),
          if (chevron != null) ...[const SizedBox(width: 2), chevron],
        ],
      ),
    );
  }

  /// 更多设置 opens the existing full sheet (typography, operations, page,
  /// text replacement, e-ink refresh). It is not a second
  /// preference owner: its values land back here and are flushed on close.
  Future<void> _openMore() async {
    _flushAll();
    final result = await showReaderMoreSettings(
      context: context,
      initialValue: value,
      einkOverride: widget.einkOverride,
      backgroundLocked: _backgroundLocked,
      onChanged: (next) {
        if (!_alive) return;
        adoptPreferences(next);
        widget.onChanged(next.normalized());
      },
    );
    if (!_alive) return;
    if (result == ReaderMoreSettingsResult.textReplacement) {
      _close(widget.onTextReplacement);
    }
  }

  Widget _behavior(ReaderBehaviorCategory category) => ReaderMoreSettingsSheet(
    key: _behaviorKey,
    initialValue: value,
    onChanged: _apply,
    einkOverride: widget.einkOverride,
    backgroundLocked: _backgroundLocked,
    category: category,
    embedded: true,
    onAction: (action) => _close(switch (action) {
      ReaderMoreSettingsResult.textReplacement => widget.onTextReplacement,
    }),
  );

  void _toggleFollowSystem() {
    if (!_alive) return;
    _flushAll();
    setState(
      () => value = value.copyWith(
        followSystemBrightness: !value.followSystemBrightness,
      ),
    );
    widget.onFollowSystem();
  }

  Widget _spacingRow() => ReaderSettingsRow(
    label: '间距',
    child: ReaderSettingsChipRow(
      children: [
        for (final option in const [
          ('compact', '紧凑', 1.5, 6.0, 12.0, 8.0),
          ('standard', '标准', 1.8, 12.0, 20.0, 16.0),
          ('loose', '宽松', 2.1, 20.0, 32.0, 28.0),
        ])
          ReaderSettingsChip(
            key: ValueKey('reader-spacing-${option.$1}'),
            label: option.$2,
            selected:
                (value.lineHeight - option.$3).abs() < .001 &&
                (value.paragraphSpacing - option.$4).abs() < .001 &&
                (value.horizontalPadding - option.$5).abs() < .001 &&
                (value.verticalPadding - option.$6).abs() < .001,
            onTap: () => _apply(
              value.copyWith(
                lineHeight: option.$3,
                paragraphSpacing: option.$4,
                horizontalPadding: option.$5,
                verticalPadding: option.$6,
              ),
            ),
          ),
      ],
    ),
  );
}

/// 字号步进器：A− / 当前字号 / A+（pre-#291 panel control，M3 之前的圆角块）。
class _ClassicFontSizeStepper extends StatelessWidget {
  const _ClassicFontSizeStepper({required this.value, required this.onChanged});

  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final preset = ReaderSettingsTheme.of(context);
    // 官方 `rm4.e.k()/l()`：A−/A+ 在档位表上走一格（不是 ±1pt），
    // 到了首/末档就没有下一格，按钮自动置灰。
    final index = ReaderPreferences.fontSizeIndex(value);
    final previous = index > 0 ? ReaderPreferences.fontSizes[index - 1] : null;
    final next = index < ReaderPreferences.fontSizes.length - 1
        ? ReaderPreferences.fontSizes[index + 1]
        : null;
    Widget end({
      required String glyph,
      required double fontSize,
      required double? target,
      required String tooltip,
      required Key key,
    }) {
      return Expanded(
        child: Tooltip(
          message: tooltip,
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(90),
            onTap: target == null ? null : () => onChanged(target),
            child: Container(
              constraints: const BoxConstraints(minHeight: 36),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: preset.fieldColor,
                borderRadius: BorderRadius.circular(90),
              ),
              child: Text(
                glyph,
                style: TextStyle(
                  color: preset.textColor,
                  fontSize: fontSize,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      key: const ValueKey('reader-font-size'),
      child: Row(
        children: [
          end(
            key: const ValueKey('reader-font-size-decrease'),
            glyph: 'A−',
            fontSize: 14,
            target: previous,
            tooltip: '减小字号',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              ReaderPreferences.snapFontSize(value).round().toString(),
              style: TextStyle(color: preset.accentColor, fontSize: 13),
            ),
          ),
          end(
            key: const ValueKey('reader-font-size-increase'),
            glyph: 'A+',
            fontSize: 20,
            target: next,
            tooltip: '增大字号',
          ),
        ],
      ),
    );
  }
}
