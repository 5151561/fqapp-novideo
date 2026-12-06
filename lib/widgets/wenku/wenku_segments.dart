// Ported from Wenku8_Flutter (revision ebcd7f1):
//   lib/glass_controls.dart -> AppGlassSegments, AppGlassSwitch
//   lib/glass_choices.dart  -> GlassChoiceGroup
//
// Mechanical substitutions for dependencies fqapp does not carry:
// - `app_haptics.dart` -> the HapticCue/AppHaptics API re-exported by
//   `wenku_glass.dart` from `src/app_haptics.dart` (same names; the upstream
//   persisted haptics settings service is already absent).
// - `app_ui.dart`'s AppText -> `src/app_text.dart`.
// - `app_ui.dart`'s GlassTextButton -> `wenku_glass.dart` (same
//   compact/selected/onPressed API; the shared control owns the glass face).
// - `package:cupertino_ui/cupertino_ui.dart` -> `package:material_ui/material_ui.dart`; these
//   widgets only used members both libraries expose.
// - Controls use flat, zero-shader, crisp bordered pure-Flutter rendering
//   suitable for E-Ink displays.
//
// AppGlassSwitch is carried here because the shelf options sheet's repeat-fill
// row uses the upstream toggle; the settings line's `glass_controls.dart`
// duplicate is unified onto this copy.
//
// fqapp additions:
// - `GlassChoiceGroup.showLabel` / `disabledOptions` (the shelf filter sheet
//   hides section labels and disables the cached source until the scan ends).
// - `WenkuControls.toggle` maps the upstream `AppControls.toggle` recipe onto
//   fqapp's `WenkuTonalColors` active/track/thumb tokens, with distinct black/
//   white ON vs OFF states on e-ink.

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'src/app_text.dart';
import 'wenku_archive.dart';
import 'wenku_glass.dart';
import 'wenku_theme.dart';

class AppGlassSegments<T extends Object> extends StatelessWidget {
  const AppGlassSegments({
    super.key,
    required this.groupValue,
    required this.children,
    required this.onValueChanged,
    required this.backgroundColor,
    required this.borderColor,
    required this.selectedColor,
    required this.foregroundColor,
    this.selectedForegroundColor,
    this.animated = true,
    this.disabledChildren = const {},
    this.haptics = true,
    this.dense = false,
  });

  /// fqapp addition: e-ink draws a solid ink pill, so its label inverts.
  final Color? selectedForegroundColor;

  /// fqapp addition（issue #478）：窄框模式。书架页的一级 tab 只承担切换，
  /// 不需要 48dp 的从容框，胶囊 48 → 44、外圈竖向留白 4 → 3，整行少 6dp。
  final bool dense;
  final T? groupValue;
  final bool haptics;
  final bool animated;
  final Map<T, Widget> children;
  final ValueChanged<T?> onValueChanged;
  final Set<T> disabledChildren;
  final Color backgroundColor;
  final Color borderColor;
  final Color selectedColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final keys = children.keys.toList();
      final labels = [
        for (final child in children.values)
          child is Text ? child.data ?? '' : '',
      ];
      final textStyle = DefaultTextStyle.of(
        context,
      ).style.copyWith(fontSize: 14, height: 1.4, color: foregroundColor);
      const gutter = 4.0;
      const innerPad = 3.0;
      final maxWidth = constraints.maxWidth.isFinite
          ? constraints.maxWidth
          : 320.0;
      final width = math.max(1.0, maxWidth - gutter * 2);
      final innerWidth = math.max(1.0, width - innerPad * 2 - 2.0);
      final cellWidth = keys.isEmpty ? innerWidth : innerWidth / keys.length;
      var height = dense ? 44.0 : 48.0;
      for (final label in labels) {
        final painter = TextPainter(
          text: TextSpan(text: label, style: textStyle),
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: Directionality.of(context),
        )..layout(maxWidth: math.max(1.0, cellWidth));
        height = math.max(height, painter.height + (dense ? 10 : 12));
        painter.dispose();
      }
      final selectedIndex = math.max(
        0,
        keys.indexWhere((key) => key == groupValue),
      );
      final plain =
          WenkuTheme.isEinkOf(context) || MediaQuery.highContrastOf(context);
      final radius = height / 2;
      final pillRadius = math.max(0.0, (height - innerPad * 2 - 2.0) / 2);
      return Padding(
        padding: EdgeInsets.symmetric(
          horizontal: gutter,
          vertical: dense ? 3 : 4,
        ),
        child: Container(
          width: width,
          height: height,
          padding: const EdgeInsets.all(innerPad),
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: borderColor, width: 1.0),
          ),
          child: Stack(
            children: [
              if (keys.isNotEmpty)
                AnimatedPositioned(
                  duration: animated ? WenkuMotion.enter : Duration.zero,
                  curve: WenkuMotion.ease,
                  left: selectedIndex * cellWidth,
                  width: cellWidth,
                  top: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: selectedColor,
                      borderRadius: BorderRadius.circular(pillRadius),
                    ),
                  ),
                ),
              Row(
                children: [
                  for (var index = 0; index < keys.length; index++)
                    Expanded(
                      child: _buildSegment(
                        context,
                        keyValue: keys[index],
                        child: children[keys[index]]!,
                        selected: index == selectedIndex,
                        disabled: disabledChildren.contains(keys[index]),
                        plain: plain,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _buildSegment(
    BuildContext context, {
    required T keyValue,
    required Widget child,
    required bool selected,
    required bool disabled,
    required bool plain,
  }) {
    final color = selected
        ? (selectedForegroundColor ?? foregroundColor)
        : disabled
        ? foregroundColor.withValues(alpha: .38)
        : plain
        ? foregroundColor
        : foregroundColor.withValues(alpha: .72);
    return Semantics(
      button: true,
      selected: selected,
      enabled: !disabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: disabled
            ? null
            : () {
                if (haptics && keyValue != groupValue) {
                  AppHaptics.play(context, HapticCue.selection);
                }
                onValueChanged(keyValue);
              },
        child: Center(
          child: DefaultTextStyle.merge(
            style: TextStyle(
              color: color,
              fontSize: 14,
              height: 1.4,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
            child: IconTheme.merge(
              data: IconThemeData(color: color),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Small, visible sets of choices share the app's control surface and hit area.
class GlassChoiceGroup<T> extends StatelessWidget {
  const GlassChoiceGroup({
    super.key,
    required this.name,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.leading,
    this.optionName,
    this.labelSize = 14,
    this.optionSize = 13,
    this.enabled = true,
    this.columns,
    this.showLabel = true,
    this.disabledOptions = const {},
  });
  final String name, label;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;
  final Widget Function(T)? leading;
  final String Function(T)? optionName;
  final double labelSize, optionSize;
  final bool enabled;
  final int? columns;

  /// fqapp addition: a caller that already renders its own section heading can
  /// hide the small inline label.
  final bool showLabel;

  /// fqapp addition: options that stay visible but cannot be chosen.
  final Set<T> disabledOptions;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (showLabel)
        Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 4),
          child: AppText(
            label,
            style: TextStyle(fontSize: labelSize, fontWeight: FontWeight.w600),
          ),
        ),
      if (columns == null)
        _choices()
      else
        LayoutBuilder(
          builder: (context, constraints) {
            final count =
                constraints.maxWidth < 280 ||
                    MediaQuery.textScalerOf(context).scale(optionSize) >
                        optionSize * 1.3
                ? 1
                : columns!;
            return _choices(
              width: (constraints.maxWidth - 8 * (count - 1)) / count,
            );
          },
        ),
    ],
  );

  Widget _choices({double? width}) => Wrap(
    spacing: 8,
    children: [
      for (final entry in options.entries)
        SizedBox(
          width: width,
          child: Semantics(
            selected: entry.key == value,
            enabled: enabled && !disabledOptions.contains(entry.key),
            inMutuallyExclusiveGroup: true,
            child: GlassTextButton(
              compact: true,
              selected: entry.key == value,
              key: ValueKey(
                '$name-${optionName?.call(entry.key) ?? entry.key}',
              ),
              onPressed: enabled && !disabledOptions.contains(entry.key)
                  ? () => onChanged(entry.key)
                  : null,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (leading != null) ...[
                    leading!(entry.key),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: AppText(
                      entry.value,
                      style: TextStyle(
                        fontSize: optionSize,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );
}

/// Flat crisp bordered toggle switch: controlled value, disabled state,
/// keyboard activation and a 48dp minimum target.
class AppGlassSwitch extends StatefulWidget {
  const AppGlassSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.activeColor,
    required this.inactiveColor,
    required this.thumbColor,
    required this.reduceMotion,
    this.haptics = true,
    this.optimistic = true,
    this.semanticLabel,
  });
  final bool value, reduceMotion, haptics;

  /// Whether the thumb may move before an asynchronous [onChanged] settles.
  /// Confirmation / permission flows pass false so the control keeps showing
  /// the persisted value until the callback actually commits it.
  final bool optimistic;
  final String? semanticLabel;
  final FutureOr<void> Function(bool)? onChanged;
  final Color activeColor, inactiveColor, thumbColor;
  @override
  State<AppGlassSwitch> createState() => _AppGlassSwitchState();
}

class _AppGlassSwitchState extends State<AppGlassSwitch> {
  static const _trackWidth = 54.0;
  static const _trackHeight = 26.0;
  static const _thumbWidth = 24.0;
  static const _thumbHeight = 19.0;
  static const _inset = 2.0;

  bool? _pending;
  int _request = 0;
  bool get _value => _pending ?? widget.value;

  Future<void> _change(bool value) async {
    final action = widget.onChanged;
    if (action == null || value == _value) return;
    if (widget.haptics) AppHaptics.play(context, HapticCue.selection);
    final request = ++_request;
    // Non-optimistic controls keep the controlled value on screen until the
    // callback commits (or rejects) the change.
    if (widget.optimistic) setState(() => _pending = value);
    try {
      await action(value);
    } finally {
      if (mounted && request == _request) setState(() => _pending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final highContrast =
        WenkuTheme.isEinkOf(context) || MediaQuery.highContrastOf(context);
    final active = enabled
        ? widget.activeColor
        : widget.activeColor.withValues(alpha: .4);
    final inactive = enabled
        ? widget.inactiveColor
        : widget.inactiveColor.withValues(alpha: .5);
    final thumb = enabled
        ? widget.thumbColor
        : widget.thumbColor.withValues(alpha: .55);
    final trackColor = _value ? active : inactive;
    final borderColor = _value
        ? active
        : highContrast
        ? (enabled ? scheme.outline : scheme.outline.withValues(alpha: .5))
        : (enabled
              ? theme.dividerColor
              : theme.dividerColor.withValues(alpha: .5));
    return Semantics(
      label: widget.semanticLabel,
      toggled: _value,
      enabled: enabled,
      onTap: enabled ? () => _change(!_value) : null,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.space): () {
            if (enabled) _change(!_value);
          },
          const SingleActivator(LogicalKeyboardKey.enter): () {
            if (enabled) _change(!_value);
          },
        },
        child: Focus(
          canRequestFocus: enabled,
          child: IgnorePointer(
            ignoring: !enabled,
            child: ExcludeSemantics(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _change(!_value),
                onHorizontalDragEnd: (details) {
                  final velocity = details.primaryVelocity ?? 0;
                  if (velocity > 100) {
                    _change(true);
                  } else if (velocity < -100) {
                    _change(false);
                  }
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: _trackWidth,
                    minHeight: 48,
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Container(
                      width: _trackWidth,
                      height: _trackHeight,
                      padding: const EdgeInsets.all(_inset),
                      decoration: BoxDecoration(
                        color: trackColor,
                        borderRadius: BorderRadius.circular(_trackHeight / 2),
                        border: Border.all(color: borderColor, width: 1.5),
                      ),
                      child: AnimatedAlign(
                        duration: widget.reduceMotion
                            ? Duration.zero
                            : WenkuMotion.contact,
                        curve: WenkuMotion.ease,
                        alignment: _value
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          width: _thumbWidth,
                          height: _thumbHeight,
                          decoration: BoxDecoration(
                            color: thumb,
                            borderRadius: BorderRadius.circular(
                              _thumbHeight / 2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Entry point for archive toggle and segmented controls using flat bordered
/// surfaces.
abstract final class WenkuControls {
  /// Archive toggle switch with distinct ON/OFF tracks on e-ink (solid black
  /// track + white thumb when ON; white track + black border + black thumb
  /// when OFF).
  static Widget toggle(
    BuildContext context, {
    Key? key,
    required bool value,
    required FutureOr<void> Function(bool)? onChanged,
    bool haptics = true,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tonal = Theme.of(context).extension<WenkuTonalColors>();
    final eink = WenkuTheme.isEinkOf(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final Color active;
    final Color inactive;
    final Color thumb;
    if (eink) {
      active = scheme.onSurface;
      inactive = scheme.surface;
      thumb = value ? scheme.surface : scheme.onSurface;
    } else {
      active = highContrast
          ? const Color(0xFF747474)
          : tonal?.active ??
                Color.lerp(
                  scheme.onSurface,
                  scheme.surface,
                  scheme.brightness == Brightness.dark ? .46 : .48,
                )!;
      inactive =
          tonal?.track ??
          Color.lerp(
            scheme.surface,
            scheme.onSurface,
            scheme.brightness == Brightness.dark ? .16 : .10,
          )!;
      thumb = tonal?.thumb ?? ArchiveDesign.milk;
    }
    return AppGlassSwitch(
      key: key,
      value: value,
      onChanged: onChanged,
      haptics: haptics,
      activeColor: active,
      inactiveColor: inactive,
      thumbColor: thumb,
      reduceMotion: MediaQuery.disableAnimationsOf(context),
    );
  }

  static Widget segments<T extends Object>(
    BuildContext context, {
    Key? key,
    required T? groupValue,
    required Map<T, Widget> children,
    required ValueChanged<T?> onValueChanged,
    Set<T> disabledChildren = const {},
    bool haptics = true,
    bool dense = false,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // fqapp e-ink / high contrast: solid ink capsule with inverted text on a
    // crisp bordered surface.
    final plain =
        WenkuTheme.isEinkOf(context) || MediaQuery.highContrastOf(context);
    return DefaultTextStyle.merge(
      style: TextStyle(
        color: scheme.onSurface,
        fontSize: 14,
        height: 1.4,
        fontWeight: FontWeight.w500,
      ),
      child: AppGlassSegments<T>(
        key: key,
        groupValue: groupValue,
        children: children,
        disabledChildren: disabledChildren,
        haptics: haptics,
        dense: dense,
        onValueChanged: onValueChanged,
        backgroundColor: scheme.surface,
        borderColor: plain ? scheme.outline : theme.dividerColor,
        selectedColor: plain
            ? scheme.onSurface
            : scheme.onSurface.withValues(alpha: .10),
        foregroundColor: scheme.onSurface,
        selectedForegroundColor: plain ? scheme.surface : scheme.onSurface,
        animated: !MediaQuery.disableAnimationsOf(context),
      ),
    );
  }
}
