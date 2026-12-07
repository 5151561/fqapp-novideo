import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../data/repositories/catalog_repository.dart';
import '../../../../data/repositories/preferences_repository.dart';
import '../../../../models/media_id.dart';
import '../../../../models/media_item.dart';
import '../../../../models/search_discovery.dart';
import '../../../../pages/search_shuqi.dart';
import '../../../../services/app_log.dart';
import '../../../../services/backend_transport.dart';
import '../../../../services/search_filters.dart';
import '../../../../services/search_history_store.dart';
import '../../../../services/user_facing_error.dart';

typedef SearchPageLoader =
    Future<List<SearchTab>> Function(
      String query, {
      required int tabType,
      required int offset,
    });

/// Query suggestions for the search field.
typedef SearchSuggestLoader =
    Future<List<SearchSuggestion>> Function(String query);

/// The hot search board.
typedef HotSearchLoader = Future<HotSearch> Function();

/// Search source selector (`fanqie` is the default, `shuqi` is single-page).
enum SearchSource { fanqie, shuqi }

/// Search category tabs shared with category entry routes.
enum SearchCategory {
  general('综合', 1),
  book('小说', 3, 'book'),
  manga('漫画', 8, 'manga');

  const SearchCategory(this.title, this.tabType, [this.kind]);

  final String title;
  final int tabType;
  final String? kind;

  String get sourceTitle => switch (this) {
    book => '书籍',
    _ => title,
  };
}

/// Immutable per-tab search feed snapshot.
@immutable
class SearchFeedSnapshot {
  const SearchFeedSnapshot({
    this.items = const <MediaItem>[],
    this.seenKeys = const <String>{},
    this.initialized = false,
    this.loading = false,
    this.hasMore = false,
    this.nextOffset = 0,
    this.error,
  });

  final List<MediaItem> items;
  final Set<String> seenKeys;
  final bool initialized;
  final bool loading;
  final bool hasMore;
  final int nextOffset;
  final String? error;

  SearchFeedSnapshot copyWith({
    List<MediaItem>? items,
    Set<String>? seenKeys,
    bool? initialized,
    bool? loading,
    bool? hasMore,
    int? nextOffset,
    String? error,
    bool clearError = false,
  }) => SearchFeedSnapshot(
    items: items != null ? List<MediaItem>.unmodifiable(items) : this.items,
    seenKeys: seenKeys != null
        ? Set<String>.unmodifiable(seenKeys)
        : this.seenKeys,
    initialized: initialized ?? this.initialized,
    loading: loading ?? this.loading,
    hasMore: hasMore ?? this.hasMore,
    nextOffset: nextOffset ?? this.nextOffset,
    error: clearError ? null : (error ?? this.error),
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SearchFeedSnapshot &&
        listEquals(other.items, items) &&
        setEquals(other.seenKeys, seenKeys) &&
        other.initialized == initialized &&
        other.loading == loading &&
        other.hasMore == hasMore &&
        other.nextOffset == nextOffset &&
        other.error == error;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(items),
    Object.hashAllUnordered(seenKeys),
    initialized,
    loading,
    hasMore,
    nextOffset,
    error,
  );
}

/// Immutable UI state snapshot for the Search feature.
@immutable
class SearchState {
  const SearchState({
    this.query = '',
    this.draft = '',
    this.idQuery,
    this.source = SearchSource.fanqie,
    this.history = const <String>[],
    this.historyLoading = true,
    this.suggestions = const <SearchSuggestion>[],
    this.hotSearch = HotSearch.empty,
    this.searchTabs = SearchCategory.values,
    this.selectedTabIndex = 0,
    required this.feeds,
    this.shuqiResults = const <MediaItem>[],
    this.filters = const SearchFilters(),
    this.minimumScore = 0,
    this.listView = true,
    this.requestGeneration = 0,
    this.paginationCheckGeneration = 0,
  });

  factory SearchState.initial({
    SearchCategory initialCategory = SearchCategory.general,
  }) {
    const tabs = SearchCategory.values;
    final tabIndex = tabs.indexOf(initialCategory).clamp(0, tabs.length - 1);
    return SearchState(
      selectedTabIndex: tabIndex,
      searchTabs: tabs,
      feeds: List<SearchFeedSnapshot>.unmodifiable([
        for (final _ in tabs) const SearchFeedSnapshot(),
      ]),
    );
  }

  final String query;
  final String draft;
  final String? idQuery;
  final SearchSource source;
  final List<String> history;
  final bool historyLoading;
  final List<SearchSuggestion> suggestions;
  final HotSearch hotSearch;
  final List<SearchCategory> searchTabs;
  final int selectedTabIndex;
  final List<SearchFeedSnapshot> feeds;
  final List<MediaItem> shuqiResults;
  final SearchFilters filters;
  final double minimumScore;
  final bool listView;
  final int requestGeneration;
  final int paginationCheckGeneration;

  List<HotSearchEntry> get hotItems => hotSearch.entries;
  bool get isShuqi => source == SearchSource.shuqi;
  bool get isRefining => draft.trim() != query;
  bool get showSuggestions => suggestions.isNotEmpty && isRefining;
  bool get filtersEnabled => idQuery == null && !isShuqi;

  SearchFeedSnapshot get activeFeed => feeds[selectedTabIndex];
  List<MediaItem> get results => activeFeed.items;
  bool get isSearching => activeFeed.loading && !activeFeed.initialized;
  bool get isLoadingMore => activeFeed.loading && activeFeed.initialized;
  bool get hasMore => activeFeed.hasMore;
  String? get error => activeFeed.error;

  /// Shuqi items carry no upstream score; ID lookups only return a single hit.
  bool matchesScore(MediaItem item) =>
      idQuery != null ||
      isShuqi ||
      minimumScore == 0 ||
      (item.score != null && item.score! >= minimumScore);

  bool matchesFilters(MediaItem item) =>
      matchesScore(item) && (!filtersEnabled || filters.matches(item));

  /// Filtered items for the active feed.
  List<MediaItem> get filteredResults =>
      activeFeed.items.where(matchesFilters).toList(growable: false);

  /// Items currently rendered in the result viewport (excluding discovery &
  /// suggestion modes).
  List<MediaItem> get visibleResults {
    if (query.isEmpty || isRefining || showSuggestions) return const [];
    if (!activeFeed.initialized || activeFeed.items.isEmpty) return const [];
    return filteredResults;
  }

  /// Source-qualified identity key (`fanqie:book:1` vs `shuqi:book:1`).
  String resultIdentity(MediaItem item) =>
      '${isShuqi ? 'shuqi' : 'fanqie'}:${item.kind}:${item.id}';

  String emptyMessage() {
    if (idQuery != null) {
      return feeds.first.items.isEmpty ? '未找到该 ID 对应的作品' : '该分类下没有匹配的作品';
    }
    if (!isShuqi && filters.isActive) {
      return '已加载结果中暂无符合筛选的作品';
    }
    if (!isShuqi && minimumScore > 0) {
      return '已加载结果中暂无达到评分的作品';
    }
    return activeFeed.hasMore ? '当前页暂无匹配结果' : '无结果';
  }

  SearchState copyWith({
    String? query,
    String? draft,
    String? idQuery,
    bool clearIdQuery = false,
    SearchSource? source,
    List<String>? history,
    bool? historyLoading,
    List<SearchSuggestion>? suggestions,
    HotSearch? hotSearch,
    List<SearchCategory>? searchTabs,
    int? selectedTabIndex,
    List<SearchFeedSnapshot>? feeds,
    List<MediaItem>? shuqiResults,
    SearchFilters? filters,
    double? minimumScore,
    bool? listView,
    int? requestGeneration,
    int? paginationCheckGeneration,
  }) => SearchState(
    query: query ?? this.query,
    draft: draft ?? this.draft,
    idQuery: clearIdQuery ? null : (idQuery ?? this.idQuery),
    source: source ?? this.source,
    history: history != null
        ? List<String>.unmodifiable(history)
        : this.history,
    historyLoading: historyLoading ?? this.historyLoading,
    suggestions: suggestions != null
        ? List<SearchSuggestion>.unmodifiable(suggestions)
        : this.suggestions,
    hotSearch: hotSearch ?? this.hotSearch,
    searchTabs: searchTabs ?? this.searchTabs,
    selectedTabIndex: selectedTabIndex ?? this.selectedTabIndex,
    feeds: feeds != null
        ? List<SearchFeedSnapshot>.unmodifiable(feeds)
        : this.feeds,
    shuqiResults: shuqiResults != null
        ? List<MediaItem>.unmodifiable(shuqiResults)
        : this.shuqiResults,
    filters: filters ?? this.filters,
    minimumScore: minimumScore ?? this.minimumScore,
    listView: listView ?? this.listView,
    requestGeneration: requestGeneration ?? this.requestGeneration,
    paginationCheckGeneration:
        paginationCheckGeneration ?? this.paginationCheckGeneration,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SearchState &&
        other.query == query &&
        other.draft == draft &&
        other.idQuery == idQuery &&
        other.source == source &&
        listEquals(other.history, history) &&
        other.historyLoading == historyLoading &&
        listEquals(other.suggestions, suggestions) &&
        other.hotSearch == hotSearch &&
        listEquals(other.searchTabs, searchTabs) &&
        other.selectedTabIndex == selectedTabIndex &&
        listEquals(other.feeds, feeds) &&
        listEquals(other.shuqiResults, shuqiResults) &&
        other.filters == filters &&
        other.minimumScore == minimumScore &&
        other.listView == listView &&
        other.requestGeneration == requestGeneration &&
        other.paginationCheckGeneration == paginationCheckGeneration;
  }

  @override
  int get hashCode => Object.hashAll([
    query,
    draft,
    idQuery,
    source,
    Object.hashAll(history),
    historyLoading,
    Object.hashAll(suggestions),
    hotSearch,
    Object.hashAll(searchTabs),
    selectedTabIndex,
    Object.hashAll(feeds),
    Object.hashAll(shuqiResults),
    filters,
    minimumScore,
    listView,
    requestGeneration,
    paginationCheckGeneration,
  ]);
}

/// Repository-backed MVVM ViewModel for Search.
///
/// Owns all search execution, pagination, ID direct lookup, Shuqi search,
/// suggestion debouncing, hot-search discovery, filter/score state, and
/// preference/history persistence without importing UI widgets.
class SearchViewModel extends ChangeNotifier {
  SearchViewModel({
    required CatalogRepository catalogRepository,
    required AppPreferencesRepository preferencesRepository,
    SearchCategory initialCategory = SearchCategory.general,
    SearchPageLoader? searchLoader,
    Future<MediaItem?> Function(String id)? idSearchLoader,
    SearchHistoryRepository? historyStore,
    SearchSuggestLoader? suggestLoader,
    HotSearchLoader? hotSearchLoader,
    ShuqiSearchLoader? shuqiSearchLoader,
    this.suggestDebounceDuration = const Duration(milliseconds: 250),
  }) : _catalog = catalogRepository,
       _preferences = preferencesRepository,
       _searchLoaderOverride = searchLoader,
       _idSearchLoaderOverride = idSearchLoader,
       _historyStoreOverride = historyStore,
       _suggestLoaderOverride = suggestLoader,
       _hotSearchLoaderOverride = hotSearchLoader,
       _shuqiSearchLoaderOverride = shuqiSearchLoader,
       _state = SearchState.initial(initialCategory: initialCategory);

  static const _categories = SearchCategory.values;

  /// Rating thresholds offered by the dropdown; storage may only hold one of these.
  static const scoreThresholds = <double>[0, 8, 9];

  final CatalogRepository _catalog;
  final AppPreferencesRepository _preferences;
  final SearchPageLoader? _searchLoaderOverride;
  final Future<MediaItem?> Function(String id)? _idSearchLoaderOverride;
  final SearchHistoryRepository? _historyStoreOverride;
  final SearchSuggestLoader? _suggestLoaderOverride;
  final HotSearchLoader? _hotSearchLoaderOverride;
  final ShuqiSearchLoader? _shuqiSearchLoaderOverride;
  final Duration suggestDebounceDuration;

  SearchState _state;
  SearchState get state => _state;

  bool _disposed = false;
  int _fanqieTab = 0;
  int _requestGeneration = 0;
  int _historyGeneration = 0;
  int _suggestGeneration = 0;

  bool _layoutChosen = false;
  Future<void> _layoutWrite = Future<void>.value();

  bool _scoreChosen = false;
  Future<void> _scoreWrite = Future<void>.value();

  BackendRequest? _activeRequest;
  Timer? _suggestDebounce;

  bool get _hasOfflineSearchOverride =>
      _searchLoaderOverride != null || _idSearchLoaderOverride != null;

  void _emit(SearchState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  List<SearchFeedSnapshot> _emptyFeeds() =>
      List<SearchFeedSnapshot>.unmodifiable([
        for (final _ in _categories) const SearchFeedSnapshot(),
      ]);

  List<SearchFeedSnapshot> _replaceFeed(
    int index,
    SearchFeedSnapshot Function(SearchFeedSnapshot current) update,
  ) {
    final next = List<SearchFeedSnapshot>.of(_state.feeds);
    next[index] = update(next[index]);
    return List<SearchFeedSnapshot>.unmodifiable(next);
  }

  /// Bootstraps preferences, history, hot search, and an optional initial query.
  void initialize({String? initialQuery, String? initialTag}) {
    unawaited(loadHistory());
    unawaited(loadLayoutPreference());
    unawaited(loadMinimumScorePreference());
    unawaited(loadHotSearch());
    final tag = initialTag?.trim() ?? '';
    if (tag.isNotEmpty) {
      _emit(_state.copyWith(filters: _state.filters.copyWith(tag: tag)));
    }
    final query = initialQuery?.trim() ?? '';
    final initial = query.isNotEmpty ? query : tag;
    if (initial.isNotEmpty) {
      _emit(_state.copyWith(draft: initial));
      unawaited(search(initial));
    }
  }

  Future<void> loadLayoutPreference() async {
    try {
      final saved = await _preferences.loadSearchListView();
      if (_disposed || _layoutChosen || saved == null) return;
      if (saved != _state.listView) {
        _emit(_state.copyWith(listView: saved));
      }
    } catch (_) {
      // Search remains usable if local preferences cannot be read.
    }
  }

  Future<void> loadMinimumScorePreference() async {
    try {
      final saved = await _preferences.loadSearchMinimumScore();
      if (_disposed || _scoreChosen) return;
      if (saved == null || !scoreThresholds.contains(saved)) return;
      if (saved != _state.minimumScore) {
        _emit(_state.copyWith(minimumScore: saved));
      }
    } catch (_) {
      // Search remains usable if local preferences cannot be read.
    }
  }

  /// Persists the rating threshold; returns `false` if storage failed.
  Future<bool> selectMinimumScore(double value) {
    _scoreChosen = true;
    _emit(_state.copyWith(minimumScore: value));
    final completer = Completer<bool>();
    _scoreWrite = _scoreWrite.then((_) async {
      try {
        final saved = await _preferences.saveSearchMinimumScore(value);
        if (!saved) {
          throw StateError('Search rating threshold was not saved');
        }
        completer.complete(true);
      } catch (_) {
        completer.complete(false);
      }
    });
    return completer.future;
  }

  /// Toggles list/grid layout and persists the choice; returns `false` on failure.
  Future<bool> toggleLayout() {
    final nextValue = !_state.listView;
    _layoutChosen = true;
    _emit(_state.copyWith(listView: nextValue));
    final completer = Completer<bool>();
    _layoutWrite = _layoutWrite.then((_) async {
      try {
        final saved = await _preferences.saveSearchListView(nextValue);
        if (!saved) {
          throw StateError('Search layout was not saved');
        }
        completer.complete(true);
      } catch (_) {
        completer.complete(false);
      }
    });
    return completer.future;
  }

  void setFilters(SearchFilters next) {
    _emit(
      _state.copyWith(
        filters: next,
        paginationCheckGeneration: _state.paginationCheckGeneration + 1,
      ),
    );
  }

  Future<bool> clearLoadedFilters() async {
    var saved = true;
    if (_state.minimumScore > 0) {
      saved = await selectMinimumScore(0);
    }
    setFilters(const SearchFilters());
    return saved;
  }

  Future<void> loadHotSearch() async {
    try {
      final HotSearch hot;
      if (_hotSearchLoaderOverride != null) {
        hot = await _hotSearchLoaderOverride();
      } else if (_hasOfflineSearchOverride) {
        hot = HotSearch.empty;
      } else {
        hot = await _catalog.hotSearch();
      }
      if (_disposed || hot.isEmpty) return;
      _emit(_state.copyWith(hotSearch: hot));
    } catch (_) {
      // Discovery board failure never blocks search.
    }
  }

  void onDraftChanged(String value) {
    _suggestDebounce?.cancel();
    final generation = ++_suggestGeneration;
    _emit(_state.copyWith(draft: value, suggestions: const []));
    final query = value.trim();
    if (query.isEmpty) {
      showHistory();
      return;
    }
    // Shuqi has no suggestion endpoint; draft only filters local history.
    if (_state.isShuqi) return;
    _suggestDebounce = Timer(
      suggestDebounceDuration,
      () => unawaited(_fetchSuggestions(query, generation)),
    );
  }

  Future<void> _fetchSuggestions(String query, int generation) async {
    try {
      final List<SearchSuggestion> suggestions;
      if (_suggestLoaderOverride != null) {
        suggestions = await _suggestLoaderOverride(query);
      } else if (_hasOfflineSearchOverride) {
        suggestions = const <SearchSuggestion>[];
      } else {
        suggestions = await _catalog.searchSuggestions(query);
      }
      if (_disposed ||
          generation != _suggestGeneration ||
          query != _state.draft.trim()) {
        return;
      }
      _emit(_state.copyWith(suggestions: suggestions));
    } catch (_) {
      // Suggestion lookup failure is non-fatal.
    }
  }

  Future<void> loadHistory() async {
    final generation = _historyGeneration;
    try {
      final history = _historyStoreOverride != null
          ? await _historyStoreOverride.load()
          : await _preferences.loadSearchHistory();
      if (_disposed || generation != _historyGeneration) return;
      _emit(_state.copyWith(history: history, historyLoading: false));
    } catch (_) {
      if (!_disposed && generation == _historyGeneration) {
        _emit(_state.copyWith(historyLoading: false));
      }
    }
  }

  Future<void> search(String rawQuery, {bool asKeyword = false}) async {
    final query = normalizeSearchQuery(rawQuery);
    if (query.isEmpty) return;
    _suggestDebounce?.cancel();
    _rememberQuery(query);
    final generation = ++_requestGeneration;
    ++_suggestGeneration;
    final idQuery = (_state.isShuqi || asKeyword)
        ? null
        : mediaIdFromSearch(query);
    _emit(
      _state.copyWith(
        query: query,
        draft: query,
        suggestions: const [],
        idQuery: idQuery,
        clearIdQuery: idQuery == null,
        feeds: _emptyFeeds(),
        shuqiResults: const [],
        requestGeneration: generation,
      ),
    );
    if (_state.isShuqi) {
      _activeRequest?.cancel();
      await _searchShuqi(query, generation);
      return;
    }
    await _loadTab(_state.selectedTabIndex);
  }

  void selectSource(SearchSource nextSource) {
    if (nextSource == _state.source) return;
    final shuqi = nextSource == SearchSource.shuqi;
    if (shuqi) {
      _fanqieTab = _state.selectedTabIndex;
    }
    final nextTab = shuqi ? 0 : _fanqieTab;
    _suggestDebounce?.cancel();
    _activeRequest?.cancel();
    ++_suggestGeneration;
    final generation = ++_requestGeneration;
    _emit(
      _state.copyWith(
        source: nextSource,
        selectedTabIndex: nextTab,
        clearIdQuery: true,
        suggestions: const [],
        feeds: _emptyFeeds(),
        shuqiResults: const [],
        requestGeneration: generation,
      ),
    );
    if (_state.query.isEmpty) return;
    unawaited(
      shuqi ? _searchShuqi(_state.query, generation) : _loadTab(nextTab),
    );
  }

  void selectShuqiSource(bool shuqi) =>
      selectSource(shuqi ? SearchSource.shuqi : SearchSource.fanqie);

  Future<void> _searchShuqi(String query, int generation) async {
    _emit(
      _state.copyWith(
        feeds: _replaceFeed(
          0,
          (feed) => feed.copyWith(loading: true, clearError: true),
        ),
      ),
    );
    try {
      final loader = _shuqiSearchLoaderOverride ?? _catalog.shuqiSearch;
      final items = await loadShuqiSearch(loader, query);
      if (_disposed || generation != _requestGeneration) return;
      final seen = <String>{
        for (final item in items) '${item.kind}:${item.id}',
      };
      _emit(
        _state.copyWith(
          feeds: _replaceFeed(
            0,
            (feed) => feed.copyWith(
              items: items,
              seenKeys: seen,
              hasMore: false,
              initialized: true,
              loading: false,
              clearError: true,
            ),
          ),
          shuqiResults: items,
        ),
      );
    } catch (error) {
      if (_disposed || generation != _requestGeneration) return;
      _emit(
        _state.copyWith(
          feeds: _replaceFeed(
            0,
            (feed) =>
                feed.copyWith(loading: false, error: userFacingError(error)),
          ),
        ),
      );
    }
  }

  void _rememberQuery(String query) {
    final generation = ++_historyGeneration;
    _emit(
      _state.copyWith(
        history: mergeSearchHistory(_state.history, query),
        historyLoading: false,
      ),
    );
    unawaited(_persistQuery(query, generation));
  }

  Future<void> _persistQuery(String query, int generation) async {
    try {
      final history = _historyStoreOverride != null
          ? await _historyStoreOverride.add(query)
          : await _preferences.addSearchHistory(query);
      if (!_disposed && generation == _historyGeneration) {
        _emit(_state.copyWith(history: history));
      }
    } catch (_) {
      // Search remains available even if local history persistence fails.
    }
  }

  Future<void> removeHistory(String query) async {
    final generation = ++_historyGeneration;
    final normalized = normalizeSearchQuery(query).toLowerCase();
    _emit(
      _state.copyWith(
        history: _state.history
            .where((item) => item.toLowerCase() != normalized)
            .toList(growable: false),
      ),
    );
    try {
      final history = _historyStoreOverride != null
          ? await _historyStoreOverride.remove(query)
          : await _preferences.removeSearchHistory(query);
      if (!_disposed && generation == _historyGeneration) {
        _emit(_state.copyWith(history: history));
      }
    } catch (error) {
      AppLog.w('search', '移除搜索历史持久化失败', error: error);
    }
  }

  Future<void> clearHistory() async {
    ++_historyGeneration;
    _emit(_state.copyWith(history: const []));
    try {
      if (_historyStoreOverride != null) {
        await _historyStoreOverride.clear();
      } else {
        await _preferences.clearSearchHistory();
      }
    } catch (error) {
      AppLog.w('search', '清空搜索历史持久化失败', error: error);
    }
  }

  void showHistory() {
    _suggestDebounce?.cancel();
    _activeRequest?.cancel();
    final generation = ++_requestGeneration;
    ++_suggestGeneration;
    _emit(
      _state.copyWith(
        query: '',
        draft: '',
        clearIdQuery: true,
        suggestions: const [],
        feeds: _emptyFeeds(),
        shuqiResults: const [],
        requestGeneration: generation,
      ),
    );
  }

  Future<void> loadMore() {
    if (_state.isShuqi) {
      return _state.feeds[0].error != null
          ? _searchShuqi(_state.query, _requestGeneration)
          : Future<void>.value();
    }
    return _loadTab(_state.selectedTabIndex);
  }

  Future<void> _loadId(String id) async {
    if (_state.feeds.first.loading || _state.feeds.first.initialized) return;
    final generation = _requestGeneration;
    _emit(
      _state.copyWith(
        feeds: [
          for (final feed in _state.feeds)
            feed.copyWith(loading: true, clearError: true),
        ],
      ),
    );
    try {
      _activeRequest?.cancel();
      final request = _activeRequest = BackendRequest();
      final loader = _idSearchLoaderOverride ?? _catalog.lookupMediaById;
      final item = await _catalog.withCancellation(request, () => loader(id));
      if (_disposed || generation != _requestGeneration) return;
      _emit(
        _state.copyWith(
          feeds: [
            for (var index = 0; index < _categories.length; index++)
              () {
                final kind = _categories[index].kind;
                final matched =
                    item != null && (kind == null || kind == item.kind);
                final items = matched ? <MediaItem>[item] : const <MediaItem>[];
                return _state.feeds[index].copyWith(
                  items: items,
                  seenKeys: matched
                      ? <String>{'${item.kind}:${item.id}'}
                      : const <String>{},
                  initialized: true,
                  loading: false,
                  hasMore: false,
                  clearError: true,
                );
              }(),
          ],
        ),
      );
    } catch (error) {
      if (_disposed || generation != _requestGeneration) return;
      final message = userFacingError(error);
      _emit(
        _state.copyWith(
          feeds: [
            for (final feed in _state.feeds)
              feed.copyWith(loading: false, error: message),
          ],
        ),
      );
    }
  }

  Future<void> _loadTab(int index) async {
    if (_state.isShuqi) return;
    if (_state.idQuery != null) return _loadId(_state.idQuery!);
    final feed = _state.feeds[index];
    if (_state.query.isEmpty ||
        feed.loading ||
        (feed.initialized && !feed.hasMore)) {
      return;
    }

    final generation = _requestGeneration;
    final category = _categories[index];
    final offset = feed.nextOffset;
    _emit(
      _state.copyWith(
        feeds: _replaceFeed(
          index,
          (current) => current.copyWith(loading: true, clearError: true),
        ),
      ),
    );

    try {
      _activeRequest?.cancel();
      final request = _activeRequest = BackendRequest();
      final tabs = await _catalog.withCancellation(
        request,
        () => _searchLoaderOverride != null
            ? _searchLoaderOverride(
                _state.query,
                tabType: category.tabType,
                offset: offset,
              )
            : _catalog.searchTabs(
                _state.query,
                tabType: category.tabType,
                offset: offset,
              ),
      );
      if (_disposed || generation != _requestGeneration) return;

      final sources = tabs
          .where(
            (tab) =>
                tab.title == category.sourceTitle ||
                tab.title == category.title,
          )
          .toList();
      final page = sources.firstWhere(
        (tab) =>
            tab.title == category.title ||
            (category == SearchCategory.book &&
                tab.title == category.sourceTitle),
        orElse: () => SearchTab(title: category.title, items: const []),
      );

      final currentFeed = _state.feeds[index];
      final beforeVisible = currentFeed.items
          .where(_state.matchesFilters)
          .length;
      final nextItems = List<MediaItem>.of(currentFeed.items);
      final nextSeen = Set<String>.of(currentFeed.seenKeys);
      for (final item in page.items) {
        if (item.id.isEmpty ||
            (category.kind != null && item.kind != category.kind)) {
          continue;
        }
        if (nextSeen.add('${item.kind}:${item.id}')) {
          nextItems.add(item);
        }
      }
      final next = page.nextOffset;
      final hasMore = page.hasMore != false && next != null && next > offset;
      final nextOffset = hasMore ? next : currentFeed.nextOffset;

      final updatedFeed = currentFeed.copyWith(
        items: nextItems,
        seenKeys: nextSeen,
        hasMore: hasMore,
        nextOffset: nextOffset,
        initialized: true,
        loading: false,
        clearError: true,
      );
      final afterVisible = nextItems.where(_state.matchesFilters).length;
      final shouldRecheckPagination = afterVisible > beforeVisible;

      _emit(
        _state.copyWith(
          feeds: _replaceFeed(index, (_) => updatedFeed),
          paginationCheckGeneration: shouldRecheckPagination
              ? _state.paginationCheckGeneration + 1
              : _state.paginationCheckGeneration,
        ),
      );
    } catch (error) {
      if (_disposed || generation != _requestGeneration) return;
      _emit(
        _state.copyWith(
          feeds: _replaceFeed(
            index,
            (current) =>
                current.copyWith(loading: false, error: userFacingError(error)),
          ),
        ),
      );
    }
  }

  void selectTab(int index) {
    if (_state.isShuqi ||
        index == _state.selectedTabIndex ||
        index < 0 ||
        index >= _categories.length) {
      return;
    }
    _emit(_state.copyWith(selectedTabIndex: index));
    if (_state.query.isEmpty) return;
    final feed = _state.feeds[index];
    if (!feed.initialized && feed.error == null) {
      unawaited(_loadTab(index));
    } else {
      _emit(
        _state.copyWith(
          paginationCheckGeneration: _state.paginationCheckGeneration + 1,
        ),
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ++_requestGeneration;
    ++_suggestGeneration;
    _activeRequest?.cancel();
    _suggestDebounce?.cancel();
    super.dispose();
  }
}
