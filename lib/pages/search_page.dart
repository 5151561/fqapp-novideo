import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/providers.dart';
import '../data/repositories/catalog_repository.dart';
import '../data/repositories/preferences_repository.dart';
import '../models/media_item.dart';
import '../models/search_discovery.dart';
import '../services/search_filters.dart';
import '../services/search_history_store.dart';
import '../ui/core/eink/eink_loading.dart';
import '../ui/core/eink/eink_paged_view.dart';
import '../ui/features/search/view_models/search_view_model.dart';
import '../widgets/home/home_design.dart';
import '../widgets/home/home_hero.dart';
import '../widgets/home/home_media_card.dart';
import '../widgets/home/home_shelf.dart';
import '../widgets/search/classic_search_content_toolbar.dart';
import '../widgets/search/classic_search_discovery.dart';
import '../widgets/search/classic_search_result_row.dart';
import '../widgets/search/classic_search_scope_bar.dart';
import '../widgets/tablet_layout.dart';
import 'detail_page.dart';
import 'search_shuqi.dart';

export '../ui/features/search/view_models/search_view_model.dart'
    show
        HotSearchLoader,
        SearchCategory,
        SearchFeedSnapshot,
        SearchPageLoader,
        SearchSource,
        SearchState,
        SearchSuggestLoader,
        SearchViewModel;

/// Search route wrapper preserving instant E-Ink transitions.
class SearchRoute<T> extends PageRouteBuilder<T> {
  SearchRoute({
    required WidgetBuilder builder,
    super.settings,
    this.classic = false,
    Duration? classicTransitionDuration,
    Duration? classicReverseTransitionDuration,
  }) : super(
         transitionDuration: Duration.zero,
         reverseTransitionDuration: Duration.zero,
         pageBuilder: (context, _, _) => builder(context),
       );

  static SearchRoute<T> open<T>(
    BuildContext context, {
    required WidgetBuilder builder,
    RouteSettings? settings,
  }) {
    return SearchRoute<T>(
      builder: builder,
      settings: settings,
      classic: true,
    );
  }

  /// Resolved at push time; an open route never switches geometry mid-flight.
  final bool classic;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;

  @override
  DelegatedTransitionBuilder? get delegatedTransition => null;
}

class SearchPage extends StatefulWidget {
  final String? initialQuery;

  /// 分类入口带进来的分类词(如「都市」)。设置后结果按作品的分类标签过滤,
  /// 而不是把分类词当关键词只匹配书名。
  final String? initialTag;
  final SearchPageLoader? searchLoader;
  final Future<MediaItem?> Function(String id)? idSearchLoader;
  final SearchHistoryRepository? historyStore;

  /// 打开时选中的分类页签。分区入口把语境带进来；缺省是「综合」。
  final SearchCategory initialCategory;

  /// Optional discovery sources. Leaving them null fetches from the backend
  /// unless another loader was injected, which marks the caller as offline.
  final SearchSuggestLoader? suggestLoader;
  final HotSearchLoader? hotSearchLoader;

  /// 书旗搜索。留空走后端；注入后视为离线，与 [searchLoader] 同一约定。
  final ShuqiSearchLoader? shuqiSearchLoader;

  /// Optional pre-built ViewModel for tests or custom DI scopes.
  final SearchViewModel? viewModel;

  const SearchPage({
    super.key,
    this.initialQuery,
    this.initialTag,
    this.searchLoader,
    this.idSearchLoader,
    this.historyStore,
    this.suggestLoader,
    this.hotSearchLoader,
    this.shuqiSearchLoader,
    this.initialCategory = SearchCategory.general,
    this.viewModel,
  });

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  static const _paginationThreshold = 480.0;

  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scrollController = ScrollController(
    keepScrollOffset: false,
  );
  final FocusNode _searchFocus = FocusNode(debugLabel: 'search-input');
  final Map<String, GlobalKey> _resultKeys = <String, GlobalKey>{};

  late final SearchViewModel _viewModel;
  late final bool _ownsViewModel;

  int _lastPaginationCheckGeneration = 0;
  _SearchResultAnchor? _pendingResultAnchor;
  int _anchorRestoreAttempts = 0;
  int _anchorRestoreGeneration = 0;

  SearchState get _state => _viewModel.state;

  ProviderContainer? _maybeContainer() {
    try {
      return ProviderScope.containerOf(context, listen: false);
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    final provided = widget.viewModel;
    if (provided != null) {
      _viewModel = provided;
      _ownsViewModel = false;
    } else {
      final container = _maybeContainer();
      final catalog =
          container?.read(catalogRepositoryProvider) ?? ApiCatalogRepository();
      final preferences =
          container?.read(preferencesRepositoryProvider) ??
          SharedPreferencesRepository();
      _viewModel = SearchViewModel(
        catalogRepository: catalog,
        preferencesRepository: preferences,
        initialCategory: widget.initialCategory,
        searchLoader: widget.searchLoader,
        idSearchLoader: widget.idSearchLoader,
        historyStore: widget.historyStore,
        suggestLoader: widget.suggestLoader,
        hotSearchLoader: widget.hotSearchLoader,
        shuqiSearchLoader: widget.shuqiSearchLoader,
      );
      _ownsViewModel = true;
    }
    _viewModel.addListener(_onViewModelChanged);
    _scrollController.addListener(_onScroll);

    final tag = widget.initialTag?.trim() ?? '';
    final query = widget.initialQuery?.trim() ?? '';
    final initial = query.isNotEmpty ? query : tag;
    if (initial.isNotEmpty) {
      _ctrl.text = initial;
    } else if (_ownsViewModel) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _searchFocus.hasFocus) return;
        _searchFocus.requestFocus();
      });
    }
    if (_ownsViewModel) {
      _viewModel.initialize(
        initialQuery: widget.initialQuery,
        initialTag: widget.initialTag,
      );
    }
  }

  void _onViewModelChanged() {
    final generation = _state.paginationCheckGeneration;
    if (generation != _lastPaginationCheckGeneration) {
      _lastPaginationCheckGeneration = generation;
      _scheduleLoadMoreIfNeeded(
        _state.selectedTabIndex,
        _state.requestGeneration,
      );
    }
  }

  void _selectMinimumScore(double value) {
    unawaited(
      _viewModel.selectMinimumScore(value).then((saved) {
        if (!saved && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('评分筛选未保存，本次选择仍有效')),
          );
        }
      }),
    );
  }

  void _toggleLayout() {
    final anchor = _captureResultAnchor();
    final saveFuture = _viewModel.toggleLayout();
    if (anchor != null) {
      _pendingResultAnchor = anchor;
      _anchorRestoreAttempts = 0;
      _scheduleResultAnchorRestore();
    }
    unawaited(
      saveFuture.then((saved) {
        if (!saved && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('视图设置未保存，本次选择仍有效')),
          );
        }
      }),
    );
  }

  void _clearLoadedFilters() {
    unawaited(
      _viewModel.clearLoadedFilters().then((saved) {
        if (!saved && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('评分筛选未保存，本次选择仍有效')),
          );
        }
      }),
    );
  }

  GlobalKey _resultKey(MediaItem item) => _resultKeys.putIfAbsent(
    _state.resultIdentity(item),
    () => GlobalKey(debugLabel: 'search-result-${item.kind}-${item.id}'),
  );

  RenderBox? _resultBox(MediaItem item) {
    final object = _resultKeys[_state.resultIdentity(item)]?.currentContext
        ?.findRenderObject();
    return object is RenderBox && object.hasSize ? object : null;
  }

  RenderBox? _viewportOf(RenderBox box) {
    final viewport = RenderAbstractViewport.of(box);
    return viewport is RenderBox ? viewport as RenderBox : null;
  }

  double _visibleResultTop(RenderBox viewport) => 0;

  _SearchResultAnchor? _captureResultAnchor() {
    if (!_scrollController.hasClients) return null;
    final items = _state.visibleResults;
    if (items.isEmpty) return null;
    final viewportHeight = _scrollController.position.viewportDimension;
    for (var index = 0; index < items.length; index++) {
      final box = _resultBox(items[index]);
      if (box == null) continue;
      final viewport = _viewportOf(box);
      if (viewport == null) continue;
      final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      final visibleTop = _visibleResultTop(viewport);
      if (top + box.size.height <= visibleTop || top >= viewportHeight) {
        continue;
      }
      return _SearchResultAnchor(
        identity: _state.resultIdentity(items[index]),
        distanceAboveVisibleTop: visibleTop - top,
      );
    }
    return null;
  }

  void _scheduleResultAnchorRestore() {
    if (_pendingResultAnchor == null) return;
    final generation = ++_anchorRestoreGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreResultAnchor(generation);
    });
  }

  RenderBox? _resultViewport(List<MediaItem> items) {
    for (final item in items) {
      final box = _resultBox(item);
      if (box == null) continue;
      final viewport = _viewportOf(box);
      if (viewport != null) return viewport;
    }
    return null;
  }

  double _clampScrollOffset(double value) {
    final position = _scrollController.position;
    return value.clamp(position.minScrollExtent, position.maxScrollExtent);
  }

  void _restoreResultAnchor(int generation) {
    if (!mounted || generation != _anchorRestoreGeneration) return;
    final anchor = _pendingResultAnchor;
    if (anchor == null || !_scrollController.hasClients) return;
    final items = _state.visibleResults;
    final index = items.indexWhere(
      (item) => _state.resultIdentity(item) == anchor.identity,
    );
    if (index < 0) {
      _pendingResultAnchor = null;
      return;
    }
    final viewport = _resultViewport(items);
    if (viewport == null) return;
    final desiredTop =
        _visibleResultTop(viewport) - anchor.distanceAboveVisibleTop;
    final box = _resultBox(items[index]);
    if (box != null) {
      final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      final target = _clampScrollOffset(
        _scrollController.offset + top - desiredTop,
      );
      if ((target - _scrollController.offset).abs() > .5) {
        _scrollController.jumpTo(target);
      }
      _pendingResultAnchor = null;
      return;
    }
    final estimate = _estimateScrollOffsetForIndex(
      items,
      index,
      desiredTop,
      viewport,
    );
    if (estimate != null) {
      final target = _clampScrollOffset(estimate);
      if ((target - _scrollController.offset).abs() > .5) {
        _scrollController.jumpTo(target);
      }
    }
    if (++_anchorRestoreAttempts >= 8) {
      _pendingResultAnchor = null;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreResultAnchor(generation);
    });
  }

  double? _estimateScrollOffsetForIndex(
    List<MediaItem> items,
    int targetIndex,
    double desiredTop,
    RenderBox viewport,
  ) {
    int? firstIndex;
    int? lastIndex;
    double? firstTop;
    double? lastTop;
    for (var index = 0; index < items.length; index++) {
      final box = _resultBox(items[index]);
      if (box == null) continue;
      final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      firstIndex ??= index;
      lastIndex = index;
      firstTop ??= top;
      lastTop = top;
    }
    if (firstIndex == null ||
        lastIndex == null ||
        firstTop == null ||
        lastTop == null) {
      return null;
    }
    final offset = _scrollController.offset;
    final firstContentTop = offset + firstTop;
    var perIndex = lastIndex == firstIndex
        ? 0.0
        : ((offset + lastTop) - firstContentTop) / (lastIndex - firstIndex);
    if (!(perIndex > 0)) {
      final box = _resultBox(items[firstIndex]);
      perIndex = math.max(1, (box?.size.height ?? 1) / 2);
    }
    return firstContentTop + (targetIndex - firstIndex) * perIndex - desiredTop;
  }

  Future<void> _search(String rawQuery, {bool asKeyword = false}) async {
    final query = normalizeSearchQuery(rawQuery);
    if (query.isEmpty) return;
    if (_ctrl.text != query) {
      _ctrl.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await _viewModel.search(query, asKeyword: asKeyword);
  }

  Future<void> _confirmClearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空搜索历史'),
        content: const Text('确定清空全部搜索记录吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _viewModel.clearHistory();
  }

  void _clearSearchInput() {
    _ctrl.clear();
    _viewModel.showHistory();
  }

  void _onScroll() {
    if (_state.idQuery != null) return;
    final feed = _state.activeFeed;
    if (!_scrollController.hasClients ||
        !feed.initialized ||
        feed.error != null) {
      return;
    }
    if (_scrollController.position.extentAfter < _paginationThreshold) {
      unawaited(_viewModel.loadMore());
    }
  }

  void _scheduleLoadMoreIfNeeded(int index, int generation) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          index == _state.selectedTabIndex &&
          generation == _state.requestGeneration) {
        _onScroll();
      }
    });
  }

  @override
  void dispose() {
    _viewModel.removeListener(_onViewModelChanged);
    if (_ownsViewModel) {
      _viewModel.dispose();
    }
    _scrollController.dispose();
    _searchFocus.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) => _classicPage(context, _state),
    );
  }

  static const _statusLabels = <int, String>{
    -1: '状态不限',
    0: '已完结',
    1: '连载中',
    4: '已停更',
  };

  static const _wordLabels = <int, String>{
    0: '字数不限',
    1: '30 万字以下',
    2: '30–100 万字',
    3: '100–300 万字',
    4: '300 万字以上',
  };

  Widget _filterBar(BuildContext context, SearchFilters filters) => Padding(
    padding: const EdgeInsets.only(top: 2, bottom: 4),
    child: Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (filters.tag != null && filters.tag!.isNotEmpty)
          _filterPill(
            context,
            '分类:${filters.tag}',
            active: true,
            icon: CupertinoIcons.xmark,
            onTap: () =>
                _viewModel.setFilters(filters.copyWith(clearTag: true)),
          ),
        _filterMenu(
          context,
          _statusLabels[filters.status] ?? _statusLabels[-1]!,
          active: filters.status >= 0,
          values: _statusLabels,
          current: filters.status,
          onSelected: (value) =>
              _viewModel.setFilters(filters.copyWith(status: value)),
        ),
        _filterMenu(
          context,
          _wordLabels[filters.wordCount] ?? _wordLabels[0]!,
          active: filters.wordCount > 0,
          values: _wordLabels,
          current: filters.wordCount,
          onSelected: (value) =>
              _viewModel.setFilters(filters.copyWith(wordCount: value)),
        ),
        if (filters.status >= 0 || filters.wordCount > 0)
          _filterPill(
            context,
            '清除筛选',
            active: false,
            icon: CupertinoIcons.arrow_counterclockwise,
            onTap: () => _viewModel.setFilters(SearchFilters(tag: filters.tag)),
          ),
      ],
    ),
  );

  Widget _filterPill(
    BuildContext context,
    String label, {
    required bool active,
    IconData? icon,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? scheme.primary.withValues(alpha: 0.16)
              : scheme.onSurface.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
            if (icon != null) ...[
              const SizedBox(width: 4),
              Icon(
                icon,
                size: 12,
                color: active ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _filterMenu(
    BuildContext context,
    String label, {
    required bool active,
    required Map<int, String> values,
    required int current,
    required ValueChanged<int> onSelected,
  }) => _filterPill(
    context,
    label,
    active: active,
    icon: CupertinoIcons.chevron_down,
    onTap: () async {
      final picked = await showModalBottomSheet<int>(
        context: context,
        showDragHandle: true,
        sheetAnimationStyle: AnimationStyle.noAnimation,
        builder: (sheetContext) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in values.entries)
                  InkWell(
                    onTap: () => Navigator.of(sheetContext).pop(entry.key),
                    child: SizedBox(
                      height: 48,
                      child: Row(
                        children: [
                          const SizedBox(width: 22),
                          Expanded(
                            child: Text(
                              entry.value,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: entry.key == current
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: entry.key == current
                                    ? Theme.of(sheetContext).colorScheme.primary
                                    : Theme.of(
                                        sheetContext,
                                      ).colorScheme.onSurface,
                              ),
                            ),
                          ),
                          if (entry.key == current)
                            Padding(
                              padding: const EdgeInsets.only(right: 18),
                              child: Icon(
                                CupertinoIcons.checkmark_alt,
                                size: 18,
                                color: Theme.of(
                                  sheetContext,
                                ).colorScheme.primary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      if (!mounted || picked == null || picked == current) return;
      onSelected(picked);
    },
  );

  Widget _classicPage(BuildContext context, SearchState state) {
    final palette = HomePalette.of(context);
    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(
        titleSpacing: 0,
        toolbarHeight:
            HomeHero.searchBarHeight +
            HomeHero.searchBarVerticalInsets.vertical,
        backgroundColor: palette.canvas,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Padding(
          padding: HomeHero.searchBarVerticalInsets,
          child: _classicSearchField(palette, state),
        ),
      ),
      body: Column(
        children: [
          ClassicSearchScopeBar(
            categories: [
              for (final category in state.searchTabs) category.title,
            ],
            selectedIndex: state.selectedTabIndex,
            shuqi: state.isShuqi,
            onSelectCategory: _viewModel.selectTab,
            onSelectSource: _viewModel.selectShuqiSource,
          ),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: TabletLayout.activeOf(context) ? 1180 : 840,
                ),
                child: _classicContent(context, state),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _classicSearchField(HomePalette palette, SearchState state) =>
      Container(
        key: const ValueKey('expanded-search-bar'),
        height: HomeHero.searchBarHeight,
        margin: const EdgeInsets.only(right: homeGutter),
        decoration: BoxDecoration(
          color: palette.searchBar,
          borderRadius: BorderRadius.circular(HomeHero.searchBarRadius),
        ),
        child: TextField(
          key: const Key('search-input'),
          controller: _ctrl,
          focusNode: _searchFocus,
          textInputAction: TextInputAction.search,
          textAlignVertical: TextAlignVertical.center,
          style: TextStyle(fontSize: 14, color: palette.ink),
          decoration: InputDecoration(
            isDense: true,
            hintText: state.isShuqi ? '搜索书旗书名或作者' : '搜索名称或作品 ID',
            hintStyle: TextStyle(fontSize: 13.5, color: palette.muted),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            suffixIconConstraints: const BoxConstraints(
              minWidth: HomeHero.searchBarHeight,
              maxHeight: HomeHero.searchBarHeight,
            ),
            suffixIcon: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _ctrl,
              builder: (context, value, _) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (value.text.isNotEmpty)
                    IconButton(
                      tooltip: '清空',
                      icon: Icon(LucideIcons.x, size: 16, color: palette.muted),
                      onPressed: _clearSearchInput,
                    ),
                  IconButton(
                    tooltip: '搜索',
                    icon: const Icon(
                      LucideIcons.search,
                      size: 17,
                      color: HomePalette.accent,
                    ),
                    onPressed: () => _search(_ctrl.text),
                  ),
                ],
              ),
            ),
          ),
          onChanged: _viewModel.onDraftChanged,
          onSubmitted: _search,
        ),
      );

  Widget _classicContent(BuildContext context, SearchState state) {
    if (state.showSuggestions) {
      return ClassicSearchSuggestionList(
        suggestions: state.suggestions,
        onSelect: _search,
      );
    }
    if (state.isRefining) {
      return _classicDiscoveryView(context, state, showToolbar: false);
    }
    if (state.query.isEmpty) {
      return _classicDiscoveryView(context, state, showToolbar: true);
    }
    return _classicResultsView(context, state);
  }

  Widget _classicToolbar(BuildContext context, SearchState state) =>
      ClassicSearchContentToolbar(
        shuqi: state.isShuqi,
        scoreEnabled: state.idQuery == null,
        minimumScore: state.minimumScore,
        onMinimumScore: _selectMinimumScore,
        listView: state.listView,
        onToggleLayout: _toggleLayout,
        showRatingHint: state.filtersEnabled && state.minimumScore > 0,
        filters: state.filtersEnabled
            ? _filterBar(context, state.filters)
            : null,
      );

  Widget _classicIdHint(BuildContext context) => ClassicSearchIdLookupHint(
    onKeywordSearch: () => _search(_ctrl.text, asKeyword: true),
  );

  Widget _classicDiscoveryView(
    BuildContext context,
    SearchState state, {
    required bool showToolbar,
  }) => ClassicSearchDiscoveryView(
    leading: showToolbar ? _classicToolbar(context, state) : null,
    hot: state.isShuqi ? HotSearch.empty : state.hotSearch,
    history: state.history,
    historyLoading: state.historyLoading,
    filter: normalizeSearchQuery(_ctrl.text).toLowerCase(),
    onSearch: _search,
    onClearHistory: _confirmClearHistory,
    onRemoveHistory: _viewModel.removeHistory,
  );

  Widget _classicResultsView(BuildContext context, SearchState state) {
    final feed = state.activeFeed;
    if (state.isSearching) {
      return _classicResultsShell(
        context,
        state,
        const Center(child: EinkLoadingIndicator()),
      );
    }
    if (!feed.initialized && feed.error != null) {
      return _classicResultsShell(
        context,
        state,
        Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  feed.error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                _classicPaginationFooter(context, feed),
              ],
            ),
          ),
        ),
      );
    }
    final items = state.filteredResults;
    if (items.isEmpty) {
      final secondaryActive = state.filtersEnabled && state.filters.isActive;
      final ratingActive = state.filtersEnabled && state.minimumScore > 0;
      return _classicResultsShell(
        context,
        state,
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(state.emptyMessage()),
              if (secondaryActive || ratingActive)
                TextButton(
                  onPressed: _clearLoadedFilters,
                  child: Text(secondaryActive ? '清除筛选' : '清除评分筛选'),
                ),
              if (feed.hasMore || feed.loading || feed.error != null)
                _classicPaginationFooter(context, feed),
            ],
          ),
        ),
      );
    }
    return _classicResultItems(context, state, feed, items);
  }

  Widget _classicResultsShell(
    BuildContext context,
    SearchState state,
    Widget body,
  ) => Column(
    children: [
      _classicToolbar(context, state),
      if (state.idQuery != null) _classicIdHint(context),
      Expanded(child: body),
    ],
  );

  Widget _classicResultItems(
    BuildContext context,
    SearchState state,
    SearchFeedSnapshot feed,
    List<MediaItem> items,
  ) {
    final storageKey = PageStorageKey((
      'search-results',
      state.requestGeneration,
      state.selectedTabIndex,
      state.isShuqi,
      state.minimumScore,
      state.listView,
    ));
    return EinkStepScrollPager(
      controller: _scrollController,
      barBottomInset: MediaQuery.paddingOf(context).bottom,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth - homeGutter * 2;
          return CustomScrollView(
            key: storageKey,
            controller: _scrollController,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(child: _classicToolbar(context, state)),
              if (state.idQuery != null)
                SliverToBoxAdapter(child: _classicIdHint(context)),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  homeGutter,
                  12,
                  homeGutter,
                  0,
                ),
                sliver: state.listView
                    ? SliverList.builder(
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final item = items[index];
                          return KeyedSubtree(
                            key: _resultKey(item),
                            child: ClassicSearchResultRow(
                              key: ValueKey(('search-row', item.kind, item.id)),
                              item: item,
                              onTap: () => _openItem(item),
                            ),
                          );
                        },
                      )
                    : SliverGrid(
                        gridDelegate: homeShelfDelegate(context, width),
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final item = items[index];
                          return KeyedSubtree(
                            key: _resultKey(item),
                            child: HomeMediaCard(
                              key: ValueKey(
                                ('search-grid', item.kind, item.id),
                              ),
                              item: item,
                              coverWidth: homeShelfCardWidth(context, width),
                              showLength: true,
                              titleSize: 15,
                              onTap: () => _openItem(item),
                            ),
                          );
                        }, childCount: items.length),
                      ),
              ),
              if (state.idQuery == null)
                SliverToBoxAdapter(
                  child: _classicPaginationFooter(context, feed),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _classicPaginationFooter(
    BuildContext context,
    SearchFeedSnapshot feed,
  ) {
    final palette = HomePalette.of(context);
    final style = TextStyle(fontSize: 12, height: 1.2, color: palette.muted);
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    if (feed.loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Center(child: EinkLoadingIndicator(compact: true)),
      );
    }
    if (feed.error != null) {
      return Padding(
        padding: EdgeInsets.only(top: 16, bottom: 24 + safeBottom),
        child: GestureDetector(
          onTap: _viewModel.loadMore,
          behavior: HitTestBehavior.opaque,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Center(child: Text('加载失败，点击重试', style: style)),
          ),
        ),
      );
    }
    if (!feed.hasMore) {
      return Padding(
        padding: EdgeInsets.only(top: 16, bottom: 24 + safeBottom),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(width: 12, height: 1, color: palette.muted),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text('没有更多了', style: style),
              ),
              Container(width: 12, height: 1, color: palette.muted),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(top: 8, bottom: 24 + safeBottom),
      child: Center(
        child: TextButton(
          onPressed: _viewModel.loadMore,
          style: TextButton.styleFrom(
            foregroundColor: palette.muted,
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: const Text(
            '加载更多',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
          ),
        ),
      ),
    );
  }

  void _openItem(MediaItem item) {
    openBookDetail(context, item);
  }
}

class _SearchResultAnchor {
  const _SearchResultAnchor({
    required this.identity,
    required this.distanceAboveVisibleTop,
  });

  final String identity;
  final double distanceAboveVisibleTop;
}
