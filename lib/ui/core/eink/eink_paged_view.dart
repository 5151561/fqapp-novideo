import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:material_ui/material_ui.dart';

/// Builder signature for discrete E-Ink paged collections.
///
/// [index] is the item's 0-based index in the full `items` list.
typedef EinkPagedItemBuilder<T> =
    Widget Function(BuildContext context, T item, int index);

/// Crisp high-contrast pure B&W bottom control bar for discrete E-Ink paging.
///
/// Renders a `#FFFFFF` surface with a `1.0dp` solid black top border, large
/// 44dp+ tap targets for `上一页` / `下一页`, a `第 X / Y 页` indicator, and an
/// optional [trailing] action (e.g. manual `全刷` or `刷新`).
///
/// Enabled buttons use solid black fill with white ink; disabled buttons use a
/// hollow black-bordered white style (no grey wash).
class EinkPagerBar extends StatelessWidget {
  const EinkPagerBar({
    super.key,
    required this.currentPage,
    required this.totalPages,
    this.onPrevious,
    this.onNext,
    this.canPrevious,
    this.canNext,
    this.trailing,
    this.previousLabel = '上一页',
    this.nextLabel = '下一页',
    this.prevButtonKey = const ValueKey('eink-pager-prev'),
    this.nextButtonKey = const ValueKey('eink-pager-next'),
    this.indicatorKey = const ValueKey('eink-pager-indicator'),
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    this.bottomInset = 0,
  });

  /// 1-based current page number.
  final int currentPage;

  /// Total number of pages (`>= 1`).
  final int totalPages;

  /// Called when the user taps `上一页`. Pass `null` to disable.
  final VoidCallback? onPrevious;

  /// Called when the user taps `下一页`. Pass `null` to disable.
  final VoidCallback? onNext;

  /// Optional override for whether the previous button is enabled.
  /// Defaults to `currentPage > 1`.
  final bool? canPrevious;

  /// Optional override for whether the next button is enabled.
  /// Defaults to `currentPage < totalPages`.
  final bool? canNext;

  /// Optional extra action rendered on the trailing edge (e.g. `全刷` or `刷新`).
  final Widget? trailing;

  final String previousLabel;
  final String nextLabel;
  final Key? prevButtonKey;
  final Key? nextButtonKey;
  final Key? indicatorKey;
  final EdgeInsetsGeometry padding;

  /// Extra bottom clearance (e.g. above a floating root shell dock).
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final safeTotal = math.max(1, totalPages);
    final safePage = currentPage.clamp(1, safeTotal);
    final prevEnabled = onPrevious != null && (canPrevious ?? safePage > 1);
    final nextEnabled = onNext != null && (canNext ?? safePage < safeTotal);

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Colors.black, width: 1.0)),
      ),
      padding: EdgeInsets.only(bottom: bottomInset),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.35,
        child: Padding(
          padding: padding,
          child: Row(
            children: [
              _EinkPagerButton(
                key: prevButtonKey,
                label: previousLabel,
                icon: LucideIcons.chevron_left,
                iconLeading: true,
                onPressed: prevEnabled ? onPrevious : null,
              ),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      '第 $safePage / $safeTotal 页',
                      key: indicatorKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.black,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
              _EinkPagerButton(
                key: nextButtonKey,
                label: nextLabel,
                icon: LucideIcons.chevron_right,
                iconLeading: false,
                onPressed: nextEnabled ? onNext : null,
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EinkPagerButton extends StatelessWidget {
  const _EinkPagerButton({
    super.key,
    required this.label,
    required this.icon,
    required this.iconLeading,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool iconLeading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final background = enabled ? Colors.black : Colors.white;
    final foreground = enabled ? Colors.white : Colors.black;

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          constraints: const BoxConstraints(minWidth: 76, minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.black, width: 1.0),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (iconLeading) ...[
                Icon(icon, size: 16, color: foreground),
                const SizedBox(width: 2),
              ],
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  color: foreground,
                  fontSize: 13,
                  fontWeight: enabled ? FontWeight.w600 : FontWeight.w400,
                  height: 1.1,
                ),
              ),
              if (!iconLeading) ...[
                const SizedBox(width: 2),
                Icon(icon, size: 16, color: foreground),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Discrete page-by-page list view for E-Ink displays.
///
/// Slices [items] by [pageSize] (or computes items-per-page dynamically from
/// available [LayoutBuilder] height divided by [itemExtent]) and swaps pages
/// instantaneously with zero scroll animation. Displays [EinkPagerBar]
/// whenever `totalPages > 1` (or [alwaysShowBar] is `true`).
class EinkPagedListView<T> extends StatefulWidget {
  const EinkPagedListView({
    super.key,
    required this.items,
    required this.itemBuilder,
    this.pageSize,
    this.itemExtent,
    this.separatorBuilder,
    this.padding = EdgeInsets.zero,
    this.emptyBuilder,
    this.initialPage = 0,
    this.onPageChanged,
    this.alwaysShowBar = false,
    this.barTrailing,
    this.barBottomInset = 0,
    this.estimatedBarHeight = 57.0,
    this.prevButtonKey = const ValueKey('eink-pager-prev'),
    this.nextButtonKey = const ValueKey('eink-pager-next'),
    this.indicatorKey = const ValueKey('eink-pager-indicator'),
  }) : assert(
         pageSize == null || pageSize > 0,
         'pageSize must be greater than 0',
       ),
       assert(
         itemExtent == null || itemExtent > 0,
         'itemExtent must be greater than 0',
       );

  static const int _fallbackPageSize = 10;

  final List<T> items;
  final EinkPagedItemBuilder<T> itemBuilder;

  /// Fixed items per page. When null, computed from [itemExtent] and height.
  final int? pageSize;

  /// Height of one item used to auto-compute [pageSize] from viewport height.
  final double? itemExtent;

  final IndexedWidgetBuilder? separatorBuilder;
  final EdgeInsetsGeometry padding;
  final WidgetBuilder? emptyBuilder;

  /// 0-based initial page index.
  final int initialPage;

  /// Called with the new 0-based page index on page switch.
  final ValueChanged<int>? onPageChanged;

  final bool alwaysShowBar;
  final Widget? barTrailing;
  final double barBottomInset;
  final double estimatedBarHeight;
  final Key? prevButtonKey;
  final Key? nextButtonKey;
  final Key? indicatorKey;

  @override
  State<EinkPagedListView<T>> createState() => _EinkPagedListViewState<T>();
}

class _EinkPagedListViewState<T> extends State<EinkPagedListView<T>> {
  late int _pageIndex = math.max(0, widget.initialPage);

  int _resolvePageSize(BoxConstraints constraints) {
    if (widget.pageSize != null) return widget.pageSize!;
    final extent = widget.itemExtent;
    if (extent == null || !constraints.maxHeight.isFinite) {
      return EinkPagedListView._fallbackPageSize;
    }
    final resolvedPadding = widget.padding.resolve(Directionality.of(context));
    final fullHeight = math.max(
      0.0,
      constraints.maxHeight - resolvedPadding.vertical,
    );
    final fitWithoutBar = math.max(1, (fullHeight / extent).floor());
    if (!widget.alwaysShowBar && widget.items.length <= fitWithoutBar) {
      return fitWithoutBar;
    }
    final withBarHeight = math.max(
      0.0,
      fullHeight - widget.estimatedBarHeight - widget.barBottomInset,
    );
    return math.max(1, (withBarHeight / extent).floor());
  }

  void _goToPage(int target, int totalPages) {
    final clamped = target.clamp(0, math.max(0, totalPages - 1)).toInt();
    if (clamped == _pageIndex) return;
    setState(() => _pageIndex = clamped);
    widget.onPageChanged?.call(clamped);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) {
      final empty = widget.emptyBuilder?.call(context) ?? const SizedBox.shrink();
      if (!widget.alwaysShowBar) return empty;
      return Column(
        children: [
          Expanded(child: empty),
          EinkPagerBar(
            currentPage: 1,
            totalPages: 1,
            trailing: widget.barTrailing,
            bottomInset: widget.barBottomInset,
            prevButtonKey: widget.prevButtonKey,
            nextButtonKey: widget.nextButtonKey,
            indicatorKey: widget.indicatorKey,
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final perPage = _resolvePageSize(constraints);
        final totalPages = math.max(1, (widget.items.length / perPage).ceil());
        final currentIndex = _pageIndex.clamp(0, totalPages - 1);
        final start = currentIndex * perPage;
        final end = math.min(start + perPage, widget.items.length);
        final count = end - start;
        final showBar = totalPages > 1 || widget.alwaysShowBar;

        final Widget list;
        if (widget.separatorBuilder != null) {
          list = ListView.separated(
            key: ValueKey('eink-paged-list-page-$currentIndex'),
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            padding: widget.padding,
            itemCount: count,
            separatorBuilder: (context, localIndex) =>
                widget.separatorBuilder!(context, start + localIndex),
            itemBuilder: (context, localIndex) {
              final globalIndex = start + localIndex;
              return widget.itemBuilder(
                context,
                widget.items[globalIndex],
                globalIndex,
              );
            },
          );
        } else {
          list = ListView.builder(
            key: ValueKey('eink-paged-list-page-$currentIndex'),
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            padding: widget.padding,
            itemExtent: widget.itemExtent,
            itemCount: count,
            itemBuilder: (context, localIndex) {
              final globalIndex = start + localIndex;
              return widget.itemBuilder(
                context,
                widget.items[globalIndex],
                globalIndex,
              );
            },
          );
        }

        return Column(
          children: [
            Expanded(child: list),
            if (showBar)
              EinkPagerBar(
                currentPage: currentIndex + 1,
                totalPages: totalPages,
                onPrevious: currentIndex > 0
                    ? () => _goToPage(currentIndex - 1, totalPages)
                    : null,
                onNext: currentIndex < totalPages - 1
                    ? () => _goToPage(currentIndex + 1, totalPages)
                    : null,
                trailing: widget.barTrailing,
                bottomInset: widget.barBottomInset,
                prevButtonKey: widget.prevButtonKey,
                nextButtonKey: widget.nextButtonKey,
                indicatorKey: widget.indicatorKey,
              ),
          ],
        );
      },
    );
  }
}

/// Discrete page-by-page grid view for E-Ink displays.
///
/// Slices [items] into discrete pages using [pageSize], or calculates
/// `rows * crossAxisCount` from available [LayoutBuilder] dimensions and
/// [mainAxisExtent] / [childAspectRatio]. Swaps pages instantaneously with zero
/// scroll animation and displays [EinkPagerBar] whenever `totalPages > 1`.
class EinkPagedGridView<T> extends StatefulWidget {
  const EinkPagedGridView({
    super.key,
    required this.items,
    required this.itemBuilder,
    this.crossAxisCount = 3,
    this.pageSize,
    this.mainAxisExtent,
    this.childAspectRatio = 0.72,
    this.crossAxisSpacing = 12.0,
    this.mainAxisSpacing = 12.0,
    this.padding = EdgeInsets.zero,
    this.emptyBuilder,
    this.initialPage = 0,
    this.onPageChanged,
    this.alwaysShowBar = false,
    this.barTrailing,
    this.barBottomInset = 0,
    this.estimatedBarHeight = 57.0,
    this.prevButtonKey = const ValueKey('eink-pager-prev'),
    this.nextButtonKey = const ValueKey('eink-pager-next'),
    this.indicatorKey = const ValueKey('eink-pager-indicator'),
  }) : assert(crossAxisCount > 0, 'crossAxisCount must be greater than 0'),
       assert(
         pageSize == null || pageSize > 0,
         'pageSize must be greater than 0',
       ),
       assert(
         mainAxisExtent == null || mainAxisExtent > 0,
         'mainAxisExtent must be greater than 0',
       ),
       assert(
         childAspectRatio > 0,
         'childAspectRatio must be greater than 0',
       );

  final List<T> items;
  final EinkPagedItemBuilder<T> itemBuilder;
  final int crossAxisCount;
  final int? pageSize;
  final double? mainAxisExtent;
  final double childAspectRatio;
  final double crossAxisSpacing;
  final double mainAxisSpacing;
  final EdgeInsetsGeometry padding;
  final WidgetBuilder? emptyBuilder;

  /// 0-based initial page index.
  final int initialPage;

  /// Called with the new 0-based page index on page switch.
  final ValueChanged<int>? onPageChanged;

  final bool alwaysShowBar;
  final Widget? barTrailing;
  final double barBottomInset;
  final double estimatedBarHeight;
  final Key? prevButtonKey;
  final Key? nextButtonKey;
  final Key? indicatorKey;

  @override
  State<EinkPagedGridView<T>> createState() => _EinkPagedGridViewState<T>();
}

class _EinkPagedGridViewState<T> extends State<EinkPagedGridView<T>> {
  late int _pageIndex = math.max(0, widget.initialPage);

  int _resolvePageSize(BoxConstraints constraints) {
    if (widget.pageSize != null) return widget.pageSize!;
    if (!constraints.maxHeight.isFinite || !constraints.maxWidth.isFinite) {
      return widget.crossAxisCount * 3;
    }
    final resolvedPadding = widget.padding.resolve(Directionality.of(context));
    final usableWidth = math.max(
      1.0,
      constraints.maxWidth -
          resolvedPadding.horizontal -
          widget.crossAxisSpacing * (widget.crossAxisCount - 1),
    );
    final cellWidth = usableWidth / widget.crossAxisCount;
    final rowHeight = widget.mainAxisExtent ?? (cellWidth / widget.childAspectRatio);
    final stride = rowHeight + widget.mainAxisSpacing;

    final fullHeight = math.max(
      0.0,
      constraints.maxHeight - resolvedPadding.vertical,
    );
    final rowsWithoutBar = math.max(
      1,
      ((fullHeight + widget.mainAxisSpacing) / stride).floor(),
    );
    final fitWithoutBar = rowsWithoutBar * widget.crossAxisCount;
    if (!widget.alwaysShowBar && widget.items.length <= fitWithoutBar) {
      return fitWithoutBar;
    }
    final withBarHeight = math.max(
      0.0,
      fullHeight - widget.estimatedBarHeight - widget.barBottomInset,
    );
    final rowsWithBar = math.max(
      1,
      ((withBarHeight + widget.mainAxisSpacing) / stride).floor(),
    );
    return rowsWithBar * widget.crossAxisCount;
  }

  void _goToPage(int target, int totalPages) {
    final clamped = target.clamp(0, math.max(0, totalPages - 1)).toInt();
    if (clamped == _pageIndex) return;
    setState(() => _pageIndex = clamped);
    widget.onPageChanged?.call(clamped);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) {
      final empty = widget.emptyBuilder?.call(context) ?? const SizedBox.shrink();
      if (!widget.alwaysShowBar) return empty;
      return Column(
        children: [
          Expanded(child: empty),
          EinkPagerBar(
            currentPage: 1,
            totalPages: 1,
            trailing: widget.barTrailing,
            bottomInset: widget.barBottomInset,
            prevButtonKey: widget.prevButtonKey,
            nextButtonKey: widget.nextButtonKey,
            indicatorKey: widget.indicatorKey,
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final perPage = _resolvePageSize(constraints);
        final totalPages = math.max(1, (widget.items.length / perPage).ceil());
        final currentIndex = _pageIndex.clamp(0, totalPages - 1);
        final start = currentIndex * perPage;
        final end = math.min(start + perPage, widget.items.length);
        final count = end - start;
        final showBar = totalPages > 1 || widget.alwaysShowBar;

        final grid = GridView.builder(
          key: ValueKey('eink-paged-grid-page-$currentIndex'),
          primary: false,
          physics: const NeverScrollableScrollPhysics(),
          padding: widget.padding,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: widget.crossAxisCount,
            crossAxisSpacing: widget.crossAxisSpacing,
            mainAxisSpacing: widget.mainAxisSpacing,
            childAspectRatio: widget.childAspectRatio,
            mainAxisExtent: widget.mainAxisExtent,
          ),
          itemCount: count,
          itemBuilder: (context, localIndex) {
            final globalIndex = start + localIndex;
            return widget.itemBuilder(
              context,
              widget.items[globalIndex],
              globalIndex,
            );
          },
        );

        return Column(
          children: [
            Expanded(child: grid),
            if (showBar)
              EinkPagerBar(
                currentPage: currentIndex + 1,
                totalPages: totalPages,
                onPrevious: currentIndex > 0
                    ? () => _goToPage(currentIndex - 1, totalPages)
                    : null,
                onNext: currentIndex < totalPages - 1
                    ? () => _goToPage(currentIndex + 1, totalPages)
                    : null,
                trailing: widget.barTrailing,
                bottomInset: widget.barBottomInset,
                prevButtonKey: widget.prevButtonKey,
                nextButtonKey: widget.nextButtonKey,
                indicatorKey: widget.indicatorKey,
              ),
          ],
        );
      },
    );
  }
}

/// Wraps any existing scrollable [child] that owns [controller] and attaches a
/// compact [EinkPagerBar] whenever the content overflows (`maxScrollExtent > 0`
/// or [alwaysShowBar] is `true`).
///
/// Stepping jumps discretely by `viewportDimension * stepFraction` (default
/// `0.85`) via [ScrollController.jumpTo] with zero animation frames, keeping
/// `第 X / Y 页` synchronized across manual scrolls, programmatic jumps, and
/// viewport resizes.
class EinkStepScrollPager extends StatefulWidget {
  const EinkStepScrollPager({
    super.key,
    required this.controller,
    required this.child,
    this.stepFraction = 0.85,
    this.axis = Axis.vertical,
    this.alwaysShowBar = false,
    this.trailing,
    this.previousLabel = '上一页',
    this.nextLabel = '下一页',
    this.prevButtonKey = const ValueKey('eink-pager-prev'),
    this.nextButtonKey = const ValueKey('eink-pager-next'),
    this.indicatorKey = const ValueKey('eink-pager-indicator'),
    this.barPadding = const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    this.barBottomInset = 0,
    this.minHeightForBar = 120,
  }) : assert(
         stepFraction > 0 && stepFraction <= 1.0,
         'stepFraction must be in (0, 1]',
       );

  final ScrollController controller;
  final Widget child;

  /// Fraction of `viewportDimension` jumped per page tap (default `0.85`).
  final double stepFraction;

  /// Scroll axis to observe (default [Axis.vertical]).
  final Axis axis;

  final bool alwaysShowBar;
  final Widget? trailing;
  final String previousLabel;
  final String nextLabel;
  final Key? prevButtonKey;
  final Key? nextButtonKey;
  final Key? indicatorKey;
  final EdgeInsetsGeometry barPadding;

  /// Extra bottom clearance (e.g. above a floating bottom dock).
  final double barBottomInset;

  /// Suppresses the pager bar when available height is too small (e.g. IME).
  final double minHeightForBar;

  @override
  State<EinkStepScrollPager> createState() => _EinkStepScrollPagerState();
}

class _EinkStepScrollPagerState extends State<EinkStepScrollPager> {
  bool _hasOverflow = false;
  int _currentPage = 1;
  int _totalPages = 1;
  bool _canPrev = false;
  bool _canNext = false;
  bool _syncScheduled = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    _scheduleSync();
  }

  @override
  void didUpdateWidget(covariant EinkStepScrollPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
    _scheduleSync();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  ({
    bool hasOverflow,
    int currentPage,
    int totalPages,
    bool canPrev,
    bool canNext,
  })
  _compute(ScrollMetrics metrics) {
    final minExtent = metrics.minScrollExtent;
    final maxExtent = metrics.maxScrollExtent;
    final viewport = metrics.viewportDimension;
    final span = maxExtent - minExtent;
    if (!metrics.hasContentDimensions ||
        !metrics.hasViewportDimension ||
        span <= 0.5 ||
        viewport <= 0) {
      return (
        hasOverflow: false,
        currentPage: 1,
        totalPages: 1,
        canPrev: false,
        canNext: false,
      );
    }
    final step = math.max(1.0, viewport * widget.stepFraction);
    final totalPages = math.max(2, (span / step).ceil() + 1);
    final offset = (metrics.pixels - minExtent).clamp(0.0, span);
    final int currentPage;
    if (offset <= 0.5) {
      currentPage = 1;
    } else if (offset >= span - 0.5) {
      currentPage = totalPages;
    } else {
      currentPage = ((offset / step - 1e-6).ceil() + 1).clamp(1, totalPages);
    }
    return (
      hasOverflow: true,
      currentPage: currentPage,
      totalPages: totalPages,
      canPrev: offset > 0.5,
      canNext: offset < span - 0.5,
    );
  }

  void _applyMetrics(ScrollMetrics metrics) {
    final next = _compute(metrics);
    if (next.hasOverflow == _hasOverflow &&
        next.currentPage == _currentPage &&
        next.totalPages == _totalPages &&
        next.canPrev == _canPrev &&
        next.canNext == _canNext) {
      return;
    }
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      _scheduleSync();
      return;
    }
    if (!mounted) return;
    setState(() {
      _hasOverflow = next.hasOverflow;
      _currentPage = next.currentPage;
      _totalPages = next.totalPages;
      _canPrev = next.canPrev;
      _canNext = next.canNext;
    });
  }

  void _syncFromController() {
    if (!mounted ||
        !widget.controller.hasClients ||
        widget.controller.positions.length != 1) {
      return;
    }
    final position = widget.controller.position;
    if (!position.hasContentDimensions || !position.hasViewportDimension) {
      return;
    }
    _applyMetrics(position);
  }

  void _scheduleSync() {
    if (_syncScheduled) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      _syncFromController();
    });
  }

  void _onControllerChanged() {
    _syncFromController();
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.depth == 0 && notification.metrics.axis == widget.axis) {
      _applyMetrics(notification.metrics);
    }
    return false;
  }

  bool _onMetricsNotification(ScrollMetricsNotification notification) {
    if (notification.depth == 0 && notification.metrics.axis == widget.axis) {
      _applyMetrics(notification.metrics);
    }
    return false;
  }

  void _stepBy(int direction) {
    if (!widget.controller.hasClients ||
        widget.controller.positions.length != 1) {
      return;
    }
    final position = widget.controller.position;
    if (!position.hasContentDimensions || !position.hasViewportDimension) {
      return;
    }
    final step = math.max(1.0, position.viewportDimension * widget.stepFraction);
    final target = (position.pixels + direction * step).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < 0.01) return;
    widget.controller.jumpTo(target);
    _syncFromController();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final hasRoomForBar =
            !constraints.maxHeight.isFinite ||
            constraints.maxHeight >= widget.minHeightForBar;
        final showBar = hasRoomForBar && (_hasOverflow || widget.alwaysShowBar);
        return Column(
          children: [
            Expanded(
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: _onMetricsNotification,
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onScrollNotification,
                  child: widget.child,
                ),
              ),
            ),
            if (showBar)
              EinkPagerBar(
                currentPage: _currentPage,
                totalPages: _totalPages,
                canPrevious: _canPrev,
                canNext: _canNext,
                onPrevious: _canPrev ? () => _stepBy(-1) : null,
                onNext: _canNext ? () => _stepBy(1) : null,
                trailing: widget.trailing,
                previousLabel: widget.previousLabel,
                nextLabel: widget.nextLabel,
                prevButtonKey: widget.prevButtonKey,
                nextButtonKey: widget.nextButtonKey,
                indicatorKey: widget.indicatorKey,
                padding: widget.barPadding,
                bottomInset: widget.barBottomInset,
              ),
          ],
        );
      },
    );
  }
}
