import 'package:material_ui/material_ui.dart';

/// Home colours for the unified classic / E-Ink presentation.
///
/// 墨水屏专用：所有纸面 / 文字 / 线条都是纯黑白（#15/#9），没有灰阶也没有
/// 强调色。[dark] 只保留给仍按亮度分支的调用方（弹层底色、描边），不再
/// 影响这里任何一个颜色。
class HomePalette {
  static const accent = Color(0xFFEF5038);
  static const accentStrong = Color(0xFFC73D29);
  final bool dark;

  const HomePalette(this.dark);

  factory HomePalette.of(BuildContext context) =>
      HomePalette(Theme.of(context).brightness == Brightness.dark);

  Color get canvas => Colors.white;
  Color get surface => Colors.white;
  Color get ink => Colors.black;
  Color get muted => Colors.black;
  Color get accentText => Colors.black;
  Color get soft => Colors.white;
  Color get line => Colors.black;
  Color get grid => Colors.transparent;

  /// 细线之上的定位方块：分区标签、选中态都用它。
  Color get mark => Colors.black;

  Color get searchBar => Colors.white;
  Color get searchBarText => Colors.black;

  /// 正文次级色；墨水屏没有灰阶，与 [ink] 同为纯黑。
  Color get body => Colors.black;
}

/// 底部弹层（bottom sheet）的底色。
///
/// 深色 / OLED 下换成比画布高一档的 surface：barrier 的黑色叠在纯黑画布
/// 上不会让页面变暗，弹层若仍取 canvas 就和页面连成一片，看不出上缘；
/// 浅色仍用原来的画布色，弹层靠 barrier 变暗区分。
Color homeSheetColor(HomePalette palette) =>
    palette.dark ? palette.surface : palette.canvas;

/// 弹层里成组的卡片：深色下比 [homeSheetColor] 再错一档（字段色），
/// 浅色仍是白卡。
Color homeSheetCardColor(HomePalette palette) =>
    palette.dark ? palette.soft : palette.surface;

/// 弹层上缘的一圈发丝线：OLED 下画布与浮层都是近黑，没有它边界仍不明显。
///
/// 只给深色 / OLED：浅色弹层与奶白画布本来就靠 barrier 区分，多一圈线反而
/// 突兀；墨水屏 `line` 是纯黑，下发了就会在弹层四周描出一圈黑边。
RoundedRectangleBorder homeSheetShape(HomePalette palette, {double top = 24}) =>
    RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(top)),
      side: palette.dark
          ? BorderSide(color: palette.line.withValues(alpha: 0.8), width: 0.8)
          : BorderSide.none,
    );

/// Pointer, keyboard and accessibility activation share the same action.
///
/// 没有按下缩放：墨水屏上任何逐帧动画都是残影，点按直接响应。
class HomePressable extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;

  /// 长按动作（可空）。听书页用它在倍速项上做「锁定倍速」。
  final VoidCallback? onLongPress;
  final BorderRadius borderRadius;
  final String? semanticLabel;

  const HomePressable({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    label: semanticLabel,
    button: true,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: borderRadius,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: child,
      ),
    ),
  );
}

/// Fades and lifts a newly arrived child into place.
///
/// The fade costs an [Opacity] layer for as long as it runs, and a sliver
/// disposes the children that leave its cache extent, so a child that is
/// re-mounted by scrolling back up the feed must opt out ([animate] false) or
/// every scroll past the first screenful replays a layer per card.
class HomeEntrance extends StatelessWidget {
  final int index;
  final bool animate;
  final Widget child;

  const HomeEntrance({
    super.key,
    this.index = 0,
    this.animate = true,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (!animate || MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + index.clamp(0, 5) * 45),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: 0.5 + value * 0.5,
        child: Transform.translate(
          offset: Offset(0, 18 * (1 - value)),
          child: child,
        ),
      ),
    );
  }
}
