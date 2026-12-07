import 'dart:async';

import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../models/shelf_categories.dart';
import '../../../../models/shelf_view_state.dart';
import '../../../../ui/core/eink/eink_ui.dart';
import '../../../../widgets/bookshelf_card.dart';
import '../../../../widgets/home/home_design.dart';
import '../../../../widgets/shelf/shelf_design.dart';
import '../../../../widgets/tablet_layout.dart';
import '../../../../widgets/wenku/src/app_text.dart';
import '../view_models/shelf_view_model.dart';
import 'library_actions.dart';
import 'library_cached_view.dart';
import 'library_classic_chrome.dart';
import 'library_classic_widgets.dart';

// Keep these in sync with ClassicShellDock's 56dp capsule, 8dp bottom gap,
// and the shared 24dp breathing room. RootShell only uses that dock outside
// Windows, where the standalone desktop shell has no bottom bar.
// The capsule shrank 64 → 56 for issue #478 (narrower top/bottom bars, more
// room for the shelf grid); the clearance shrinks with it so the empty state
// keeps the same breathing room above the dock.
const double _classicRootDockHeight = 56;
const double _classicRootDockBottomGap = 8;
const double _classicRootDockBreathingRoom = 24;

/// Tab body rendering either the cached-books view or the classic shelf/history
/// toolbar + filter status + grid/double/list content.
class LibraryClassicTabBody extends StatelessWidget {
  const LibraryClassicTabBody({
    super.key,
    required this.tab,
    required this.state,
    required this.viewModel,
    required this.actions,
    this.onBrowse,
  });

  final int tab;
  final ShelfState state;
  final ShelfViewModel viewModel;
  final LibraryActions actions;
  final VoidCallback? onBrowse;

  @override
  Widget build(BuildContext context) {
    if (tab == ShelfState.cachedTabIndex) {
      return LibraryCachedView(
        key: const ValueKey('library-cached-view'),
        active: state.activeTab == ShelfState.cachedTabIndex,
        onBrowse: onBrowse,
        emptyBuilder: (_) => ClassicEmptyNotice(
          icon: LucideIcons.book_open,
          title: '暂无已缓存内容',
          message: '去书城发现故事，缓存后可离线阅读',
          actionLabel: '去书城找书',
          actionKey: const Key('cached-browse-button'),
          onAction: onBrowse,
        ),
      );
    }

    final palette = HomePalette.of(context);
    final category = state.categoryForTab(tab);
    final groupLabel = viewModel.groupNameOf(category);
    final bookshelfLayout = BookshelfLayout.values[state.layoutMode.index];
    final hasFilters = state.hasFiltersForTab(tab);

    return Column(
      children: [
        if (!state.editMode && tab != ShelfState.historyTabIndex)
          LibraryClassicToolbar(
            palette: palette,
            tab: tab,
            todayMinutes: state.todayMinutes,
            category: category,
            groupLabel: groupLabel,
            bookshelfLayout: bookshelfLayout,
            kindFilter: state.kindFilter,
            onOpenCategorySheet: () =>
                unawaited(actions.openCategorySheet(context)),
            onLayoutChanged: (layout) =>
                actions.setClassicLayout(context, layout),
            onKindChanged: viewModel.setKindFilter,
          ),
        if (hasFilters)
          LibraryClassicFilterStatus(
            palette: palette,
            category: category,
            groupLabel: groupLabel,
            onClearFilters: () => actions.clearFilters(context),
          ),
        if (tab != ShelfState.historyTabIndex &&
            state.sourceFilter == ShelfSourceFilter.cached)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: ShelfTokens.screenPadding,
            ),
            child: _CacheStatusBanner(state: state),
          ),
        Expanded(
          child: _LibraryClassicContent(
            tab: tab,
            state: state,
            viewModel: viewModel,
            actions: actions,
            onBrowse: onBrowse,
          ),
        ),
      ],
    );
  }
}

/// 离线缓存扫描状态：完成前提示正在检查，失败时说明筛选暂不可用。
class _CacheStatusBanner extends StatelessWidget {
  const _CacheStatusBanner({required this.state});

  final ShelfState state;

  @override
  Widget build(BuildContext context) {
    if (state.cacheScanComplete) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: AppText(
          state.cacheScanFailed ? '离线缓存暂不可用' : '正在检查离线缓存…',
          style: TextStyle(
            fontSize: 12,
            height: 1.4,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _LibraryClassicContent extends StatelessWidget {
  const _LibraryClassicContent({
    required this.tab,
    required this.state,
    required this.viewModel,
    required this.actions,
    this.onBrowse,
  });

  final int tab;
  final ShelfState state;
  final ShelfViewModel viewModel;
  final LibraryActions actions;
  final VoidCallback? onBrowse;

  /// 空态锚点补偿用的动态头部总高：筛选状态栏定高（行内文字已钳制
  /// 1.3 倍内，定高恒成立）；缓存扫描行只在扫描未完成时占高（完成后
  /// 是 SizedBox.shrink），高度随 textScaler 与实际渲染同源计算。
  double _dynamicHeaderHeight(BuildContext context) {
    var height = 0.0;
    if (state.hasFiltersForTab(tab)) height += ShelfTokens.filterStatusHeight;
    if (tab != ShelfState.historyTabIndex &&
        state.sourceFilter == ShelfSourceFilter.cached &&
        !state.cacheScanComplete) {
      height += shelfCacheStatusHeight(context);
    }
    return height;
  }

  /// The classic root shell has a 56dp dock plus an 8dp gap and safe-area inset.
  /// Only Windows uses the standalone desktop tabs without [ShellDock]; other
  /// platforms retain the root dock. Edit mode also has its own bottom bar.
  double _emptyBottomClearance(BuildContext context) {
    if (state.editMode || TabletLayout.activeOf(context)) return 0;
    return _classicRootDockHeight +
        _classicRootDockBottomGap +
        MediaQuery.viewPaddingOf(context).bottom +
        _classicRootDockBreathingRoom;
  }

  Widget _emptyState(BuildContext context) {
    final headerHeight = _dynamicHeaderHeight(context);
    final category = tab == ShelfState.shelfTabIndex
        ? state.categoryForTab(tab)
        : ShelfCategory.all;
    // A selected group is empty only when no shelf entry belongs to it at all.
    // Other active filters must keep the generic "没有符合筛选" copy: the
    // group itself still has books, they are just hidden by source/reading.
    final groupEmpty = viewModel.isGroupEmptyForTab(tab);
    if (tab == ShelfState.shelfTabIndex &&
        state.shelfEntries.isEmpty &&
        !groupEmpty) {
      return ClassicEmptyNotice(
        icon: LucideIcons.book_open,
        title: '书架暂无书籍',
        message: '去书城发现海量故事，随时随地畅读',
        actionLabel: '去书城找书',
        actionKey: const Key('shelf-browse-button'),
        onAction: onBrowse,
        onCachedBooks: actions.openCachedBooks,
        headerHeight: headerHeight,
      );
    }
    final filtered = state.hasFiltersForTab(tab);
    final groupEmptyTitle = groupEmpty
        ? '「${viewModel.groupNameOf(category)}」暂无书籍'
        : null;
    return ClassicEmptyNotice(
      icon: LucideIcons.search_x,
      title:
          groupEmptyTitle ??
          (!filtered
              ? '未找到相关内容'
              : tab == ShelfState.shelfTabIndex
              ? '没有符合筛选的书籍'
              : '没有符合筛选的记录'),
      actionLabel: filtered ? '清除筛选' : null,
      actionKey: const Key('shelf-clear-filters'),
      onAction: () => actions.clearFilters(context),
      headerHeight: headerHeight,
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = viewModel.visibleEntriesForTab(tab);
    if (entries.isEmpty) {
      // Shrink the scroll viewport itself so its clipped content cannot paint
      // behind the root dock. The inner sliver remains scrollable for large
      // text and keeps pull-to-refresh working when filters hide every entry.
      return RefreshIndicator(
        onRefresh: () => viewModel.refreshUpdates(force: true),
        child: Padding(
          padding: EdgeInsets.only(bottom: _emptyBottomClearance(context)),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: _emptyState(context),
              ),
            ],
          ),
        ),
      );
    }
    final layout = BookshelfLayout.values[state.layoutMode.index];
    return _ClassicShelfScrollHost(
      key: ValueKey('classic-shelf-pager-$tab-${layout.name}'),
      barBottomInset: MediaQuery.paddingOf(context).bottom,
      builder: (context, controller) => RefreshIndicator(
        onRefresh: () => viewModel.refreshUpdates(force: true),
        child: switch (layout) {
          BookshelfLayout.grid => _grid(entries, controller),
          BookshelfLayout.doubleColumn => _doubleGrid(entries, controller),
          BookshelfLayout.list => _list(context, entries, controller),
        },
      ),
    );
  }

  Widget _grid(List<ShelfEntry> entries, ScrollController controller) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final columns = TabletLayout.activeOf(context)
              ? ((constraints.maxWidth - ShelfTokens.screenPadding * 2) / 168)
                    .floor()
                    .clamp(ShelfTokens.gridColumns, 8)
              : ShelfTokens.gridColumns;
          return GridView.builder(
            controller: controller,
            physics: const AlwaysScrollableScrollPhysics(),
            key: PageStorageKey('classic-shelf-grid-$tab'),
            padding: EdgeInsets.fromLTRB(
              ShelfTokens.screenPadding,
              ShelfTokens.spaceXS,
              ShelfTokens.screenPadding,
              TabletLayout.activeOf(context)
                  ? MediaQuery.paddingOf(context).bottom + 24
                  : ShelfTokens.contentBottomInset,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: ShelfTokens.gridSpacing,
              mainAxisSpacing: ShelfTokens.gridRunSpacing,
              childAspectRatio: shelfGridChildAspectRatio(
                context,
                availableWidth: constraints.maxWidth,
                columns: columns,
              ),
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              return BookshelfGridCard(
                key: ValueKey('shelf-grid-${entry.selectionKey}'),
                item: entry.item,
                badgeText: entry.badgeText,
                infoText: entry.infoText,
                editing: state.editMode,
                selected: state.selectedIds.contains(entry.selectionKey),
                onTap: () => actions.tap(context, entry),
                onLongPress: () => actions.longPress(entry),
              );
            },
          );
        },
      );

  Widget _doubleGrid(List<ShelfEntry> entries, ScrollController controller) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final columns = TabletLayout.activeOf(context)
              ? ((constraints.maxWidth - ShelfTokens.screenPadding * 2) / 340)
                    .floor()
                    .clamp(2, 4)
              : 2;
          return GridView.builder(
            controller: controller,
            physics: const AlwaysScrollableScrollPhysics(),
            key: PageStorageKey('classic-shelf-double-$tab'),
            padding: EdgeInsets.fromLTRB(
              ShelfTokens.screenPadding,
              ShelfTokens.spaceXS,
              ShelfTokens.screenPadding,
              TabletLayout.activeOf(context)
                  ? MediaQuery.paddingOf(context).bottom + 24
                  : ShelfTokens.contentBottomInset,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: ShelfTokens.gridSpacing,
              mainAxisSpacing: ShelfTokens.gridSpacing,
              childAspectRatio: shelfDoubleChildAspectRatio(
                context,
                availableWidth: constraints.maxWidth,
                columns: columns,
              ),
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              return BookshelfDoubleCard(
                key: ValueKey('shelf-double-${entry.selectionKey}'),
                item: entry.item,
                badgeText: entry.badgeText,
                subtitleText: entry.subtitleText,
                editing: state.editMode,
                selected: state.selectedIds.contains(entry.selectionKey),
                onTap: () => actions.tap(context, entry),
                onLongPress: () => actions.longPress(entry),
              );
            },
          );
        },
      );

  Widget _list(
    BuildContext context,
    List<ShelfEntry> entries,
    ScrollController controller,
  ) {
    final list = ListView.separated(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      key: PageStorageKey('classic-shelf-list-$tab'),
      padding: EdgeInsets.only(
        left: 0,
        right: 0,
        top: ShelfTokens.spaceXS,
        bottom: TabletLayout.activeOf(context)
            ? MediaQuery.paddingOf(context).bottom + 24
            : ShelfTokens.contentBottomInset,
      ),
      itemCount: entries.length,
      separatorBuilder: (context, index) => Divider(
        height: .5,
        thickness: .5,
        color: HomePalette.of(context).line,
      ),
      itemBuilder: (context, index) {
        final entry = entries[index];
        return BookshelfListCard(
          key: ValueKey('shelf-list-${entry.selectionKey}'),
          item: entry.item,
          progressText: entry.readingText,
          metaText: entry.metaText,
          progress: entry.progress,
          editing: state.editMode,
          selected: state.selectedIds.contains(entry.selectionKey),
          onTap: () => actions.tap(context, entry),
          onLongPress: () => actions.longPress(entry),
        );
      },
    );
    if (!TabletLayout.activeOf(context)) return list;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080),
        child: list,
      ),
    );
  }
}

/// Owns a per-tab, per-layout [ScrollController] and attaches a discrete
/// [EinkStepScrollPager] around the classic shelf scroll view.
class _ClassicShelfScrollHost extends StatefulWidget {
  const _ClassicShelfScrollHost({
    super.key,
    required this.barBottomInset,
    required this.builder,
  });

  final double barBottomInset;
  final Widget Function(BuildContext context, ScrollController controller)
  builder;

  @override
  State<_ClassicShelfScrollHost> createState() =>
      _ClassicShelfScrollHostState();
}

class _ClassicShelfScrollHostState extends State<_ClassicShelfScrollHost> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return EinkStepScrollPager(
      controller: _controller,
      barBottomInset: widget.barBottomInset,
      child: widget.builder(context, _controller),
    );
  }
}
