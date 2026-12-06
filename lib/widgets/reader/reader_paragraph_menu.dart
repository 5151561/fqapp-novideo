// Ported from Wenku8_Flutter (revision ebcd7f1):
//   lib/reader_selection.dart -> _selectionAction / the glass selection bar
//
// fqapp keeps its paragraph/range geometry and existing underline actions. The source glass surface exposes local bookmarks and AI feedback;
// narrow viewports scroll the actions without changing the selection anchor.
// Mechanical substitutions: shared Wenku8 controls replace upstream app_ui;
// GlassOverlaySurface is the shared port and uses the reader's Theme.
// Arrow tips are omitted, as in the upstream selection toolbar.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

/// What the reader can do with a long-pressed paragraph.
enum ReaderParagraphAction {
  copy,
  underline,
  removeUnderline,
  bookmark,
  missedChange,

  /// 段评 — shown only for a whole paragraph that actually carries ideas. The
  /// official reader reaches the same panel from the in-text bubble, from a long
  /// press (`长按任意段落即可添加`) and from a swipe; the bubble is the primary
  /// entry here, this one covers paragraphs whose bubble the reader is not
  /// drawing.
  ideas,
}

/// Floating action bar for a long-pressed paragraph or a dragged selection.
///
/// Upstream Wenku8 shows its selection actions in a single glass bar with a
/// leading icon and a label. The fqapp reader keeps the same action set it can
/// actually perform: 复制 / 划线, plus whole-paragraph extras (段评) for a long
/// press.
class ReaderParagraphMenu extends StatelessWidget {
  /// The bar floats 8dp away from the anchor.
  static const _arrowHeight = 8.0;

  static const _margin = 10.0;

  /// Classic bar metrics (官方 wt.xml / selection/m.java, the pre-#291 bar):
  /// 60x48 items with a 24dp icon over a 10sp label, 10dp side padding, 4dp
  /// vertical padding and a 15x8 arrow. The archive bar keeps the Wenku8
  /// 100x44 icon+label item.
  static const _classicItemWidth = 60.0;
  static const _classicItemHeight = 48.0;
  static const _classicIconSize = 24.0;
  static const _classicLabelTopGap = 2.0;
  static const _classicLabelSize = 10.0;
  static const _classicMultiPadding = 10.0;
  static const _classicVerticalPadding = 4.0;
  static const _classicArrowWidth = 15.0;
  static const _classicRadius = 8.0;
  static const _classicBarColor = Color(0xFF303030);
  static const _classicBarColorDark = Color(0xFF1C1C1C);
  static const _classicForeground = Color(0xFFFFFFFF);

  final bool underlined;
  final bool isDark;

  /// True for a whole-paragraph selection (long press) rather than a dragged
  /// character range.
  final bool paragraphScoped;
  final bool showBookmark;
  final bool showAi;

  /// Whole-paragraph 段评 entry; the page sets it only when the pressed
  /// paragraph has ideas to show.
  final bool showIdeas;
  final double? maxWidth;

  /// True when the bar sits below the touched line. Kept because the reader
  /// page's anchor maths decides the flip side; the Wenku8 glass bar has no
  /// arrow tip of its own.
  final bool belowAnchor;

  /// Fired when an item is tapped. The bar is a plain overlay child of the
  /// reader page (the official one is a non-modal PopupWindow), so there is
  /// no route result to pop — the page owns the selection lifecycle.
  final ValueChanged<ReaderParagraphAction> onAction;

  const ReaderParagraphMenu({
    super.key,
    required this.onAction,
    this.underlined = false,
    this.isDark = false,
    this.paragraphScoped = true,
    this.showBookmark = false,
    this.showAi = false,
    this.showIdeas = false,
    this.maxWidth,
    this.belowAnchor = true,
  });

  /// Number of items the bar will render; the caller sizes the anchor with it.
  static int itemCount({
    required bool underlined,
    required bool paragraphScoped,
    bool showBookmark = false,
    bool showAi = false,
    bool showIdeas = false,
  }) {
    return 2 + (showBookmark ? 1 : 0) + (showAi ? 1 : 0) + (showIdeas ? 1 : 0);
  }

  /// Clamped top-left for the bar anchored at [anchor] (window coordinates),
  /// plus which side of the anchor it ended up on.
  ///
  /// [anchor] sits at the selection's last line bottom (plus clearance for
  /// the end caret's dot); [topAnchor] is the selection's first line top.
  /// The flip places the whole bar above [topAnchor], so a tall selection is
  /// never covered by its own bar; without a top anchor the flip falls back to
  /// the anchor point.
  ///
  /// The reader page calls this per build, so the bar never sits on the
  /// system bars or on the reader's own bottom toolbar ([avoidBottom]).
  static (Offset, bool) resolvePosition({
    required Offset anchor,
    Offset? topAnchor,
    required bool paragraphScoped,
    required Size view,
    required EdgeInsets safeArea,
    required bool underlined,
    bool showBookmark = false,
    bool showAi = false,
    bool showIdeas = false,
    double avoidBottom = 0,
    bool classic = false,
  }) {
    const flipClearance = 10.0;
    final count = itemCount(
      underlined: underlined,
      paragraphScoped: paragraphScoped,
      showBookmark: showBookmark,
      showAi: showAi,
      showIdeas: showIdeas,
    );
    final barWidth = (count * _classicItemWidth + _classicMultiPadding * 2)
        .clamp(0.0, (view.width - _margin * 2).clamp(0.0, double.infinity));
    final barHeight =
        _classicVerticalPadding * 2 + _classicItemHeight + _arrowHeight;

    final minLeft = _margin;
    final maxLeft = (view.width - barWidth - _margin).clamp(
      minLeft,
      double.infinity,
    );
    final left = (anchor.dx - barWidth / 2).clamp(minLeft, maxLeft);

    final minTop = safeArea.top + _margin;
    final bottomLimit = view.height - safeArea.bottom - avoidBottom - _margin;
    final maxTop = (bottomLimit - barHeight).clamp(minTop, double.infinity);
    final belowTop = anchor.dy + _arrowHeight;
    final below = belowTop + barHeight <= bottomLimit;
    final flippedTop =
        (topAnchor?.dy ?? anchor.dy) -
        barHeight -
        _arrowHeight -
        (topAnchor == null ? 0 : flipClearance);
    final top = (below ? belowTop : flippedTop).clamp(minTop, maxTop);
    return (Offset(left, top), below);
  }

  @override
  Widget build(BuildContext context) => _buildClassic(context);

  Color get _classicBackground =>
      isDark ? _classicBarColorDark : _classicBarColor;

  /// Total width of the classic action row before clamping to the viewport.
  double _classicItemsWidth(BuildContext context) {
    final count = itemCount(
      underlined: underlined,
      paragraphScoped: paragraphScoped,
      showBookmark: showBookmark,
      showAi: showAi,
      showIdeas: showIdeas,
    );
    final barWidth = count * _classicItemWidth + _classicMultiPadding * 2;
    // The caller anchors the bar against the overlay's local width; the
    // renderer must use that same available width instead of the window, or a
    // narrow overlay overflows what `resolvePosition` already clamped.
    final available =
        maxWidth ?? MediaQuery.sizeOf(context).width - 2 * _margin;
    return math.max(
      0.0,
      math.min(barWidth, available) - _classicMultiPadding * 2,
    );
  }

  /// The pre-#291 bar: flat dark Material block, one arrow tip facing the
  /// paragraph, icon-over-label items. Narrow screens scroll the row instead
  /// of clipping the last action.
  Widget _buildClassic(BuildContext context) => Material(
    key: const ValueKey('reader-selection-classic-bar'),
    color: Colors.transparent,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (belowAnchor)
          _ClassicArrow(pointingUp: true, color: _classicBackground)
        else
          const SizedBox.shrink(),
        Container(
          height: _classicItemHeight + _classicVerticalPadding * 2,
          padding: const EdgeInsets.symmetric(
            horizontal: _classicMultiPadding,
            vertical: _classicVerticalPadding,
          ),
          decoration: BoxDecoration(
            color: _classicBackground,
            borderRadius: BorderRadius.circular(_classicRadius),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: _classicItemsWidth(context)),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showIdeas)
                    _ClassicItem(
                      key: const ValueKey('reader-action-ideas'),
                      icon: LucideIcons.message_square,
                      label: '段评',
                      onTap: () => onAction(ReaderParagraphAction.ideas),
                    ),
                  _ClassicItem(
                    key: const ValueKey('reader-action-copy'),
                    icon: LucideIcons.copy,
                    label: '复制',
                    onTap: () => onAction(ReaderParagraphAction.copy),
                  ),
                  _ClassicItem(
                    key: const ValueKey('reader-action-underline'),
                    icon: underlined
                        ? LucideIcons.eraser
                        : LucideIcons.highlighter,
                    label: underlined
                        ? (paragraphScoped ? '取消划线' : '删除划线')
                        : '划线',
                    onTap: () => onAction(
                      underlined
                          ? ReaderParagraphAction.removeUnderline
                          : ReaderParagraphAction.underline,
                    ),
                  ),
                  if (showBookmark)
                    _ClassicItem(
                      key: const ValueKey('reader-action-bookmark'),
                      icon: LucideIcons.bookmark_plus,
                      label: '书签',
                      onTap: () => onAction(ReaderParagraphAction.bookmark),
                    ),
                  if (showAi)
                    _ClassicItem(
                      key: const ValueKey('reader-action-missed'),
                      icon: LucideIcons.sparkles,
                      label: '漏改了',
                      onTap: () => onAction(ReaderParagraphAction.missedChange),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (!belowAnchor)
          _ClassicArrow(pointingUp: false, color: _classicBackground)
        else
          const SizedBox.shrink(),
      ],
    ),
  );
}

/// The 15x8 tip that ties the classic bar to the touched line (`wr.xml`).
class _ClassicArrow extends StatelessWidget {
  const _ClassicArrow({required this.pointingUp, required this.color});

  final bool pointingUp;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(
      ReaderParagraphMenu._classicArrowWidth,
      ReaderParagraphMenu._arrowHeight,
    ),
    painter: _ClassicArrowPainter(color: color, pointingUp: pointingUp),
  );
}

class _ClassicArrowPainter extends CustomPainter {
  const _ClassicArrowPainter({required this.color, required this.pointingUp});

  final Color color;
  final bool pointingUp;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    if (pointingUp) {
      path
        ..moveTo(size.width / 2, 0)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height);
    } else {
      path
        ..moveTo(0, 0)
        ..lineTo(size.width, 0)
        ..lineTo(size.width / 2, size.height);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ClassicArrowPainter old) =>
      old.color != color || old.pointingUp != pointingUp;
}

/// One icon-over-label item; geometry from `res/layout/wt.xml`.
class _ClassicItem extends StatelessWidget {
  const _ClassicItem({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(8),
    child: SizedBox(
      width: ReaderParagraphMenu._classicItemWidth,
      height: ReaderParagraphMenu._classicItemHeight,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: ReaderParagraphMenu._classicIconSize,
            color: ReaderParagraphMenu._classicForeground,
          ),
          const SizedBox(height: ReaderParagraphMenu._classicLabelTopGap),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: const TextStyle(
                  color: ReaderParagraphMenu._classicForeground,
                  fontSize: ReaderParagraphMenu._classicLabelSize,
                  height: 1.0,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
