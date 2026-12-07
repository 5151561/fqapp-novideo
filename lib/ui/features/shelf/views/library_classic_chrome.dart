import 'package:flutter/foundation.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../models/shelf_categories.dart';
import '../../../../widgets/home/home_design.dart';
import '../../../../widgets/shelf/shelf_design.dart';
import '../../../../widgets/shelf/shelf_kind_filter.dart';
import '../../../../widgets/sliding_tab_indicator.dart';
import 'library_classic_widgets.dart';

/// 经典主题 tab 下划线在两个标签之间滑动所需的时间。
const _classicUnderlineDuration = Duration(milliseconds: 300);

/// Top tab bar with sliding underline and refresh/search/more chrome.
///
/// Owns tab-label measurement so the underline tracks horizontal swipes
/// smoothly without pushing measurement state up into [LibraryPage].
class LibraryClassicTabRow extends StatefulWidget {
  const LibraryClassicTabRow({
    super.key,
    required this.tabTitles,
    required this.activeTab,
    required this.tabProgress,
    required this.bookshelfLayout,
    required this.hasActiveFilters,
    required this.hasRecentEntries,
    required this.hasVisibleEntries,
    required this.palette,
    required this.onSelectTab,
    required this.onRefresh,
    required this.onSearch,
    required this.onMenuAction,
  });

  final List<String> tabTitles;
  final int activeTab;
  final ValueListenable<double> tabProgress;
  final BookshelfLayout bookshelfLayout;
  final bool hasActiveFilters;
  final bool hasRecentEntries;
  final bool hasVisibleEntries;
  final HomePalette palette;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onRefresh;
  final VoidCallback onSearch;
  final ValueChanged<ClassicMenuAction> onMenuAction;

  @override
  State<LibraryClassicTabRow> createState() => _LibraryClassicTabRowState();
}

class _LibraryClassicTabRowState extends State<LibraryClassicTabRow> {
  static const double _indicatorMinWidth = 26;
  static const double _indicatorMaxWidth = 40;

  List<GlobalKey> _tabKeys = const [];
  List<double> _tabCentres = const [];
  List<double> _tabWidths = const [];

  double get _tabGap => widget.tabTitles.length > 3 ? 10 : 20;

  @override
  void initState() {
    super.initState();
    _syncTabKeys();
    _scheduleMeasure();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleMeasure();
  }

  @override
  void didUpdateWidget(covariant LibraryClassicTabRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.tabTitles, widget.tabTitles)) {
      _syncTabKeys();
    }
    _scheduleMeasure();
  }

  void _syncTabKeys() {
    if (_tabKeys.length == widget.tabTitles.length) return;
    _tabKeys = [
      for (var index = 0; index < widget.tabTitles.length; index++) GlobalKey(),
    ];
  }

  double _tabWidth(int index) {
    if (index < 0 || index >= widget.tabTitles.length) return 0;
    final painter = TextPainter(
      text: TextSpan(
        text: widget.tabTitles[index],
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -.3,
        ),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width + 8;
    painter.dispose();
    return width;
  }

  void _scheduleMeasure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _measureTabs();
    });
  }

  void _measureTabs() {
    final widths = <double>[
      for (var index = 0; index < widget.tabTitles.length; index++)
        _tabWidth(index),
    ];
    if (widths.length != widget.tabTitles.length) return;
    final changed = !listEquals(widths, _tabWidths);
    _tabWidths = widths;
    _tabCentres = SlidingTabStrip.centres(widths, gap: _tabGap);
    if (changed && mounted) setState(() {});
  }

  double _indicatorWidth(double position) {
    if (widget.tabTitles.isEmpty) return _indicatorMinWidth;
    final widths = _tabWidths.length == widget.tabTitles.length
        ? _tabWidths
        : <double>[
            for (var index = 0; index < widget.tabTitles.length; index++)
              _tabWidth(index),
          ];
    return SlidingTabStrip.indicatorWidth(
      widths: widths,
      position: position,
      ratio: 0.5,
      min: _indicatorMinWidth,
      max: _indicatorMaxWidth,
    );
  }

  double _floatingPosition(double progress) => SlidingTabStrip.position(
    index: widget.activeTab,
    progress: progress,
    count: widget.tabTitles.length,
  );

  double? _underlineLeftForPosition(double position, double indicatorWidth) {
    if (_tabCentres.isEmpty || widget.tabTitles.length <= 1) return null;
    return SlidingTabStrip.indicatorLeft(
      centres: _tabCentres,
      position: position,
      indicatorWidth: indicatorWidth,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    _scheduleMeasure();
    // 一级 tab 槽位：墨水屏上常驻不收起。
    //
    // 「下滑收起、上滑露出」意味着高度变动 → 全屏重绘，局部刷新的残影代价
    // 比多露一行书封更大，所以这里只保留一个固定高度的槽位。
    return ClipRect(
      key: const Key('classic-tab-row-slot'),
      child: Padding(
        // 页头收缩（issue #478）：上 12 → 6、下 7 → 4。一级 tab 与状态栏、
        // 工具条各自留 6/4 的呼吸，仍看得出层级，但比原来少占 9dp，
        // 这 9dp 直接变成了书封宫格的高度。
        padding: const EdgeInsets.only(
          top: 6,
          bottom: 4,
          left: ShelfTokens.screenPadding,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              // The normal-size geometry is the old row; large accessibility text
              // can scroll the tabs without pushing search/more off screen.
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Stack(
                  children: [
                    Row(
                      key: const Key('library-tabs'),
                      children: [
                        for (
                          var index = 0;
                          index < widget.tabTitles.length;
                          index++
                        ) ...[
                          if (index > 0) SizedBox(width: _tabGap),
                          ClassicTabButton(
                            key: _tabKeys[index],
                            label: widget.tabTitles[index],
                            selected: widget.activeTab == index,
                            palette: palette,
                            width: _tabWidth(index),
                            onTap: () => widget.onSelectTab(index),
                          ),
                        ],
                      ],
                    ),
                    // The underline is drawn once for the row, so it slides
                    // between the tabs while a finger is down. It listens to
                    // the swipe progress, so it follows the finger frame by
                    // frame.
                    ValueListenableBuilder<double>(
                      valueListenable: widget.tabProgress,
                      builder: (context, progress, _) {
                        final position = _floatingPosition(progress);
                        final indicatorWidth = _indicatorWidth(position);
                        final left = _underlineLeftForPosition(
                          position,
                          indicatorWidth,
                        );
                        if (left == null) return const SizedBox.shrink();
                        // While a finger is down the underline tracks the
                        // content exactly; an implicit animation here would lag
                        // behind the gesture and then visibly catch up at the
                        // end.
                        return AnimatedPositioned(
                          key: const Key('classic-tab-underline'),
                          left: left,
                          bottom: 0,
                          width: indicatorWidth,
                          height: 3,
                          duration: progress == 0
                              ? _classicUnderlineDuration
                              : Duration.zero,
                          curve: Curves.easeOutCubic,
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.black,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              key: const Key('library-refresh-button'),
              tooltip: '刷新书架',
              onPressed: widget.onRefresh,
              style: IconButton.styleFrom(
                foregroundColor: palette.ink,
                padding: const EdgeInsets.all(6),
                minimumSize: const Size(44, 48),
              ),
              icon: const Icon(LucideIcons.refresh_cw, size: 19),
            ),
            IconButton(
              key: const Key('library-search-button'),
              tooltip: '搜索',
              onPressed: widget.onSearch,
              style: IconButton.styleFrom(
                foregroundColor: palette.ink,
                padding: const EdgeInsets.all(6),
                minimumSize: const Size(44, 48),
              ),
              icon: const Icon(LucideIcons.search, size: 21),
            ),
            PopupMenuButton<ClassicMenuAction>(
              key: const Key('library-more-button'),
              tooltip: '更多',
              color: palette.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: palette.line, width: .6),
              ),
              elevation: 4,
              onSelected: widget.onMenuAction,
              itemBuilder: (context) => [
                for (final action in ClassicMenuAction.values)
                  if (action != ClassicMenuAction.filter ||
                      widget.activeTab != 1)
                    PopupMenuItem(
                      key: Key('library-menu-${action.name}'),
                      value: action,
                      enabled: action.layout != null
                          ? action.layout != widget.bookshelfLayout
                          : action == ClassicMenuAction.clearHistory
                          ? widget.hasRecentEntries
                          : action == ClassicMenuAction.clearFilters
                          ? widget.hasActiveFilters
                          : action == ClassicMenuAction.edit
                          ? widget.hasVisibleEntries
                          : true,
                      child: Row(
                        children: [
                          Icon(action.icon, size: 16, color: palette.ink),
                          const SizedBox(width: 10),
                          Text(
                            action.label,
                            style: TextStyle(fontSize: 14, color: palette.ink),
                          ),
                        ],
                      ),
                    ),
              ],
              child: Padding(
                padding: const EdgeInsets.only(right: ShelfTokens.spaceS),
                // 44×48 matches the M3 IconButtons next to it; with the
                // end-aligned row this keeps all glyph centers on the same
                // baseline.
                child: SizedBox(
                  width: 44,
                  height: 48,
                  child: Center(
                    child: Icon(
                      LucideIcons.ellipsis,
                      size: 22,
                      color: palette.ink,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 手机使用紧凑工具栏，宽屏保持原有分段版式开关。
class LibraryClassicToolbar extends StatelessWidget {
  const LibraryClassicToolbar({
    super.key,
    required this.palette,
    required this.tab,
    required this.todayMinutes,
    required this.category,
    required this.groupLabel,
    required this.bookshelfLayout,
    required this.kindFilter,
    required this.onOpenCategorySheet,
    required this.onLayoutChanged,
    required this.onKindChanged,
  });

  final HomePalette palette;
  final int tab;
  final int todayMinutes;
  final String category;
  final String groupLabel;
  final BookshelfLayout bookshelfLayout;
  final String? kindFilter;
  final VoidCallback onOpenCategorySheet;
  final ValueChanged<BookshelfLayout> onLayoutChanged;
  final ValueChanged<String?> onKindChanged;

  @override
  Widget build(BuildContext context) => Padding(
    // 上下留白 4/8 → 2/6（issue #478）：tab 行已经提供了分隔，工具条
    // 只需要不贴边的余量。
    padding: const EdgeInsets.fromLTRB(
      ShelfTokens.screenPadding,
      2,
      ShelfTokens.screenPadding,
      6,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 480;
            if (MediaQuery.sizeOf(context).width < 600) {
              return _compactToolbar();
            }
            final stacked =
                !wide || MediaQuery.textScalerOf(context).scale(1) > 1.4;
            final shelfFilters = Row(
              children: [
                _todayPill(),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _groupChip(),
                  ),
                ),
              ],
            );
            final layouts = ClassicLayoutSegments(
              current: bookshelfLayout,
              palette: palette,
              onChanged: onLayoutChanged,
            );
            if (!stacked) {
              return Row(
                children: [
                  Expanded(child: shelfFilters),
                  const SizedBox(width: 8),
                  layouts,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(alignment: Alignment.centerLeft, child: _todayPill()),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Flexible(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _groupChip(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    layouts,
                  ],
                ),
              ],
            );
          },
        ),
        if (tab == 0) ...[
          const SizedBox(height: 2),
          ShelfKindFilter(selected: kindFilter, onChanged: onKindChanged),
        ],
      ],
    ),
  );

  /// 窄屏或大字号时让整块控件换行，保留每个入口的触控宽度。
  Widget _compactToolbar() => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    runSpacing: ShelfTokens.spaceXS,
    children: [
      _groupChip(showChevron: true),
      Text(
        '今日已读$todayMinutes分钟',
        style: TextStyle(
          fontSize: ShelfTokens.subtitle,
          fontWeight: FontWeight.w400,
          color: palette.muted,
        ),
      ),
      ClassicLayoutPicker(
        current: bookshelfLayout,
        palette: palette,
        onChanged: onLayoutChanged,
      ),
    ],
  );

  Widget _todayPill() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(ShelfTokens.radiusChip),
      border: Border.all(color: Colors.black),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          LucideIcons.clock,
          size: ShelfTokens.iconInline,
          color: palette.muted,
        ),
        const SizedBox(width: 5),
        Text(
          '今日已读$todayMinutes分钟',
          style: TextStyle(
            fontSize: ShelfTokens.subtitle,
            fontWeight: FontWeight.w500,
            color: palette.ink,
          ),
        ),
      ],
    ),
  );

  /// 分组胶囊的宽度上限：长分组名只省略，不把工具栏推出去换行。
  Widget _groupChip({bool showChevron = false}) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 148),
    child: ClassicGroupChip(
      key: const Key('shelf-group-chip'),
      label: groupLabel,
      active: category != ShelfCategory.all,
      palette: palette,
      showChevron: showChevron,
      onTap: onOpenCategorySheet,
    ),
  );
}

/// Active filter status bar above the classic shelf list/grid.
class LibraryClassicFilterStatus extends StatelessWidget {
  const LibraryClassicFilterStatus({
    super.key,
    required this.palette,
    required this.category,
    required this.groupLabel,
    required this.onClearFilters,
  });

  final HomePalette palette;
  final String category;
  final String groupLabel;
  final Future<void> Function() onClearFilters;

  @override
  Widget build(BuildContext context) => SizedBox(
    // 定高等于 M3 TextButton 默认 40：与 [ShelfTokens.filterStatusHeight]
    // 互为约定，空态锚点按它补偿。
    height: ShelfTokens.filterStatusHeight,
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ShelfTokens.screenPadding,
      ),
      // 辅助功能大字号（iOS 可达 ~3x）下 TextButton 标签固有高度
      // （14 × 3 × 1.43 ≈ 60）会超过 40 定高向行外溢出；钳制 1.3 倍
      // （≈26 < 40）保住定高契约，与 dock 入口的钳制做法一致。
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Row(
          key: const Key('classic-shelf-active-filters'),
          children: [
            Icon(Icons.filter_list, size: 13, color: palette.muted),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                '已筛选${category == ShelfCategory.all ? '' : ' · $groupLabel'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: ShelfTokens.subtitle,
                  color: palette.muted,
                ),
              ),
            ),
            TextButton(
              key: const Key('classic-shelf-clear-filters'),
              onPressed: onClearFilters,
              child: const Text('清除筛选'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Top selection bar displayed during batch edit mode.
class LibraryClassicEditBar extends StatelessWidget {
  const LibraryClassicEditBar({
    super.key,
    required this.palette,
    required this.selectedCount,
    required this.onToggleSelectAll,
    required this.onExitEdit,
  });

  final HomePalette palette;
  final int selectedCount;
  final VoidCallback onToggleSelectAll;
  final VoidCallback onExitEdit;

  @override
  Widget build(BuildContext context) => Container(
    height: ShelfTokens.editBarHeight,
    padding: const EdgeInsets.symmetric(horizontal: ShelfTokens.spaceS),
    decoration: BoxDecoration(
      color: palette.canvas,
      border: Border(bottom: BorderSide(color: palette.line, width: .5)),
    ),
    child: Row(
      children: [
        TextButton(
          key: const Key('shelf-select-all'),
          onPressed: onToggleSelectAll,
          style: TextButton.styleFrom(foregroundColor: palette.ink),
          child: const Text(
            '全选',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          child: Center(
            child: Text(
              '已选择 $selectedCount 本',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: palette.ink,
              ),
            ),
          ),
        ),
        TextButton(
          key: const Key('shelf-edit-done'),
          onPressed: onExitEdit,
          style: TextButton.styleFrom(foregroundColor: Colors.black),
          child: const Text(
            '完成',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

/// Bottom action bar displayed during batch edit mode.
class LibraryClassicEditBottomBar extends StatelessWidget {
  const LibraryClassicEditBottomBar({
    super.key,
    required this.palette,
    required this.isHistoryTab,
    required this.enabled,
    required this.onMoveToCategory,
    required this.onRemoveFromShelf,
    required this.onDeleteHistory,
  });

  final HomePalette palette;
  final bool isHistoryTab;
  final bool enabled;
  final VoidCallback onMoveToCategory;
  final VoidCallback onRemoveFromShelf;
  final VoidCallback onDeleteHistory;

  @override
  Widget build(BuildContext context) {
    final removing = !isHistoryTab;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border(top: BorderSide(color: palette.line, width: .6)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ShelfTokens.spaceL,
            vertical: ShelfTokens.spaceXS,
          ),
          child: Wrap(
            children: [
              ClassicBottomAction(
                key: const Key('shelf-move-category-action'),
                icon: LucideIcons.folder,
                label: '移至分类',
                color: palette.ink,
                onTap: enabled ? onMoveToCategory : null,
              ),
              ClassicBottomAction(
                key: Key(
                  removing ? 'shelf-remove-action' : 'history-delete-action',
                ),
                icon: removing ? LucideIcons.bookmark_x : LucideIcons.trash,
                label: removing ? '移出书架' : '删除',
                color: Colors.black,
                onTap: !enabled
                    ? null
                    : removing
                    ? onRemoveFromShelf
                    : onDeleteHistory,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
