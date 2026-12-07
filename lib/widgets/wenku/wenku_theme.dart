import 'package:material_ui/material_ui.dart';

import '../../ui/core/theme/app_style_tokens.dart';
import '../../ui/core/theme/app_theme.dart';
import 'src/performance_preferences.dart';
import 'wenku_archive.dart';

abstract final class WenkuMotion {
  static const contact = Duration(milliseconds: 120);
  static const enter = Duration(milliseconds: 420);
  static const exit = Duration(milliseconds: 320);
  static const ease = Curves.easeOutCubic;
  static const retract = Curves.easeInCubic;
  static const settle = Cubic(.2, 1.08, .34, 1);
  static const spring = SpringDescription(
    mass: .64,
    stiffness: 270,
    damping: 19,
  );
}

/// The archive uses a neutral palette instead of fqapp's orange product accent.
/// The surrounding app keeps its own theme; this extension only changes the
/// ported Wenku8 surfaces below [WenkuScope].
@immutable
class WenkuAppearance extends ThemeExtension<WenkuAppearance> {
  const WenkuAppearance({required this.highContrast});

  final bool highContrast;

  @override
  WenkuAppearance copyWith({bool? highContrast}) =>
      WenkuAppearance(highContrast: highContrast ?? this.highContrast);

  @override
  WenkuAppearance lerp(WenkuAppearance? other, double t) => other == null
      ? this
      : WenkuAppearance(
          highContrast: t < .5 ? highContrast : other.highContrast,
        );
}

/// A small, interpolated set of archive/glass colors. Classic values reproduce
/// the upstream milk/stone palette exactly.
@immutable
class WenkuTonalColors extends ThemeExtension<WenkuTonalColors> {
  const WenkuTonalColors({
    required this.pageStart,
    required this.pageEnd,
    required this.milk,
    required this.darkMilk,
    required this.glassSurface,
    required this.active,
    required this.track,
    required this.thumb,
    required this.action,
  });

  final Color pageStart;
  final Color pageEnd;
  final Color milk;
  final Color darkMilk;
  final Color glassSurface;
  final Color active;
  final Color track;
  final Color thumb;
  final Color action;

  /// 墨水屏只有纯黑白两级，不随 ColorScheme 变化。
  static const eink = WenkuTonalColors(
    pageStart: Colors.white,
    pageEnd: Colors.white,
    milk: Colors.white,
    darkMilk: Colors.black,
    glassSurface: Colors.white,
    active: Colors.black,
    track: Colors.black,
    thumb: Colors.white,
    action: Colors.black,
  );

  Color tint(Brightness brightness, double opacity) =>
      brightness == Brightness.dark
      ? Color.lerp(darkMilk, glassSurface, opacity.clamp(0, 1))!
      : milk;

  @override
  WenkuTonalColors copyWith({
    Color? pageStart,
    Color? pageEnd,
    Color? milk,
    Color? darkMilk,
    Color? glassSurface,
    Color? active,
    Color? track,
    Color? thumb,
    Color? action,
  }) => WenkuTonalColors(
    pageStart: pageStart ?? this.pageStart,
    pageEnd: pageEnd ?? this.pageEnd,
    milk: milk ?? this.milk,
    darkMilk: darkMilk ?? this.darkMilk,
    glassSurface: glassSurface ?? this.glassSurface,
    active: active ?? this.active,
    track: track ?? this.track,
    thumb: thumb ?? this.thumb,
    action: action ?? this.action,
  );

  @override
  WenkuTonalColors lerp(WenkuTonalColors? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return WenkuTonalColors(
      pageStart: c(pageStart, other.pageStart),
      pageEnd: c(pageEnd, other.pageEnd),
      milk: c(milk, other.milk),
      darkMilk: c(darkMilk, other.darkMilk),
      glassSurface: c(glassSurface, other.glassSurface),
      active: c(active, other.active),
      track: c(track, other.track),
      thumb: c(thumb, other.thumb),
      action: c(action, other.action),
    );
  }
}

abstract final class WenkuTheme {
  static const ink = Color(0xFF181818);
  static const accent = Color(0xFF202020);
  static const canvas = ArchiveDesign.background;
  static const hairline = Color(0xFFD8DBD5);

  static WenkuAppearance appearanceOf(BuildContext context) =>
      Theme.of(context).extension<WenkuAppearance>() ??
      const WenkuAppearance(highContrast: false);

  /// [requestedBrightness] 仅为保持调用方签名；墨水屏主题恒为纯白底。
  static ThemeData create(
    Brightness requestedBrightness, {
    bool highContrast = false,
  }) {
    final theme = AppTheme.createTheme(Brightness.light);
    return theme.copyWith(
      extensions: [
        ...theme.extensions.values,
        const AppStyleTokens(),
        WenkuAppearance(highContrast: highContrast),
        WenkuTonalColors.eink,
      ],
    );
  }
}

/// Applies the ported Wenku8 monochrome theme. E-Ink has no entrance clock:
/// every [ArchivePart] below is handed an already-completed animation.
///
/// A host may wrap several pages in one scope. [WenkuPage] detects that scope
/// and will not install a second theme or animation controller.
class WenkuScope extends StatefulWidget {
  const WenkuScope({
    super.key,
    required this.child,
    this.reduceMotion,
    this.highContrast,
    this.performance = const PerformancePreferences(),
  });

  final Widget child;
  final bool? reduceMotion;
  final bool? highContrast;
  final PerformancePreferences performance;

  static bool isActive(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_WenkuScopeMarker>() != null;

  @override
  State<WenkuScope> createState() => _WenkuScopeState();
}

class _WenkuScopeState extends State<WenkuScope> {
  @override
  Widget build(BuildContext context) {
    final media =
        MediaQuery.maybeOf(context) ??
        const MediaQueryData(size: Size(800, 600));
    final outer = Theme.of(context);
    final highContrast = widget.highContrast ?? media.highContrast;
    final effectiveMedia = media.copyWith(
      disableAnimations: true,
      highContrast: highContrast,
    );
    final theme = WenkuTheme.create(
      outer.brightness,
      highContrast: highContrast,
    );
    return MediaQuery(
      data: effectiveMedia,
      child: Theme(
        data: theme,
        child: PerformanceScope(
          preferences: widget.performance,
          explicitReduceMotion: true,
          child: ArchiveMotionScope(
            animation: kAlwaysCompleteAnimation,
            enabled: false,
            child: _WenkuScopeMarker(
              highContrast: highContrast,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

class _WenkuScopeMarker extends InheritedWidget {
  const _WenkuScopeMarker({
    required this.highContrast,
    required super.child,
  });

  final bool highContrast;

  @override
  bool updateShouldNotify(_WenkuScopeMarker oldWidget) =>
      highContrast != oldWidget.highContrast;
}
