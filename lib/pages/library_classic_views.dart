part of 'library_page.dart';

// Keep these in sync with ClassicShellDock's 56dp capsule, 8dp bottom gap,
// and the shared 24dp breathing room. RootShell only uses that dock outside
// Windows, where the standalone desktop shell has no bottom bar.
// The capsule shrank 64 → 56 for issue #478 (narrower top/bottom bars, more
// room for the shelf grid); the clearance shrinks with it so the empty state
// keeps the same breathing room above the dock.
const double _classicRootDockHeight = 56;
const double _classicRootDockBottomGap = 8;
const double _classicRootDockBreathingRoom = 24;

/// Old three-layout presentation, sharing the current page's entries, actions
/// and edit state. No archive mode/density/3D preference participates here.
mixin _LibraryClassicViews on _LibraryClassicChrome {
  /// 一级 tab 槽位：墨水屏上常驻不收起。
  ///
  /// 「下滑收起、上滑露出」意味着高度变动 → 全屏重绘，局部刷新的残影代价
  /// 比多露一行书封更大，所以这里只保留一个固定高度的槽位。
  Widget _classicTabRowSlot(HomePalette palette) => ClipRect(
    key: const Key('classic-tab-row-slot'),
    // The sliding underline needs the measured tab centres, which only exist
    // after the layout.
    child: Builder(
      builder: (context) {
        _scheduleClassicMeasure();
        return _classicTabRow(palette);
      },
    ),
  );

  Widget _classicPage(BuildContext context) {
    final palette = HomePalette.of(context);
    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (_editing)
              _classicEditBar(palette)
            else
              _classicTabRowSlot(palette),
            Expanded(
              child: TabSwipeArea.pages(
                index: _tab,
                count: _tabTitles.length,
                onSelect: _selectTab,
                onProgress: (value) {
                  if (_tabProgress.value != value) {
                    _tabProgress.value = value;
                  }
                },
                enabled: !_editing,
                pageBuilder: (context, target) =>
                    _classicTabBody(context, target),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _editing ? _classicEditBottomBar(palette) : null,
    );
  }

  /// 工具栏与内容作为同一张邻页滑动，切历史时不再改变滑动视口高度。
  Widget _classicTabBody(BuildContext context, int tab) {
    if (tab == _cachedTabIndex) return _cachedView();
    final palette = HomePalette.of(context);
    return Column(
      children: [
        if (!_editing && tab != 1) _classicToolbar(palette, tab),
        if (_classicHasFiltersForTab(tab)) _classicFilterStatus(palette, tab),
        if (tab != 1 && _shelfState.sourceFilter == ShelfSourceFilter.cached)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: ShelfTokens.screenPadding,
            ),
            child: _cacheStatus(),
          ),
        Expanded(child: _classicContent(context, tab)),
      ],
    );
  }

  /// 离线缓存扫描状态：完成前提示正在检查，失败时说明筛选暂不可用。
  Widget _cacheStatus() {
    if (_shelfState.cacheScanComplete) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: AppText(
          _shelfState.cacheScanFailed ? '离线缓存暂不可用' : '正在检查离线缓存…',
          style: TextStyle(
            fontSize: 12,
            height: 1.4,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _classicContent(BuildContext context, int tab) {
    final entries = _visibleEntriesForTab(tab);
    if (entries.isEmpty) {
      // Shrink the scroll viewport itself so its clipped content cannot paint
      // behind the root dock. The inner sliver remains scrollable for large
      // text and keeps pull-to-refresh working when filters hide every entry.
      return RefreshIndicator(
        onRefresh: () => _viewModel.refreshUpdates(force: true),
        child: Padding(
          padding: EdgeInsets.only(bottom: _classicEmptyBottomClearance),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: _classicEmptyState(tab),
              ),
            ],
          ),
        ),
      );
    }
    // All three old-style tabs share this independent three-layout choice.
    // The archive's fixed history list and four-mode setting are untouched.
    final layout = _bookshelfLayout;
    return _ClassicShelfScrollHost(
      key: ValueKey('classic-shelf-pager-$tab-${layout.name}'),
      barBottomInset: MediaQuery.paddingOf(context).bottom,
      builder: (context, controller) => RefreshIndicator(
        onRefresh: () => _viewModel.refreshUpdates(force: true),
        child: switch (layout) {
          BookshelfLayout.grid => _classicGrid(entries, tab, controller),
          BookshelfLayout.doubleColumn => _classicDoubleGrid(
            entries,
            tab,
            controller,
          ),
          BookshelfLayout.list => _classicList(entries, tab, controller),
        },
      ),
    );
  }

  /// 空态锚点补偿用的动态头部总高：筛选状态栏定高（行内文字已钳制
  /// 1.3 倍内，定高恒成立）；缓存扫描行只在扫描未完成时占高（完成后
  /// 是 SizedBox.shrink），高度随 textScaler 与实际渲染同源计算。
  double _classicDynamicHeaderHeight(int tab) {
    var height = 0.0;
    if (_classicHasFiltersForTab(tab)) height += ShelfTokens.filterStatusHeight;
    if (tab != 1 &&
        _shelfState.sourceFilter == ShelfSourceFilter.cached &&
        !_shelfState.cacheScanComplete) {
      height += shelfCacheStatusHeight(context);
    }
    return height;
  }

  Widget _classicEmptyState(int tab) {
    final headerHeight = _classicDynamicHeaderHeight(tab);
    final category = tab == 0 ? _categoryForTab(tab) : ShelfCategory.all;
    // A selected group is empty only when no shelf entry belongs to it at all.
    // Other active filters must keep the generic "没有符合筛选" copy: the
    // group itself still has books, they are just hidden by source/reading.
    final groupEmpty = _viewModel.isGroupEmptyForTab(tab);
    if (tab == 0 && _shelfState.shelfEntries.isEmpty && !groupEmpty) {
      return _ClassicEmptyNotice(
        icon: LucideIcons.book_open,
        title: '书架暂无书籍',
        message: '去书城发现海量故事，随时随地畅读',
        actionLabel: '去书城找书',
        actionKey: const Key('shelf-browse-button'),
        onAction: widget.onBrowse,
        onCachedBooks: _openCachedBooks,
        headerHeight: headerHeight,
      );
    }
    final filtered = _classicHasFiltersForTab(tab);
    final groupEmptyTitle = groupEmpty
        ? '「${_viewModel.groupNameOf(category)}」暂无书籍'
        : null;
    return _ClassicEmptyNotice(
      icon: LucideIcons.search_x,
      title:
          groupEmptyTitle ??
          (!filtered
              ? '未找到相关内容'
              : tab == 0
              ? '没有符合筛选的书籍'
              : '没有符合筛选的记录'),
      actionLabel: filtered ? '清除筛选' : null,
      actionKey: const Key('shelf-clear-filters'),
      onAction: _clearFilters,
      headerHeight: headerHeight,
    );
  }

  /// The classic root shell has a 56dp dock plus an 8dp gap and safe-area inset.
  /// Only Windows uses the standalone desktop tabs without [ShellDock]; other
  /// platforms retain the root dock. Edit mode also has its own bottom bar.
  double get _classicEmptyBottomClearance {
    if (_editing || TabletLayout.activeOf(context)) return 0;
    return _classicRootDockHeight +
        _classicRootDockBottomGap +
        MediaQuery.viewPaddingOf(context).bottom +
        _classicRootDockBreathingRoom;
  }

  Widget _classicGrid(
    List<ShelfEntry> entries,
    int tab,
    ScrollController controller,
  ) => LayoutBuilder(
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
            editing: _editing,
            selected: _selected.contains(entry.selectionKey),
            onTap: () => _tap(entry),
            onLongPress: () => _longPress(entry),
          );
        },
      );
    },
  );

  Widget _classicDoubleGrid(
    List<ShelfEntry> entries,
    int tab,
    ScrollController controller,
  ) => LayoutBuilder(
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
            editing: _editing,
            selected: _selected.contains(entry.selectionKey),
            onTap: () => _tap(entry),
            onLongPress: () => _longPress(entry),
          );
        },
      );
    },
  );

  Widget _classicList(
    List<ShelfEntry> entries,
    int tab,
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
          editing: _editing,
          selected: _selected.contains(entry.selectionKey),
          onTap: () => _tap(entry),
          onLongPress: () => _longPress(entry),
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
