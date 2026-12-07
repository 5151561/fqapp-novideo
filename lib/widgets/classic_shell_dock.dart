// Restored from fqapp-backup@f329399 (issue #288), RootShell bottom navigation.
// Only presentation is copied; selection and the retained tabs stay in RootShell.
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:material_ui/material_ui.dart';

class ClassicShellDock extends StatefulWidget {
  const ClassicShellDock({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    this.animating = false,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  final bool animating;

  @override
  State<ClassicShellDock> createState() => _ClassicShellDockState();
}

class _ClassicShellDockState extends State<ClassicShellDock> {
  /// 同心圆角规则：dock 外轮廓是 [_dockHeight] 高的全胶囊，选中背景从 dock
  /// 内壁四周内缩 [_innerInset]，圆角取 `外圆角 − 内缩间距`（内层背景高
  /// 56 − 8 = 48 = 2 × 24），两层圆弧圆心同在 dock 中线上、四周间距均匀。
  ///
  /// 高度取 56 而不是更早的 64（issue #478）：图标 20 + 间距 2 + 标签
  /// ≈ 16 共 38dp，减高后内层仍有 48dp，装得下且与档案主题的
  /// `DockLayout.height`（54）基本齐平，两套主题的底部占位不再差 10dp。
  /// 少掉的 8dp 全部还给内容区（[ShelfTokens.contentBottomInset]）。
  /// 两层都画成 [RoundedSuperellipseBorder]（M3 连续曲率 squircle，对齐
  /// PiliPlus 的 FloatingNavigationBar）：普通圆弧在胶囊两端有曲率突变，
  /// 连续曲率的过渡更软，高亮块与外轮廓的弧度看起来是同一套。
  static const _dockHeight = 56.0;
  static const _dockRadius = _dockHeight / 2;
  static const _innerInset = 4.0;
  static const _innerRadius = _dockRadius - _innerInset;

  /// 甩动判定阈值（px/s）：松手速度超过它时，即使位移没过项中心也
  /// 沿甩动方向至少前进一格（对齐 PageView 的 pageSnapping 语义）。
  static const _flingVelocity = 600.0;

  /// 单项理想宽度与 dock 总宽上限：手机上内容区自然宽度就是
  /// 4 × 90 + 8 = 368；平板 / 桌面封顶后居中，不再整行拉伸（对齐
  /// GlassDock 的固定宽度策略）。窄屏自适应收缩。
  static const _itemIdealWidth = 90.0;
  static const _dockMaxWidth = _itemIdealWidth * 4 + _innerInset * 2;

  static const _items = [
    (LucideIcons.house, '首页'),
    (LucideIcons.library_big, '书架'),
    (LucideIcons.circle_user_round, '我的'),
  ];

  /// 拖动中相对选中项中心的像素偏移；null = 未在拖动。用 ValueNotifier
  /// 驱动背景层重绘，拖动不触发整条 dock rebuild。
  final ValueNotifier<double?> _dragDx = ValueNotifier(null);
  double _contentWidth = 0;

  double get _itemWidth => _contentWidth / _items.length;

  /// 背景块当前应处的连续项序号：拖动中跟手，其余时候就是选中项。
  ///
  /// 墨水屏没有归位动画：松手 / 切换都直接落位，动画帧在墨水屏上只会
  /// 留下一串残影。
  double _continuousSelection() {
    final drag = _dragDx.value;
    if (drag != null) return widget.selectedIndex + drag / _itemWidth;
    return widget.selectedIndex.toDouble();
  }

  void _handleDragStart(DragStartDetails details) => _dragDx.value = 0;

  void _handleDragUpdate(DragUpdateDetails details) {
    final current = _dragDx.value;
    if (current == null) return;
    // 背景块不滑出内容区：连续序号 clamp 在 [0, n−1]。
    final min = -widget.selectedIndex * _itemWidth;
    final max = (_items.length - 1 - widget.selectedIndex) * _itemWidth;
    _dragDx.value = (current + details.delta.dx).clamp(min, max);
  }

  void _handleDragEnd(DragEndDetails details) {
    final dx = _dragDx.value;
    if (dx == null) return;
    _dragDx.value = null;
    final velocity = details.velocity.pixelsPerSecond.dx;
    // 目标 = 拖动停下的连续位置就近取整：拖过几项就落几项（跨页拖动）。
    var target = (widget.selectedIndex + dx / _itemWidth).round();
    // 甩动：位移没过项中心时，沿甩动方向至少前进一格。
    if (target == widget.selectedIndex && velocity.abs() >= _flingVelocity) {
      target += velocity > 0 ? 1 : -1;
    }
    target = target.clamp(0, _items.length - 1);
    if (target != widget.selectedIndex) widget.onSelected(target);
  }

  /// 指针被系统取消（来电、系统手势打断等）：复位拖动，高亮回到选中项。
  void _handleDragCancel() => _dragDx.value = null;

  @override
  void dispose() {
    _dragDx.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 纯黑白：白底、黑描边、黑色选中块，没有阴影也没有半透明。
    const surfaceColor = Colors.white;
    const borderColor = Colors.black;
    const indicatorColor = Colors.black;
    final borderRadius = BorderRadius.circular(_dockRadius);
    final navBar = SizedBox(
      key: const ValueKey('classic-navigation-bar'),
      height: _dockHeight,
      child: Padding(
        padding: const EdgeInsets.all(_innerInset),
        child: LayoutBuilder(
          builder: (context, constraints) {
            _contentWidth = constraints.maxWidth;
            final itemWidth = _itemWidth;
            return Stack(
              children: [
                // 全局唯一的浮动高亮块：拖动时 ValueNotifier 逐帧驱动位移，
                // 松手 / 切换时直接落位。
                ValueListenableBuilder<double?>(
                  valueListenable: _dragDx,
                  builder: (context, _, _) {
                    final continuous = _continuousSelection().clamp(
                      0.0,
                      (_items.length - 1).toDouble(),
                    );
                    final center = (continuous + 0.5) * itemWidth;
                    return Positioned(
                      left: center - itemWidth / 2,
                      width: itemWidth,
                      top: 0,
                      bottom: 0,
                      child: RepaintBoundary(
                        child: DecoratedBox(
                          key: const ValueKey('classic-dock-selection'),
                          decoration: ShapeDecoration(
                            color: indicatorColor,
                            shape: RoundedSuperellipseBorder(
                              borderRadius: BorderRadius.circular(_innerRadius),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                Row(
                  children: [
                    for (final (index, item) in _items.indexed)
                      Expanded(
                        child: _ClassicDockDestination(
                          icon: item.$1,
                          label: item.$2,
                          selected: index == widget.selectedIndex,
                          onTap: () => widget.onSelected(index),
                          onHorizontalDragStart: _handleDragStart,
                          onHorizontalDragUpdate: _handleDragUpdate,
                          onHorizontalDragEnd: _handleDragEnd,
                          onHorizontalDragCancel: _handleDragCancel,
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
    // 描边画在 foregroundDecoration 而不是 border：border 会把内层内容挤压
    // 0.8px，破坏 [_innerInset] 的同心间距；foreground 层不参与布局。
    // 形状与选中块同为 squircle，描边跟随连续曲率而不是四角圆弧。
    final bar = Container(
      key: const ValueKey('classic-dock-surface'),
      decoration: ShapeDecoration(
        color: surfaceColor,
        shape: RoundedSuperellipseBorder(borderRadius: borderRadius),
      ),
      foregroundDecoration: ShapeDecoration(
        shape: RoundedSuperellipseBorder(
          borderRadius: borderRadius,
          side: const BorderSide(color: borderColor, width: 1.0),
        ),
      ),
      child: navBar,
    );
    return SafeArea(
      top: false,
      left: false,
      right: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Center(
          // 槽位高度约束有界（Scaffold 底栏给的是 0..屏幕高）：裸 Center 会
          // 撑满高度把 dock 顶到屏幕中央；heightFactor 限定只包住 dock 高度，
          // 水平仍撑满以便封顶后在宽屏上居中。
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _dockMaxWidth),
            child: RepaintBoundary(
              child: ClipRSuperellipse(borderRadius: borderRadius, child: bar),
            ),
          ),
        ),
      ),
    );
  }
}

/// 经典 dock 的单个入口：透明内容（图标 + 文字）承载点击与水平拖动手势；
/// 选中高亮由 dock 级的浮动背景块统一绘制（拖动跟手 / 滑动归位），圆角
/// 走 [_innerRadius] 与 dock 外轮廓同心。
class _ClassicDockDestination extends StatelessWidget {
  const _ClassicDockDestination({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.onHorizontalDragStart,
    required this.onHorizontalDragUpdate,
    required this.onHorizontalDragEnd,
    required this.onHorizontalDragCancel,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final GestureDragStartCallback onHorizontalDragStart;
  final GestureDragUpdateCallback onHorizontalDragUpdate;
  final GestureDragEndCallback onHorizontalDragEnd;
  final GestureDragCancelCallback onHorizontalDragCancel;

  @override
  Widget build(BuildContext context) {
    // 高亮背景包住文字：黑底上的选中文字随图标一起反白。
    final color = selected ? Colors.white : Colors.black;
    return Semantics(
      container: true,
      label: label,
      button: true,
      selected: selected,
      excludeSemantics: true,
      // 无障碍激活动作：手势在子级 GestureDetector 上，不注册语义动作时
      // TalkBack 能读出「按钮/已选择」但双击无法激活，须显式补 onTap。
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // down：位移从按下点起算，背景跟手不丢 slop 内的起始位移。
        dragStartBehavior: DragStartBehavior.down,
        onTap: onTap,
        onHorizontalDragStart: onHorizontalDragStart,
        onHorizontalDragUpdate: onHorizontalDragUpdate,
        onHorizontalDragEnd: onHorizontalDragEnd,
        onHorizontalDragCancel: onHorizontalDragCancel,
        child: Center(
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 图标 22 → 20（issue #478）：胶囊从 64 收到 56 后，内层只剩
                // 48dp，图标缩回 20 才能让内容块（20 + 2 + 16）上下各留 5dp
                // 呼吸，而不是贴着选中背景的 4dp 内缩边。
                Icon(icon, size: 20, color: color),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
