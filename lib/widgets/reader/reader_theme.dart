import 'package:material_ui/material_ui.dart';

import '../../services/reader_preferences.dart';

/// 阅读页右下角两颗动作钮（看 / 听）的直径。
///
/// 取听书胶囊里那圈圆形封面的尺寸（`AudioFloatingPlayer._width/_height`
/// 里的 42dp），两颗钮原先照官方资源按 56dp 摆，比胶囊里的图书封面大出
/// 三分之一，压在正文上也显得重。缩到 42 后与胶囊同高，两处并排时视线
/// 不再被按钮抢走；「看」展开成提示条时的宽高也按这个比例一起缩。
const double kReaderActionSize = 42;

extension ReaderThemeColors on ReaderThemePreset {
  bool get isDark => this == ReaderThemePreset.dark;

  /// #15/#9 墨水屏：纯黑白，不走任何色调推导，墨水屏量化时不产生灰阶。
  bool get isEink => this == ReaderThemePreset.eink;

  String get label => switch (this) {
    ReaderThemePreset.light => '米白',
    ReaderThemePreset.eyeCare => '青绿',
    ReaderThemePreset.parchment => '纸张',
    ReaderThemePreset.dark => '夜间',
    ReaderThemePreset.eink => '墨水屏',
    ReaderThemePreset.mistBlue => '雾蓝',
  };

  Color get backgroundColor => switch (this) {
    ReaderThemePreset.light => const Color(0xFFFAF9F6),
    ReaderThemePreset.eyeCare => const Color(0xFFE8F1DF),
    ReaderThemePreset.parchment => const Color(0xFFF3E4C2),
    ReaderThemePreset.dark => const Color(0xFF171717),
    ReaderThemePreset.eink => Colors.white,
    ReaderThemePreset.mistBlue => const Color(0xFFD8E4F0),
  };

  Color get textColor => switch (this) {
    ReaderThemePreset.light => const Color(0xFF292724),
    ReaderThemePreset.eyeCare => const Color(0xFF273128),
    ReaderThemePreset.parchment => const Color(0xFF493D2B),
    ReaderThemePreset.dark => const Color(0xFFD2D2D2),
    ReaderThemePreset.eink => Colors.black,
    ReaderThemePreset.mistBlue => const Color(0xFF243447),
  };

  Color get accentColor => switch (this) {
    ReaderThemePreset.mistBlue => const Color(0xFF3D668C),
    ReaderThemePreset.eyeCare => const Color(0xFF4F6F52),
    ReaderThemePreset.dark => const Color(0xFFE9AD82),
    ReaderThemePreset.eink => Colors.black,
    _ => const Color(0xFF9B6743),
  };

  Color get mutedTextColor {
    if (isEink) return Colors.black;
    return textColor.withValues(alpha: 0.6);
  }

  /// 官方每个阅读主题一个选区强调色(un4.j.t / ReaderCommonColor.getHighlightColor
  /// 的 b4e-b4i 资源表):light #FA6725、parchment(纸) #CC8114、eyeCare(绿)
  /// #65992E;官方另有蓝色主题 #3D85CC,我们暂无对应预设。夜间走同一橙。
  Color get selectionAccentColor => switch (this) {
    ReaderThemePreset.mistBlue => const Color(0xFF3D85CC),
    ReaderThemePreset.parchment => const Color(0xFFCC8114),
    ReaderThemePreset.eyeCare => const Color(0xFF65992E),
    ReaderThemePreset.eink => Colors.black,
    _ => const Color(0xFFFA6725),
  };

  /// The wash behind a text selection. 官方 markingConfig.b()(ReaderViewLayout
  /// 的 ie5.a 实现)= un4.j.C(theme, 0.16f) —— 强调色 @ 16%,C 会整体重设
  /// alpha,所以夜间也是 16% 橙。
  Color get selectionWashColor => selectionAccentColor.withValues(alpha: 0.16);

  /// 控点实色(un4.j.t):夜间降到 60% 的橙,其余主题用强调色原色。
  Color get selectionHandleColor =>
      isDark ? const Color(0x99FA6725) : selectionAccentColor;

  /// 划线下划线 = 强调色实色(官方 markingConfig.d() = un4.j.B(theme)),
  /// 不是正文色;夜间自带 60% alpha。
  Color get selectionUnderlineColor => selectionHandleColor;

  /// Dialogue uses a quiet theme accent.
  Color get dialogueHighlightColor => Color.alphaBlend(
    accentColor.withValues(alpha: isDark ? 0.18 : 0.12),
    backgroundColor,
  );

  Color get panelColor {
    if (isEink) return Colors.white;
    return Color.alphaBlend(
      isDark ? const Color(0x0DFFFFFF) : const Color(0x99FFFFFF),
      backgroundColor,
    );
  }

  Color get fieldColor {
    if (isEink) return Colors.white;
    return Color.alphaBlend(
      textColor.withValues(alpha: isDark ? 0.06 : 0.035),
      panelColor,
    );
  }

  Color get borderColor {
    if (isEink) return Colors.black;
    return textColor.withValues(alpha: 0.09);
  }

  /// 排版面板表面 = 阅读页背景本身(官方 bottombar/t.java 直接把面板根
  /// View 设为 readerConfig.getBackgroundColor(),面板与页面同色);chip/
  /// 控件底色另走 fieldColor(官方是白色 5% 叠加,x4 色表)。
  Color get sheetColor => backgroundColor;

  /// @ 提及高亮（段评正文）。
  Color get paraCommentMentionColor => accentColor;

  /// 段评评论正文色，评论行与回复共用。
  Color get paraCommentTextColor => textColor;

  /// Built themes per preset, keyed by the base theme's identity. `fromSeed`
  /// runs a full HCT palette build and `textTheme.apply` copies ~90 text
  /// styles, and the reader calls this on every setState (selection drags,
  /// sliders re-run it per frame) — rebuilding identical instances each time
  /// is pure waste. The app's base theme is a constant instance between hot
  /// reloads, so an identity check recomputes only when it actually changes.
  static final Map<ReaderThemePreset, (ThemeData, ThemeData)> _themeCache = {};

  ThemeData theme(ThemeData base) {
    final cached = _themeCache[this];
    if (cached != null && identical(cached.$1, base)) return cached.$2;
    final built = _buildTheme(base);
    _themeCache[this] = (base, built);
    return built;
  }

  ThemeData _buildTheme(ThemeData base) {
    // 墨水屏不走 fromSeed：HCT 色调推导会产生大量灰阶，在墨水屏上被量化
    // 成抖动/残影。直接给纯黑白 ColorScheme。
    final scheme = isEink
        ? const ColorScheme(
            brightness: Brightness.light,
            primary: Colors.black,
            onPrimary: Colors.white,
            primaryContainer: Colors.white,
            onPrimaryContainer: Colors.black,
            secondary: Colors.black,
            onSecondary: Colors.white,
            secondaryContainer: Colors.white,
            onSecondaryContainer: Colors.black,
            tertiary: Colors.black,
            onTertiary: Colors.white,
            surface: Colors.white,
            onSurface: Colors.black,
            surfaceContainerLowest: Colors.white,
            surfaceContainerLow: Colors.white,
            surfaceContainer: Colors.white,
            surfaceContainerHigh: Colors.white,
            surfaceContainerHighest: Colors.white,
            onSurfaceVariant: Colors.black,
            outline: Colors.black,
            outlineVariant: Colors.black,
            error: Colors.black,
            onError: Colors.white,
            errorContainer: Colors.white,
            onErrorContainer: Colors.black,
          )
        : ColorScheme.fromSeed(
            seedColor: accentColor,
            brightness: isDark ? Brightness.dark : Brightness.light,
          ).copyWith(
            primary: accentColor,
            onPrimary: isDark ? backgroundColor : Colors.white,
            surface: panelColor,
            onSurface: textColor,
            onSurfaceVariant: mutedTextColor,
          );
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: backgroundColor,
      // Chip 的半透明选中色绘在默认 Material 画布上，底色也须跟随阅读预设。
      canvasColor: backgroundColor,
      textTheme: base.textTheme.apply(
        bodyColor: textColor,
        displayColor: textColor,
      ),
      // Note: AppTheme fixes ListTile text colours explicitly; changing only
      // colorScheme leaves light-app/dark-reader chapter titles dark on dark.
      // See .agents/notes/implemented/bug-fix/2026-10-15-reader-directory-theme.md.
      listTileTheme: base.listTileTheme.copyWith(
        textColor: textColor,
        iconColor: mutedTextColor,
        selectedColor: accentColor,
        titleTextStyle: (base.listTileTheme.titleTextStyle ?? const TextStyle())
            .copyWith(color: textColor),
        subtitleTextStyle:
            (base.listTileTheme.subtitleTextStyle ?? const TextStyle())
                .copyWith(color: mutedTextColor),
      ),
      iconTheme: base.iconTheme.copyWith(color: mutedTextColor),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        fillColor: fieldColor,
        hintStyle: TextStyle(color: mutedTextColor),
        prefixIconColor: mutedTextColor,
        suffixIconColor: mutedTextColor,
      ),
      // 阅读明暗独立于软件主题，chip 子主题中的具体色值也须跟随阅读预设。
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: fieldColor,
        // ChoiceChip（笔记筛选 / 搜索排序）选中背景读 secondarySelectedColor，
        // FilterChip 选中读 selectedColor，两个字段都要覆盖。
        selectedColor: accentColor.withValues(alpha: 0.12),
        secondarySelectedColor: accentColor.withValues(alpha: 0.12),
        labelStyle: (base.chipTheme.labelStyle ?? const TextStyle()).copyWith(
          color: textColor,
        ),
      ),
      // 与 chipTheme 同一类泄漏：base 的 dialog / card / popup 子主题在构造时
      // 就按软件明暗解析好了具体色值，copyWith 只换 colorScheme 不会重算它们，
      // 深色软件 + 浅色阅读时弹出的对话框标题 / 卡片 / 菜单仍会漏出深色。这里
      // 一并补全，让阅读弹层配色自成一套。SnackBar 反过来保持跟随软件（深色
      // 吐司在白底阅读上才看得见），故意不覆盖。
      dialogTheme: base.dialogTheme.copyWith(
        backgroundColor: sheetColor,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: (base.dialogTheme.titleTextStyle ?? const TextStyle())
            .copyWith(color: textColor),
        contentTextStyle:
            (base.dialogTheme.contentTextStyle ?? const TextStyle()).copyWith(
              color: mutedTextColor,
            ),
      ),
      cardTheme: base.cardTheme.copyWith(
        color: panelColor,
        surfaceTintColor: Colors.transparent,
      ),
      popupMenuTheme: base.popupMenuTheme.copyWith(
        color: panelColor,
        surfaceTintColor: Colors.transparent,
      ),
      // Divider 优先读 dividerTheme.color，只设 dividerColor 会被它盖住。
      dividerTheme: DividerThemeData(
        color: borderColor,
        thickness: 0.6,
        space: 1,
      ),
      dividerColor: borderColor,
      sliderTheme: base.sliderTheme.copyWith(
        activeTrackColor: accentColor,
        inactiveTrackColor: borderColor,
        thumbColor: accentColor,
        overlayColor: accentColor.withValues(alpha: 0.12),
        trackHeight: 3,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: panelColor,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: mutedTextColor.withValues(alpha: 0.3),
      ),
    );
  }
}

extension ReaderPreferencesThemeColors on ReaderPreferences {
  Color get effectiveBackgroundColor => useCustomImage
      ? Colors.transparent
      : customBackgroundColor == null || themePreset.isEink
      ? themePreset.backgroundColor
      : Color(customBackgroundColor!);

  Color get effectiveTextColor {
    if (useCustomImage) {
      return customImageLightText ? Colors.white : Colors.black;
    }
    if (customBackgroundColor == null || themePreset.isEink) {
      return themePreset.textColor;
    }
    return effectiveBackgroundColor.computeLuminance() > 0.179
        ? Colors.black
        : Colors.white;
  }
}
