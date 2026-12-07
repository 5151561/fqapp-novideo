import 'package:material_ui/material_ui.dart';

/// Shared appearance tokens for the unified E-Ink reader UI.
@immutable
class AppStyleTokens extends ThemeExtension<AppStyleTokens> {
  const AppStyleTokens({
    this.panelRadius = 16,
    this.coverRadius = 10,
    this.panelPadding = 12,
    this.pageGutter = 16,
    this.sectionGap = 16,
    this.entryGap = 8,
    this.showDecorativeCodes = false,
  });

  static AppStyleTokens of(BuildContext context) =>
      Theme.of(context).extension<AppStyleTokens>() ?? const AppStyleTokens();

  final double panelRadius;
  final double coverRadius;
  final double panelPadding;
  final double pageGutter;
  final double sectionGap;
  final double entryGap;
  final bool showDecorativeCodes;

  @override
  AppStyleTokens copyWith({
    double? panelRadius,
    double? coverRadius,
    double? panelPadding,
    double? pageGutter,
    double? sectionGap,
    double? entryGap,
    bool? showDecorativeCodes,
  }) => AppStyleTokens(
    panelRadius: panelRadius ?? this.panelRadius,
    coverRadius: coverRadius ?? this.coverRadius,
    panelPadding: panelPadding ?? this.panelPadding,
    pageGutter: pageGutter ?? this.pageGutter,
    sectionGap: sectionGap ?? this.sectionGap,
    entryGap: entryGap ?? this.entryGap,
    showDecorativeCodes: showDecorativeCodes ?? this.showDecorativeCodes,
  );

  @override
  AppStyleTokens lerp(AppStyleTokens? other, double t) {
    if (other == null) return this;
    double blend(double a, double b) => a + (b - a) * t;
    return AppStyleTokens(
      panelRadius: blend(panelRadius, other.panelRadius),
      coverRadius: blend(coverRadius, other.coverRadius),
      panelPadding: blend(panelPadding, other.panelPadding),
      pageGutter: blend(pageGutter, other.pageGutter),
      sectionGap: blend(sectionGap, other.sectionGap),
      entryGap: blend(entryGap, other.entryGap),
      showDecorativeCodes: t < .5
          ? showDecorativeCodes
          : other.showDecorativeCodes,
    );
  }
}
