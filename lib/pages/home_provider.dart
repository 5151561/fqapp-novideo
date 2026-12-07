import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../data/repositories/catalog_repository.dart';
import '../models/home_cell.dart';
import '../models/homepage_page.dart';
import '../models/media_item.dart';
import '../services/app_log.dart';
import '../services/backend_transport.dart';
import '../services/home_feed_cache.dart';
import '../services/home_page_affinity.dart';
import '../services/user_facing_error.dart';
import '../ui/core/diagnostics/frame_stats.dart';

typedef HomepageLoader =
    Future<HomepagePage> Function({int tabType, int offset, String? sessionId});

/// 生产加载器（[ApiClient.homepagePage]）的形状。
///
/// 顶栏选中下标是这一页自己的状态，测试里的 loader 只关心 `tabType`，
/// 所以注入点保持 [HomepageLoader] 的宽签名，真正要下发的下标在
/// [_loadInitial] / [_loadNext] 里按形状喂给生产加载器。
typedef HomepageLoaderWithIndex =
    Future<HomepagePage> Function({
      int tabType,
      int offset,
      String? sessionId,
      int? tabIndex,
      int? lastTabIndex,
    });
typedef SearchTabsLoader =
    Future<List<SearchTab>> Function(String query, {int page});
typedef CategorySearchLoader = Future<List<SearchTab>> Function({int offset});

/// Immutable view-model of the home recommendation feed.
@immutable
class HomeState {
  final List<MediaItem> items;

  /// The same page keeping upstream block boundaries (see [HomeCell]).
  ///
  /// Empty when the payload had no recognisable blocks, or when the page came
  /// from the disk cache. Callers that render blocks must fall back to [items]
  /// rather than showing nothing.
  final List<HomeCell> cells;

  /// 这份 [cells] 属于哪个顶栏分类（加载它的那个 tab 的下标）。
  ///
  /// 渲染区块前必须拿它和 [tabIndex] 比一次：上游曾把 `tab_index` 写死成 0，
  /// 于是别的分类里画出了推荐榜。请求侧已经修好，这里让数据自己声明归属，
  /// 页面就不必猜这份区块是谁的。`null` 表示来源没有声明（旧快照/测试构造），
  /// 此时按原来的方式照常渲染。
  final int? cellsTabIndex;

  final int tabIndex;

  /// 服务端下发的顶栏分类（`data.tab_item`）。空时调用方用 [HomeNotifier.tabs]
  /// 的本地兜底表。
  final List<HomeTabItem> tabs;

  final bool isLoading;
  final bool isLoadMore;
  final bool hasMore;
  final String? error;

  const HomeState({
    this.items = const [],
    this.cells = const [],
    this.cellsTabIndex,
    this.tabs = const [],
    this.tabIndex = 0,
    this.isLoading = false,
    this.isLoadMore = false,
    this.hasMore = true,
    this.error,
  });

  HomeState copyWith({
    List<MediaItem>? items,
    List<HomeCell>? cells,
    int? cellsTabIndex,
    bool clearCellsTabIndex = false,
    List<HomeTabItem>? tabs,
    int? tabIndex,
    bool? isLoading,
    bool? isLoadMore,
    bool? hasMore,
    String? error,
    bool clearError = false,
  }) {
    return HomeState(
      items: items ?? this.items,
      cells: cells ?? this.cells,
      // 区块换了归属要能一起改；没给就沿用上一次的归属。
      cellsTabIndex: clearCellsTabIndex
          ? null
          : (cellsTabIndex ?? this.cellsTabIndex),
      tabs: tabs ?? this.tabs,
      tabIndex: tabIndex ?? this.tabIndex,
      isLoading: isLoading ?? this.isLoading,
      isLoadMore: isLoadMore ?? this.isLoadMore,
      hasMore: hasMore ?? this.hasMore,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is HomeState &&
        listEquals(other.items, items) &&
        listEquals(other.cells, cells) &&
        other.cellsTabIndex == cellsTabIndex &&
        listEquals(other.tabs, tabs) &&
        other.tabIndex == tabIndex &&
        other.isLoading == isLoading &&
        other.isLoadMore == isLoadMore &&
        other.hasMore == hasMore &&
        other.error == error;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(items),
    Object.hashAll(cells),
    cellsTabIndex,
    Object.hashAll(tabs),
    tabIndex,
    isLoading,
    isLoadMore,
    hasMore,
    error,
  );
}

/// Mutable pagination state owned by exactly one tab.
class _TabFeed {
  List<MediaItem> items = [];

  /// Upstream blocks for the current page; empty when none were recognised.
  List<HomeCell> cells = [];

  /// 追加页的书：区块管线渲染 `cells`，而分页响应不再带区块结构，新拉的
  /// 书若只进 [items] 就永远进不了网格。这里按去重顺序攒着，发布 state
  /// 时在全部原始区块之后形成一个唯一的流区块（见 [cellsForView]）。
  final List<MediaItem> appendedStreamItems = [];

  /// 服务端下发的顶栏分类，跟区块一起按整页替换（分页响应里只有第一页
  /// 带 `tab_item`，跟其他光标字段一样不能在追加时被空值冲掉）。
  List<HomeTabItem> tabs = [];
  int offset = 0;
  String? sessionId;
  int searchPage = 0;
  Map<String, int> searchPages = const {};
  Map<String, int> searchOffsets = const {};
  bool mangaSearchExhausted = false;
  final Set<String> seen = {};
  bool recommendExhausted = false;
  bool hasMore = true;
  bool loaded = false;

  /// 上一次 load 的响应没落地（被切分类取消、或页面已换）：列表里可能是
  /// 快照种子而不是新数据，下次进入要回源。`loaded` 区分不了这种情况——
  /// 快照在 await 之前就铺了 items，取消时 `loaded` 仍是假但 items 非空。
  bool stale = false;

  void reset() {
    items = [];
    cells = [];
    appendedStreamItems.clear();
    _viewCache = null;
    offset = 0;
    sessionId = null;
    searchPage = 0;
    searchPages = const {};
    searchOffsets = const {};
    mangaSearchExhausted = false;
    seen.clear();
    recommendExhausted = false;
    hasMore = true;
    loaded = false;
    stale = false;
  }

  /// 发布给 UI 的区块：追加页作为唯一的尾部卡片流。
  ///
  /// 上游的 339 书卡位于 385 的 children 里，而 flatten 会先返回 items。
  /// 若把追加卡写进原 385.items，它们会排到所有旧 children 前面；有多个
  /// 385 时还会把同一批卡复制到每个区块。独立的尾部 385 保持原始区块
  /// 不变，并让页面去重后的卡片顺序严格成为「原卡片 → 追加卡片」。
  ///
  /// 结果按需缓存：切回一个分类时 `selectTab` 会再读一次，若每次都拼一份
  /// 新列表，页面那边「数据没变就复用 body」的判据永远不成立，切一次就
  /// 重建一次整页。缓存随 `reset()` 与追加一并失效。
  List<HomeCell>? _viewCache;

  List<HomeCell> cellsForView() {
    if (appendedStreamItems.isEmpty) return cells;
    final cached = _viewCache;
    if (cached != null) return cached;
    return _viewCache = [
      ...cells,
      HomeCell(
        showType: kHomeCellDoubleRowFeedShowType,
        name: '',
        id: '',
        style: const {},
        items: List<MediaItem>.unmodifiable(appendedStreamItems),
        children: const [],
      ),
    ];
  }
}

class _FetchedFeed {
  final List<MediaItem> items;

  /// Upstream blocks, when this page came from the bookstore tab feed.
  /// Empty for search/other sources, which have no block structure.
  final List<HomeCell> cells;

  /// 服务端下发的顶栏分类；空表示这页没带 `tab_item`。
  final List<HomeTabItem> tabs;
  final int? nextOffset;
  final String? sessionId;
  final int searchPage;
  final Map<String, int> searchPages;
  final Map<String, int> searchOffsets;
  final bool mangaSearchExhausted;
  final bool searchCanAdvance;
  final bool recommendExhausted;
  final bool hasMore;

  const _FetchedFeed({
    required this.items,
    this.cells = const [],
    this.tabs = const [],
    required this.nextOffset,
    required this.sessionId,
    required this.searchPage,
    this.searchPages = const {},
    this.searchOffsets = const {},
    this.mangaSearchExhausted = false,
    this.searchCanAdvance = false,
    required this.recommendExhausted,
    required this.hasMore,
  });
}

class _Attempt<T> {
  final T? value;
  final Object? error;

  const _Attempt.value(T this.value) : error = null;
  const _Attempt.error(this.error) : value = null;
}

Future<_Attempt<T>> _attempt<T>(Future<T> future) async {
  try {
    return _Attempt<T>.value(await future);
  } catch (error) {
    return _Attempt<T>.error(error);
  }
}

/// Loads and pages the homepage feeds. Each async operation captures its tab
/// and feed before the first await, so switching tabs can never redirect a
/// late response into a different tab's cache.
class HomeNotifier extends Notifier<HomeState> {
  static const tabs = ['全部', '小说', '漫画', '短篇'];
  static const tabKinds = {'小说': 'book', '漫画': 'manga', '短篇': 'ugc'};
  static const tabTypes = {'小说': 2};

  /// 服务端 `tab_type`（官方 `BookstoreTabType`）→ 卡片种类。
  ///
  /// 服务端下发的 `data.tab_item` 与本地分类表既不同长也不同序。若用本地
  /// 表按服务端下标取名字就会串台，所以索引落在服务端表内时，种类与
  /// `tab_type` 都从那一项自己的类型推。
  static const _kindByTabType = <int, String>{
    2: 'book', // recommend
    3: 'book', // new_book
    9: 'manga', // comic
    11: 'book', // classic
    12: 'book', // knowledge2
    15: 'book', // ecom_book
    25: 'book', // novel
    31: 'book', // latest_published_book
    103: 'book', // ugc_story（短篇）
  };

  /// 一个顶栏分类的身份：显示名、卡片种类、要请求的 `tab_type`。
  ///
  /// [tabType] 为 null 表示这一项没有可请求的书城流（官方 `female`/`male`
  /// 这类性别入口），只能走搜索兜底。
  ///
  /// 索引口径由 [usesLocalTabs] 决定，**不能靠 state.tabs 是否为空来猜**：
  /// 走本地表的页面，state.tabs 同样会被服务端的分类填满。
  ({String name, String kind, int? tabType}) identityOf(int tabIndex) {
    final server = state.tabs;
    if (!usesLocalTabs && tabIndex >= 0 && tabIndex < server.length) {
      final tab = server[tabIndex];
      final type = tab.type;
      return (
        name: tab.title,
        kind: _kindByTabType[type] ?? 'book',
        // 0/1 是官方 female/male 性别入口，没有对应的书城流。
        tabType: type <= 1 ? null : type,
      );
    }
    final name = tabIndex >= 0 && tabIndex < tabs.length
        ? tabs[tabIndex]
        : tabs.first;
    return (
      name: name,
      kind: tabKinds[name] ?? 'book',
      tabType: tabTypes[name],
    );
  }

  final HomepageLoader? _homepageLoaderOverride;
  final HomepageLoaderWithIndex? _indexedHomepageLoaderOverride;
  final SearchTabsLoader? _searchLoaderOverride;
  final CategorySearchLoader? _mangaSearchLoaderOverride;

  CatalogRepository get _catalog => ref.read(catalogRepositoryProvider);

  /// 拉一页首页流，带上顶栏选中下标——上游按 `tab_index` 决定回哪个分类
  /// 的区块。测试注入的加载器在构造期已适配成同一形状（多余参数被忽略）。
  ///
  /// [tabIndex] 缺省取当前顶栏选中项，而不是传进来的 `tabType` 对应的位置：
  /// 「全部」在内部是以小说（`tab_type=2`）去拉的，顶栏上却停在第 0 项，
  /// 拿 `tabType` 反推会把 2 报成 1。
  Future<HomepagePage> _fetchHomepage({
    required int tabType,
    int? tabIndex,
    int offset = 0,
    String? sessionId,
  }) {
    final indexedLoader = _indexedHomepageLoaderOverride;
    if (indexedLoader != null) {
      return indexedLoader(
        tabType: tabType,
        offset: offset,
        sessionId: sessionId,
        tabIndex: tabIndex ?? state.tabIndex,
        lastTabIndex: _lastTabIndex,
      );
    }
    final simpleLoader = _homepageLoaderOverride;
    if (simpleLoader != null) {
      return simpleLoader(
        tabType: tabType,
        offset: offset,
        sessionId: sessionId,
      );
    }
    return _catalog.fetchHomepagePage(
      tabType: tabType,
      offset: offset,
      sessionId: sessionId,
      tabIndex: tabIndex ?? state.tabIndex,
      lastTabIndex: _lastTabIndex,
    );
  }

  /// 这一页能不能当成本分类的载荷（判定与日志都在 [homePageAffinity]）。
  ///
  /// 上游的回答不可信时（回答别的分类、或区块族与分类轴不匹配）整页拒绝：
  /// 拿它当自己这份，就会在这个分类里画出别人的排行榜与猜你喜欢。
  bool _answersTab(HomepagePage page, int tabType, String kind) =>
      homePageAffinity(page, tabType: tabType, kind: kind) ==
      HomePageAffinity.ours;

  final HomeFeedCache? _feedCacheOverride;
  final int initialTabIndex;

  /// 顶栏下标的口径：`true` 表示这一页的分类条由本地 [tabs] 表驱动。
  ///
  /// 这样的页面 `state.tabs` 同样会被服务端的分类填满，若跟着服务端下标解析
  /// 就会串到别的分类——所以必须固定走本地表，不能靠 `state.tabs` 空不空来猜。
  final bool usesLocalTabs;

  HomeNotifier({
    /// 只关心 `tabType` 的加载器（测试注入点）。给了它就不再看下标。
    HomepageLoader? homepageLoader,

    /// 需要顶栏下标的加载器；缺省走 [CatalogRepository.fetchHomepagePage]。
    HomepageLoaderWithIndex? indexedHomepageLoader,
    SearchTabsLoader? searchLoader,
    CategorySearchLoader? mangaSearchLoader,
    HomeFeedCache? feedCache,
    this.initialTabIndex = 0,
    this.usesLocalTabs = false,
  }) : _homepageLoaderOverride = homepageLoader,
       _indexedHomepageLoaderOverride = indexedHomepageLoader,
       _searchLoaderOverride = searchLoader,
       _mangaSearchLoaderOverride = mangaSearchLoader,
       _feedCacheOverride = feedCache;

  Future<List<SearchTab>> _searchManga({int offset = 0}) {
    final mangaOverride = _mangaSearchLoaderOverride;
    if (mangaOverride != null) return mangaOverride(offset: offset);
    final searchOverride = _searchLoaderOverride;
    if (searchOverride != null) {
      return searchOverride('漫画', page: offset ~/ 10 + 1);
    }
    return _catalog.searchTabs('漫画', tabType: 8, offset: offset);
  }

  Future<List<SearchTab>> _searchByType(
    String name, {
    int page = 1,
    int offset = 0,
  }) => switch (name) {
    '漫画' => _searchManga(offset: offset),
    _ =>
      _searchLoaderOverride != null
          ? _searchLoaderOverride(name, page: page)
          : _catalog.searchTabs(name, page: page),
  };

  final Map<int, _TabFeed> _feeds = {};
  int _generation = 0;

  /// In-flight feed request. Cancelled when a newer load supersedes it, when
  /// the tab changes, and on dispose, so leaving the page stops the upstream
  /// work instead of only ignoring its result.
  BackendRequest? _activeRequest;

  /// Tabs whose appends are waiting on the debounced snapshot write; see
  /// [_scheduleSave].
  final Set<int> _dirtySaveTabs = {};
  Timer? _saveDebounce;

  /// 上一次选中的顶栏下标，随请求发给上游（官方 `lastTabIndex`）。
  ///
  /// 上游按 `tab_index` 决定回哪个 tab 的 `cell_data`，只带 `tab_type` 时
  /// 拿回的是推荐流的区块。这里记住
  /// 切换前的位置，切走后第一次加载就能把「从哪来」一起告诉上游。
  int? _lastTabIndex;

  /// The category this feed opens on. The home page starts on 全部; a page that
  /// is locked to one channel starts on that channel and never shows the strip.
  @override
  HomeState build() {
    ++_generation;
    // Leaving the page (or rebuilding the provider) stops whatever is in
    // flight instead of only ignoring its result. The pending snapshot write
    // dies with it: _feeds is cleared below, so there is nothing left to save.
    ref.onDispose(() {
      _activeRequest?.cancel();
      _saveDebounce?.cancel();
    });
    _activeRequest?.cancel();
    _feeds.clear();
    return HomeState(tabIndex: initialTabIndex);
  }

  _TabFeed _feedFor(int tabIndex) => _feeds.putIfAbsent(tabIndex, _TabFeed.new);

  /// Reloads the selected tab from page one.
  ///
  /// The last rendered snapshot is shown while the request runs; the response
  /// then replaces it wholesale. A manual refresh (pull-to-refresh, error
  /// retry) skips the snapshot.
  Future<void> load({bool manualRefresh = false}) async {
    final tabIndex = state.tabIndex;
    // The independent UGC provider owns short-story data and pagination.
    if (identityOf(tabIndex).kind == 'ugc') return;
    FrameStats.mark('load start tab=$tabIndex');
    final generation = ++_generation;
    final feed = _feedFor(tabIndex)..reset();
    // Stale-while-revalidate: show the last rendered cards while the network
    // refresh runs. Cursors stay reset and the response replaces page one.
    final snapshot = manualRefresh
        ? null
        : (_feedCacheOverride != null
              ? _feedCacheOverride.load(tabIndex)
              : _catalog.loadHomeFeedSnapshot(tabIndex));
    if (snapshot != null) {
      feed.items = snapshot.items;
      // Seed the block structure too, so the first frame renders the shelf
      // (rank block + book grid) instead of flashing the flat grid first.
      if (snapshot.cells.isNotEmpty) feed.cells = snapshot.cells;
    }
    state = state.copyWith(
      items: feed.items,
      cells: feed.cellsForView(),
      cellsTabIndex: tabIndex,
      isLoading: true,
      isLoadMore: false,
      hasMore: true,
      clearError: true,
    );

    _activeRequest?.cancel();
    final request = _activeRequest = BackendRequest();

    try {
      final fetched = await _catalog.withCancellation(
        request,
        () => _loadInitial(tabIndex),
      );
      if (!ref.mounted ||
          generation != _generation ||
          state.tabIndex != tabIndex) {
        // 响应没落地：列表里可能只剩快照种子，下次进入要回源。
        feed.stale = true;
        return;
      }
      feed.stale = false;
      FrameStats.mark('load apply tab=$tabIndex');
      _applyFetched(feed, fetched, replace: true);
      state = state.copyWith(
        items: feed.items,
        cells: feed.cellsForView(),
        cellsTabIndex: tabIndex,
        tabs: feed.tabs,
        isLoading: false,
        isLoadMore: false,
        hasMore: feed.hasMore,
      );
      // 当前页立即落盘，但不能取消其他 tab 的待保存位置。
      _dirtySaveTabs.remove(tabIndex);
      if (_dirtySaveTabs.isEmpty) {
        _saveDebounce?.cancel();
        _saveDebounce = null;
      }
      _writeSnapshot(tabIndex);
      AppLog.d(
        'home',
        '整页落地 tab=$tabIndex items=${feed.items.length} '
            'cells=${describeHomeCells(feed.cells)} '
            'kinds=${_kindCounts(feed.items)}',
      );
    } catch (error) {
      if (!ref.mounted ||
          generation != _generation ||
          state.tabIndex != tabIndex) {
        feed.stale = true;
        return;
      }
      // 请求失败也是「没落地」：下次进入要重试，而不是拿着快照当已加载。
      feed.stale = true;
      feed.hasMore = false;
      // The seeded snapshot (or nothing, on a cold start) stays on screen;
      // the error surface only takes over when there is nothing to show.
      state = state.copyWith(
        error: userFacingError(error),
        isLoading: false,
        isLoadMore: false,
        hasMore: false,
      );
    }
  }

  /// Restores a cached tab immediately. Incrementing the generation happens
  /// even on a cache hit, which invalidates requests started by the old tab.
  void selectTab(int index) {
    // 上限跟着下标口径走：走服务端表时是它下发的分类数，走本地表时是本地表
    // 的长度。
    final limit = usesLocalTabs || state.tabs.isEmpty
        ? tabs.length
        : state.tabs.length;
    if (index == state.tabIndex || index < 0 || index >= limit) return;
    // 记住切换前的位置：下一次加载要把它当 `last_tab_index` 交给上游，
    // 上游据此知道用户是从哪个分类过来的。
    _lastTabIndex = state.tabIndex;
    ++_generation;
    _activeRequest?.cancel();
    final cached = _feeds[index];
    state = state.copyWith(
      tabIndex: index,
      items: cached?.items ?? const [],
      // cells / tabs 必须跟着换：切到新 tab 时沿用上一个 tab 的区块会让
      // 首页显示别的 tab 的内容；而回到首页时旧的 cells 已随 feed 重建，
      // 不显式清空就会渲染出上一页的块。
      cells: cached?.cellsForView() ?? const [],
      // 区块的归属跟着换到新分类：缓存里那份就是这个分类的。
      cellsTabIndex: cached == null ? null : index,
      clearCellsTabIndex: cached == null,
      tabs: state.tabs,
      isLoading: false,
      isLoadMore: false,
      hasMore: identityOf(index).kind == 'ugc'
          ? false
          : cached?.hasMore ?? true,
      clearError: true,
    );
    if (identityOf(index).kind == 'ugc') {
      return;
    }
    // 只有「还什么都没有、且没成功落地过」才在进入时重拉。
    //
    // 旧判据 `!cached.loaded` 有个陷阱：快速连滑会取消上一路的请求，
    // `load()` 开头的 `reset()` 已经把 `loaded` 置假、列表清空，于是**每次**
    // 切回来都判定为未加载 → 再 reset 一次 → 再请求一次；页面那边看到的
    // items/cells 每切一次就换一份实例，body 复用永远不命中，于是每切一次
    // 都重排整页（真机日志：每次 selectTab 后面紧跟一次 body build）。
    // 只看 items 又会把「加载成功但确实为空」当成没加载过：每次进入都清空
    // 重拉、空态闪回骨架。两个条件一起判才既不空转也不重拉。
    //
    // 还有第三种情况：[stale]——快照在 await 之前就铺了 items，请求却被
    // 切分类取消（或失败），此时 items 非空、loaded 为假，必须回源。
    if (cached == null ||
        cached.stale ||
        (!cached.loaded && cached.items.isEmpty)) {
      cached?.stale = false;
      load();
    }
  }

  /// Appends the next page to the selected feed.
  Future<void> loadMore() async {
    if (identityOf(state.tabIndex).kind == 'ugc') return;
    if (state.isLoading || state.isLoadMore || !state.hasMore) return;
    final tabIndex = state.tabIndex;
    final generation = _generation;
    final feed = _feedFor(tabIndex);
    state = state.copyWith(isLoadMore: true, clearError: true);

    _activeRequest?.cancel();
    final request = _activeRequest = BackendRequest();

    try {
      final fetched = await _catalog.withCancellation(
        request,
        () => _loadNext(tabIndex, feed),
      );
      if (!ref.mounted ||
          generation != _generation ||
          state.tabIndex != tabIndex) {
        return;
      }
      _applyFetched(feed, fetched, replace: false);
      state = state.copyWith(
        items: feed.items,
        cells: feed.cellsForView(),
        cellsTabIndex: tabIndex,
        isLoadMore: false,
        hasMore: feed.hasMore,
      );
      AppLog.d(
        'home',
        '追加落地 tab=$tabIndex items=${feed.items.length} '
            'cells=${describeHomeCells(feed.cells)} '
            'kinds=${_kindCounts(feed.items)}',
      );
      _scheduleSave(tabIndex);
    } catch (error) {
      if (!ref.mounted ||
          generation != _generation ||
          state.tabIndex != tabIndex) {
        return;
      }
      // Stop automatic bottom-of-grid retry loops; the error reaches the
      // stream footer's retry state (hasMore alone would read as 「已显示全部
      // 内容」, which lies about a failed page). Pull-to-refresh resets both.
      feed.hasMore = false;
      state = state.copyWith(
        error: userFacingError(error),
        isLoadMore: false,
        hasMore: false,
      );
    }
  }

  /// 重试上一页失败的追加。
  ///
  /// [loadMore] 失败时会把 `feed.hasMore` 与 `state.hasMore` 一起置 false（免得
  /// 滚动到底反复自动重试）。流尾的「加载失败，点击重试」是用户的显式动作，
  /// 必须先把游标恢复，否则 [loadMore] 会以「没有下一页」直接返回，按钮成了
  /// 摆设。
  Future<void> retryLoadMore() async {
    if (identityOf(state.tabIndex).kind == 'ugc') return;
    if (state.isLoading || state.isLoadMore) return;
    _feedFor(state.tabIndex).hasMore = true;
    state = state.copyWith(hasMore: true, clearError: true);
    await loadMore();
  }

  /// Writes one tab's current feed to the snapshot store, fire-and-forget.
  void _writeSnapshot(int tabIndex) {
    final feed = _feeds[tabIndex];
    if (feed == null || feed.items.isEmpty) return;
    FrameStats.mark('snapshot tab=$tabIndex items=${feed.items.length}');
    final cacheOverride = _feedCacheOverride;
    unawaited(
      cacheOverride != null
          ? cacheOverride.save(
              tabIndex,
              feed.items,
              hasMore: feed.hasMore,
              cells: feed.cellsForView(),
            )
          : _catalog.saveHomeFeedSnapshot(
              tabIndex,
              feed.items,
              hasMore: feed.hasMore,
              cells: feed.cellsForView(),
            ),
    );
  }

  /// Debounced [_writeSnapshot] for pagination.
  ///
  /// A snapshot write encodes up to [HomeFeedCache.maxItems] cards plus the
  /// whole block tree on the UI isolate; firing one per appended page lands
  /// exactly on the frame the new cards render. Debouncing coalesces a paging
  /// burst into one write per tab of its final state. `load()` keeps writing
  /// immediately: it replaces page one (pull-to-refresh, tab entry) and is not
  /// a burst.
  void _scheduleSave(int tabIndex) {
    _dirtySaveTabs.add(tabIndex);
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(seconds: 2), () {
      _saveDebounce = null;
      if (!ref.mounted) return;
      final tabs = _dirtySaveTabs.toSet();
      _dirtySaveTabs.clear();
      for (final tab in tabs) {
        _writeSnapshot(tab);
      }
    });
  }

  Future<_FetchedFeed> _loadInitial(int tabIndex) async {
    final identity = identityOf(tabIndex);
    final name = identity.name;
    if (name == '全部') return _loadAllInitial();

    final kind = identity.kind;
    final tabType = identity.tabType;
    // 搜索兜底的关键词：推荐流（`tab_type=2`）本身就是小说推荐，拿「推荐」
    // 去搜既不是有效书名也匹配不到搜索结果的 tab；用「小说」才能命中。
    final searchName = tabType == 2 ? '小说' : name;
    Object? loaderFailure;
    if (tabType != null) {
      try {
        final page = await _fetchHomepage(tabType: tabType);
        if (!_answersTab(page, tabType, kind)) {
          // 上游回答的是别的分类：这份 cells/items 不是这一页的内容。宁可退回
          // 搜索，也不要画别人的榜和书（再经 `_forceKind` 重标成本分类）。
          loaderFailure = StateError('响应不属于 tab_type=$tabType');
        } else {
          final items = _forceKind(page.items, kind);
          final nextOffset = page.nextOffset;
          final canAdvance = nextOffset != null && nextOffset > 0;
          // 准入条件必须包含 cells：官方书城区块（`tab_type=2`）的书全嵌在
          // `cell_data` 里，`parseMediaItems` 不一定能拉平出 items。只看 items
          // 会把一整页区块当成「空响应」丢掉，然后退回搜索路径，cells 全丢——
          // 这正是真机上区块一个都不出现、首页退回旧网格的原因。
          if (items.isNotEmpty || page.cells.isNotEmpty || canAdvance) {
            return _FetchedFeed(
              items: items,
              cells: page.cells,
              tabs: page.tabs,
              nextOffset: canAdvance ? nextOffset : null,
              sessionId: page.sessionId,
              searchPage: 0,
              recommendExhausted: !canAdvance,
              // Search remains available after recommendations are exhausted.
              hasMore: true,
            );
          }
        }
      } catch (loaderError) {
        // Older backends may not expose recommendations; search below keeps the
        // tab usable. An empty fallback without an advancing cursor is still a
        // failed page and must surface the original error (the stream footer's
        // retry state depends on it).
        loaderFailure = loaderError;
      }
    }
    return _initialFromSearch(searchName, kind, loaderFailure);
  }

  /// 分类首页的搜索兜底（流不可用 / 回答的是别的分类时走这里）。
  ///
  /// [loaderFailure] 是流那边失败的原因；搜索也拿不出东西时把错误透传出去，
  /// 而不是给一张谎报「暂无内容」的空页（流尾重试态靠它）。
  Future<_FetchedFeed> _initialFromSearch(
    String searchName,
    String kind,
    Object? loaderFailure,
  ) async {
    final search = await _searchByType(searchName);
    final items = _searchItems(search, searchName, kind);
    final progress = _searchProgress(search, searchName, items, offset: 0);
    if (items.isEmpty && loaderFailure != null) throw loaderFailure;
    return _FetchedFeed(
      items: items,
      nextOffset: null,
      sessionId: null,
      searchPage: 1,
      searchOffsets: {
        if (progress.nextOffset != null) searchName: progress.nextOffset!,
      },
      searchCanAdvance: progress.hasCursor,
      recommendExhausted: true,
      hasMore: progress.hasMore,
    );
  }

  /// "全部" combines the novel recommendation stream with first pages for
  /// the other supported categories.
  /// Loads the "全部" tab.
  ///
  /// The official bookstore tab (`tab_type=2`) shows its own blocks and nothing
  /// else, so once the recommendation stream answers we stop there.
  ///
  /// Manga search is the degraded path only: when the recommendation stream
  /// fails outright, it keeps the tab usable instead of blanking it.
  Future<_FetchedFeed> _loadAllInitial() async {
    final recommendation = await _attempt(_loadInitial(1));
    final page = recommendation.value;
    if (page != null && (page.items.isNotEmpty || page.cells.isNotEmpty)) {
      return _FetchedFeed(
        items: page.items,
        cells: page.cells,
        tabs: page.tabs,
        nextOffset: page.nextOffset,
        sessionId: page.sessionId,
        searchPage: page.searchPage,
        searchPages: {'小说': page.searchPage},
        recommendExhausted: page.recommendExhausted,
        hasMore: page.items.isNotEmpty || page.nextOffset != null,
      );
    }
    return _loadAllInterleaved(recommendation);
  }

  /// Degraded path for [loadAll]: the recommendation stream is unavailable, so
  /// fall back to manga search.
  Future<_FetchedFeed> _loadAllInterleaved(
    _Attempt<_FetchedFeed> recommendation,
  ) => _assembleAllSources(
    recommendationFuture: Future.value(recommendation),
    mangaFuture: _attempt(_searchManga()),
    previous: null,
  );

  /// 「全部」多源兜底页的公共组装。
  ///
  /// 首次页（[previous] 为 null）与翻页只在来源的请求参数和上一页游标上
  /// 不同：等待、全失败时的错误透传、各来源的分组顺序与交错、结果游标的
  /// 组装都走这一份实现。
  Future<_FetchedFeed> _assembleAllSources({
    required Future<_Attempt<_FetchedFeed>> recommendationFuture,
    required Future<_Attempt<List<SearchTab>>> mangaFuture,
    required _TabFeed? previous,
  }) async {
    final initial = previous == null;
    final recommendation = await recommendationFuture;
    final manga = await mangaFuture;
    if (recommendation.value == null && manga.value == null) {
      throw recommendation.error ??
          manga.error ??
          StateError(initial ? '首页加载失败' : '首页分页失败');
    }

    final mangaItems = _searchItems(
      manga.value ?? const <SearchTab>[],
      '漫画',
      'manga',
    );
    final mangaProgress = _searchProgress(
      manga.value ?? const <SearchTab>[],
      '漫画',
      mangaItems,
      offset: previous?.searchOffsets['漫画'] ?? 0,
    );
    final recommendationItems =
        recommendation.value?.items ?? const <MediaItem>[];
    final groups = <List<MediaItem>>[recommendationItems, mangaItems];
    final recommendationPage = recommendation.value;
    final items = _interleave(groups);
    // 翻页时推荐源失败、其余兜底源也没产出，不能当成一页空「成功」——否则
    // loadMore 的成功状态会让流尾把加载失败谎报成「已显示全部内容」。
    if (!initial && items.isEmpty && recommendationPage == null) {
      throw recommendation.error ?? StateError('翻页失败');
    }
    final novelPage = recommendationPage?.searchPage ?? (initial ? 0 : null);
    return _FetchedFeed(
      items: items,
      nextOffset: recommendationPage?.nextOffset,
      sessionId: recommendationPage?.sessionId ?? previous?.sessionId,
      searchPage: (previous?.searchPage ?? 0) + 1,
      searchPages: {...?previous?.searchPages, '小说': ?novelPage},
      searchOffsets: {
        ...?previous?.searchOffsets,
        if (mangaProgress.nextOffset != null) '漫画': mangaProgress.nextOffset!,
      },
      searchCanAdvance: mangaProgress.hasCursor,
      mangaSearchExhausted:
          (previous?.mangaSearchExhausted ?? false) ||
          (manga.value != null && !mangaProgress.hasMore),
      recommendExhausted:
          recommendationPage?.recommendExhausted ??
          (previous?.recommendExhausted ?? true),
      hasMore:
          groups.any((group) => group.isNotEmpty) ||
          recommendationPage?.nextOffset != null ||
          mangaProgress.hasMore,
    );
  }

  /// 卡片种类的紧凑统计，给日志用（`book:12,manga:1`）。
  static String _kindCounts(List<MediaItem> items) {
    if (items.isEmpty) return '-';
    final counts = <String, int>{};
    for (final item in items) {
      counts.update(item.kind, (n) => n + 1, ifAbsent: () => 1);
    }
    return counts.entries.map((e) => '${e.key}:${e.value}').join(',');
  }

  Future<_FetchedFeed> _loadNext(int tabIndex, _TabFeed feed) async {
    final identity = identityOf(tabIndex);
    final name = identity.name;
    if (name == '全部') return _loadAllNext(feed);

    final kind = identity.kind;
    final searchName = identity.tabType == 2 ? '小说' : name;
    final tabType = identity.tabType;
    Object? loaderFailure;
    var latestSessionId = feed.sessionId;
    if (tabType != null && !feed.recommendExhausted) {
      try {
        final offset = feed.offset;
        final page = await _fetchHomepage(
          tabType: tabType,
          offset: offset,
          sessionId: latestSessionId,
        );
        // 追加页同样要认领归属：别的分类的下一页不能追加进来。
        if (!_answersTab(page, tabType, kind)) {
          throw StateError('响应不属于 tab_type=$tabType');
        }

        latestSessionId = page.sessionId ?? latestSessionId;
        final items = _forceKind(page.items, kind);
        final nextOffset = page.nextOffset;
        final canAdvance = nextOffset != null && nextOffset > offset;
        // Duplicate or empty pages can still lead to fresh recommendations.
        // Only an advancing cursor is safe to request again.
        if (canAdvance || items.any((item) => _isUnseen(feed, item))) {
          return _FetchedFeed(
            items: items,
            nextOffset: canAdvance ? nextOffset : null,
            sessionId: latestSessionId,
            searchPage: feed.searchPage,
            recommendExhausted: !canAdvance,
            hasMore: true,
          );
        }
      } catch (loaderError) {
        // Fall through to search. A recommendation outage should not make the
        // whole category stop paginating — unless the fallback is empty too,
        // in which case the original error surfaces (see below).
        AppLog.w(
          'home',
          'tab_type=$tabType 流翻页失败（offset=${feed.offset}），'
              '改走搜索兜底: $loaderError',
        );
        loaderFailure = loaderError;
      }
    }

    final pageNumber = feed.searchPage + 1;
    final searchOffset = feed.searchOffsets[searchName] ?? 0;
    final searchTabs = await _searchByType(
      searchName,
      page: pageNumber,
      offset: searchOffset,
    );
    final items = _searchItems(searchTabs, searchName, kind);
    AppLog.d(
      'home',
      'tab=$tabIndex 搜索兜底 query=$searchName page=$pageNumber '
          'buckets=${_searchBuckets(searchTabs)} 取到=${items.length}',
    );
    final progress = _searchProgress(
      searchTabs,
      searchName,
      items,
      offset: searchOffset,
    );
    if (items.isEmpty && loaderFailure != null) throw loaderFailure;
    return _FetchedFeed(
      items: items,
      nextOffset: null,
      sessionId: latestSessionId,
      searchPage: pageNumber,
      searchOffsets: {
        ...feed.searchOffsets,
        if (progress.nextOffset != null) searchName: progress.nextOffset!,
      },
      searchCanAdvance: progress.hasCursor,
      recommendExhausted: true,
      hasMore: progress.hasMore,
    );
  }

  Future<_FetchedFeed> _loadAllNext(_TabFeed feed) {
    // Novel recommendations and search have their own cursor. In particular,
    // the first fallback search must start at page one even if the other
    // categories have already loaded several pages.
    final bookFeed = _TabFeed()
      ..offset = feed.offset
      ..sessionId = feed.sessionId
      ..searchPage = feed.searchPages['小说'] ?? 0
      ..recommendExhausted = feed.recommendExhausted;
    bookFeed.seen.addAll(feed.seen);
    final mangaOffset = feed.searchOffsets['漫画'] ?? 0;
    return _assembleAllSources(
      recommendationFuture: _attempt(_loadNext(1, bookFeed)),
      mangaFuture: feed.mangaSearchExhausted
          ? Future.value(const _Attempt<List<SearchTab>>.value([]))
          : _attempt(_searchManga(offset: mangaOffset)),
      previous: feed,
    );
  }

  void _applyFetched(
    _TabFeed feed,
    _FetchedFeed fetched, {
    required bool replace,
  }) {
    final fresh = <MediaItem>[];
    for (final item in fetched.items) {
      final key = '${item.kind}:${item.id}';
      if (item.id.isNotEmpty && feed.seen.add(key)) fresh.add(item);
    }
    feed
      ..items = replace ? fresh : [...feed.items, ...fresh]
      // 区块只在整页替换时跟着换：追加一页时上游给的是同一批块的续页，
      // 把新块接在后面会让标题重复出现。还没有区块时照收，否则这个分类
      // 永远拿不到区块，只能退回旧网格。
      ..cells = (replace || feed.cells.isEmpty) ? fetched.cells : feed.cells
      // 追加页由 cellsForView 放到所有原始区块之后。
      ..appendedStreamItems.addAll(
        (!replace &&
                feed.cells.any(
                  (cell) =>
                      cell.showType == kHomeCellMixedFeedShowType ||
                      cell.showType == kHomeCellDoubleRowFeedShowType,
                ))
            ? fresh
            : const <MediaItem>[],
      )
      // 上面改了 cells / 追加列表，拼好的视图必须重算。
      .._viewCache = null
      ..tabs = fetched.tabs.isNotEmpty ? fetched.tabs : feed.tabs
      ..offset = fetched.nextOffset ?? feed.offset
      ..sessionId = fetched.sessionId ?? feed.sessionId
      ..searchPage = fetched.searchPage
      ..searchPages = fetched.searchPages
      ..searchOffsets = fetched.searchOffsets
      ..mangaSearchExhausted = fetched.mangaSearchExhausted
      ..recommendExhausted = fetched.recommendExhausted
      ..hasMore = fetched.hasMore
      ..loaded = true;

    // If a page contained only duplicates and no source has a known cursor,
    // stop cleanly instead of repeatedly requesting the same page.
    if (!replace &&
        fresh.isEmpty &&
        fetched.nextOffset == null &&
        !fetched.searchCanAdvance) {
      feed.hasMore = false;
    }
  }

  /// 搜索兜底的桶摘要，给日志用（`漫画:0,综合:10`）。
  static String _searchBuckets(List<SearchTab> tabs) => tabs.isEmpty
      ? '-'
      : tabs.map((tab) => '${tab.title}:${tab.items.length}').join(',');

  bool _isUnseen(_TabFeed feed, MediaItem item) =>
      item.id.isNotEmpty && !feed.seen.contains('${item.kind}:${item.id}');

  List<MediaItem> _searchItems(
    List<SearchTab> searchTabs,
    String label,
    String kind,
  ) {
    final matching = searchTabs.where(
      (tab) =>
          tab.title.isNotEmpty &&
          (tab.title.contains(label) || label.contains(tab.title)),
    );
    // 搜索结果是按「哪一条 tab」分桶的，而桶名就是分类身份。点名了本分类就
    // 只认那一条；一条都没点名时只能借**没有分类身份**的桶，而且只有书类
    // （小说/推荐）可以借「综合」这种混合桶——它装的就是一般小说。
    //
    // 「没点名就借所有桶」正是分类页冒出别人的内容的渠道：本分类那条是空的
    // 时，综合桶里的小说卡片会被当成本分类的内容（再经 `_forceKind` 重标）。
    final selected = matching.isNotEmpty
        ? matching
        : searchTabs
              .where((tab) {
                final namespace = _searchTabKind(tab.title);
                // 没点名分类的混合桶（综合…）只给书籍类：它装的就是一般小说。
                // 同一条内容轴上的桶可以互借（小说 ← 书籍），别的轴不借。
                return namespace == null ? kind == 'book' : namespace == kind;
              })
              .take(1);
    return selected
        .expand((tab) => tab.items)
        .where((item) => item.kind == kind)
        .toList(growable: false);
  }

  /// 搜索桶（tab）名字点名的分类。`null` = 混合桶（综合、搜索、无标题…）。
  static String? _searchTabKind(String title) {
    if (title.isEmpty) return null;
    for (final entry in const {
      '漫画': 'manga',
      '书籍': 'book',
      '小说': 'book',
    }.entries) {
      if (title.contains(entry.key)) return entry.value;
    }
    return null;
  }

  // 首页漫画保留 v1 搜索游标，重复页不等于结束。
  ({bool hasMore, int? nextOffset, bool hasCursor}) _searchProgress(
    List<SearchTab> tabs,
    String label,
    List<MediaItem> items, {
    required int offset,
  }) {
    if (label != '漫画') {
      return (hasMore: items.isNotEmpty, nextOffset: null, hasCursor: false);
    }
    for (final tab in tabs) {
      if (tab.title != label ||
          (tab.hasMore == null && tab.nextOffset == null)) {
        continue;
      }
      final next = tab.nextOffset;
      final advances = tab.hasMore != false && next != null && next > offset;
      return (
        hasMore: advances,
        nextOffset: advances ? next : null,
        hasCursor: advances,
      );
    }
    // Compatibility with loaders lacking cursor metadata. The dedicated
    // category search requests ten results; known upstream cursors win above.
    return (
      hasMore: items.isNotEmpty,
      nextOffset: items.isEmpty ? null : offset + 10,
      hasCursor: false,
    );
  }

  List<MediaItem> _forceKind(List<MediaItem> items, String kind) {
    // copyWith rather than a hand-written rebuild: rebuilding by hand dropped
    // the cover badge (and would drop any future field) on every home tab.
    //
    // 书类分类（推荐/小说/经典…）只看书：上游的小说流里混着漫画卡，漫画留在
    // 自己的分类，这里直接滤掉；过滤必须发生在重标之前，否则卡片一旦被改成
    // book，页面就再也分不出来了。
    return items
        .where((item) => kind != 'book' || item.kind == 'book')
        .map((item) => item.copyWith(kind: kind))
        .toList(growable: false);
  }

  /// Round-robin groups so the combined feed does not show a solid block of
  /// one category before the next category begins.
  List<MediaItem> _interleave(List<List<MediaItem>> groups) {
    final result = <MediaItem>[];
    final maxLength = groups.fold<int>(
      0,
      (max, group) => group.length > max ? group.length : max,
    );
    for (var index = 0; index < maxLength; index++) {
      for (final group in groups) {
        if (index < group.length) result.add(group[index]);
      }
    }
    return result;
  }
}

final homeProvider = NotifierProvider<HomeNotifier, HomeState>(
  // 首页使用本地分类，包含独立短篇流。
  () => HomeNotifier(usesLocalTabs: true),
);
