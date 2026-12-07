import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:fqapp/data/repositories/catalog_repository.dart';
import 'package:fqapp/data/repositories/preferences_repository.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/models/search_discovery.dart';
import 'package:fqapp/services/backend_transport.dart';
import 'package:fqapp/services/search_filters.dart';
import 'package:fqapp/ui/features/search/view_models/search_view_model.dart';

void main() {
  late _FakeCatalogRepository catalog;
  late _FakePreferencesRepository prefs;
  late SearchViewModel viewModel;

  setUp(() {
    catalog = _FakeCatalogRepository();
    prefs = _FakePreferencesRepository();
    viewModel = SearchViewModel(
      catalogRepository: catalog,
      preferencesRepository: prefs,
      suggestDebounceDuration: Duration.zero,
    );
  });

  tearDown(() {
    viewModel.dispose();
  });

  group('initialization & preferences', () {
    test('hydrates history, layout, score threshold, and hot search', () async {
      prefs.history = ['修仙', '玄幻'];
      prefs.savedListView = false;
      prefs.savedMinimumScore = 9.0;
      catalog.hotSearchResponse = const HotSearch(
        entries: [HotSearchEntry(title: '热门榜首', badge: '热')],
      );

      viewModel.initialize();
      await _flushAsync();

      expect(viewModel.state.history, ['修仙', '玄幻']);
      expect(viewModel.state.historyLoading, isFalse);
      expect(viewModel.state.listView, isFalse);
      expect(viewModel.state.minimumScore, 9.0);
      expect(viewModel.state.hotItems.map((e) => e.title), ['热门榜首']);
    });

    test('ignores unrecognized persisted score thresholds', () async {
      prefs.savedMinimumScore = 7.5;

      await viewModel.loadMinimumScorePreference();

      expect(viewModel.state.minimumScore, 0);
    });

    test('in-flight layout read does not overwrite explicit user toggle', () async {
      final readCompleter = Completer<bool?>();
      prefs.listViewLoadCompleter = readCompleter;

      final loadFuture = viewModel.loadLayoutPreference();
      final toggleFuture = viewModel.toggleLayout(); // true -> false
      readCompleter.complete(true);
      await Future.wait([loadFuture, toggleFuture]);

      expect(viewModel.state.listView, isFalse);
      expect(prefs.savedListView, isFalse);
    });
  });

  group('search, pagination & tabs', () {
    test('executes search, paginates, deduplicates, and updates cursor', () async {
      catalog.onSearchTabs = (query, {tabType, offset}) async {
        if (offset == 0) {
          return [
            SearchTab(
              title: '综合',
              items: [
                _book('1', '凡人修仙传', score: 9.4),
                _book('2', '遮天', score: 8.6),
              ],
              hasMore: true,
              nextOffset: 14,
            ),
          ];
        }
        return [
          SearchTab(
            title: '综合',
            items: [
              _book('2', '遮天（重复）', score: 8.6),
              _book('3', '一念永恒', score: 9.1),
            ],
            hasMore: false,
            nextOffset: 14,
          ),
        ];
      };

      await viewModel.search('  修仙  ');

      expect(viewModel.state.query, '修仙');
      expect(viewModel.state.results.map((e) => e.id), ['1', '2']);
      expect(viewModel.state.hasMore, isTrue);
      expect(viewModel.state.isSearching, isFalse);
      expect(viewModel.state.history, ['修仙']);
      expect(catalog.searchCalls, [('修仙', 1, 0)]);

      await viewModel.loadMore();

      expect(viewModel.state.results.map((e) => e.id), ['1', '2', '3']);
      expect(viewModel.state.hasMore, isFalse);
      expect(catalog.searchCalls, [('修仙', 1, 0), ('修仙', 1, 14)]);
    });

    test('switches tabs lazily and filters items by category kind', () async {
      catalog.onSearchTabs = (query, {tabType, offset}) async {
        return [
          SearchTab(
            title: tabType == 3 ? '书籍' : '综合',
            items: [
              _book('b1', '小说甲'),
              _manga('m1', '漫画乙'),
            ],
            hasMore: false,
          ),
        ];
      };

      await viewModel.search('测试');
      expect(viewModel.state.results.map((e) => e.id), ['b1', 'm1']);

      viewModel.selectTab(1); // SearchCategory.book
      await _flushAsync();

      expect(viewModel.state.selectedTabIndex, 1);
      expect(viewModel.state.results.map((e) => e.id), ['b1']);
      expect(catalog.searchCalls.last, ('测试', 3, 0));
    });

    test('cancels and ignores stale response from superseded query', () async {
      final slowFirst = Completer<List<SearchTab>>();
      catalog.onSearchTabs = (query, {tabType, offset}) {
        if (query == '旧词') return slowFirst.future;
        return Future.value([
          SearchTab(
            title: '综合',
            items: [_book('new', '新词结果')],
            hasMore: false,
          ),
        ]);
      };

      final firstSearch = viewModel.search('旧词');
      await viewModel.search('新词');

      expect(catalog.cancelledRequests, greaterThanOrEqualTo(1));
      expect(viewModel.state.results.map((e) => e.title), ['新词结果']);

      slowFirst.complete([
        SearchTab(
          title: '综合',
          items: [_book('old', '过期结果')],
          hasMore: false,
        ),
      ]);
      await firstSearch;

      expect(viewModel.state.results.map((e) => e.title), ['新词结果']);
    });

    test('supports direct ID lookup and explicit keyword fallback', () async {
      catalog.onLookupById = (id) async => _book(id, 'ID作品');
      catalog.onSearchTabs = (query, {tabType, offset}) async => [
        SearchTab(
          title: '综合',
          items: [_book('kw', '关键词作品')],
          hasMore: false,
        ),
      ];

      await viewModel.search('ID: 1984');

      expect(viewModel.state.idQuery, '1984');
      expect(catalog.idLookupCalls, ['1984']);
      expect(catalog.searchCalls, isEmpty);
      expect(viewModel.state.results.map((e) => e.title), ['ID作品']);

      await viewModel.search('ID: 1984', asKeyword: true);

      expect(viewModel.state.idQuery, isNull);
      expect(catalog.searchCalls, hasLength(1));
      expect(viewModel.state.results.map((e) => e.title), ['关键词作品']);
    });
  });

  group('history persistence', () {
    test('adds, deduplicates, removes, and clears search history', () async {
      catalog.onSearchTabs = (query, {tabType, offset}) async => [
        SearchTab(title: '综合', items: const [], hasMore: false),
      ];

      await viewModel.search('修仙');
      await viewModel.search('悬疑');
      await viewModel.search('修仙');
      await _flushAsync();

      expect(viewModel.state.history, ['修仙', '悬疑']);
      expect(prefs.history, ['修仙', '悬疑']);

      await viewModel.removeHistory('悬疑');
      expect(viewModel.state.history, ['修仙']);
      expect(prefs.history, ['修仙']);

      await viewModel.clearHistory();
      expect(viewModel.state.history, isEmpty);
      expect(prefs.history, isEmpty);
    });
  });

  group('suggestions & debouncing', () {
    test('fetches suggestions after debounce and ignores stale drafts', () async {
      final firstSuggest = Completer<List<SearchSuggestion>>();
      catalog.onSuggestions = (query) {
        if (query == '修') return firstSuggest.future;
        return Future.value(const [SearchSuggestion(text: '修仙奇缘')]);
      };

      viewModel.onDraftChanged('修');
      await _flushAsync();
      viewModel.onDraftChanged('修仙');
      await _flushAsync();

      expect(viewModel.state.showSuggestions, isTrue);
      expect(viewModel.state.suggestions.map((s) => s.text), ['修仙奇缘']);

      firstSuggest.complete(const [SearchSuggestion(text: '过期联想')]);
      await _flushAsync();

      expect(viewModel.state.suggestions.map((s) => s.text), ['修仙奇缘']);
    });

    test('clearing draft returns to history discovery mode', () async {
      catalog.onSearchTabs = (query, {tabType, offset}) async => [
        SearchTab(title: '综合', items: [_book('1', '书')], hasMore: false),
      ];
      await viewModel.search('测试');
      expect(viewModel.state.query, '测试');

      viewModel.onDraftChanged('   ');

      expect(viewModel.state.query, isEmpty);
      expect(viewModel.state.results, isEmpty);
      expect(viewModel.state.showSuggestions, isFalse);
    });
  });

  group('Shuqi source switching', () {
    test('switches to Shuqi, deduplicates results, and restores Fanqie tab', () async {
      catalog.onSearchTabs = (query, {tabType, offset}) async => [
        SearchTab(
          title: tabType == 3 ? '书籍' : '综合',
          items: [_book('fq-$tabType', '番茄结果')],
          hasMore: false,
        ),
      ];
      catalog.onShuqiSearch = (query) async => {
        'data': [
          {
            'bookId': '34078',
            'name': '书旗作品',
            'author': '忘语',
            'coverUrl': '',
            'intro': '',
          },
          {
            'bookId': '34078',
            'name': '书旗作品（重复）',
            'author': '忘语',
            'coverUrl': '',
            'intro': '',
          },
        ],
      };

      viewModel.selectTab(1); // book tab
      await viewModel.search('仙侠');
      expect(viewModel.state.selectedTabIndex, 1);

      viewModel.selectSource(SearchSource.shuqi);
      await _flushAsync();

      expect(viewModel.state.isShuqi, isTrue);
      expect(viewModel.state.selectedTabIndex, 0);
      expect(viewModel.state.shuqiResults.map((e) => e.title), ['书旗作品']);
      expect(viewModel.state.results.map((e) => e.title), ['书旗作品']);
      expect(viewModel.state.hasMore, isFalse);
      expect(viewModel.state.filtersEnabled, isFalse);

      viewModel.selectSource(SearchSource.fanqie);
      await _flushAsync();

      expect(viewModel.state.isShuqi, isFalse);
      expect(viewModel.state.selectedTabIndex, 1);
      expect(viewModel.state.results.map((e) => e.id), ['fq-3']);
    });
  });

  group('filters, layout & error handling', () {
    test('filters loaded results by rating and secondary filters', () async {
      catalog.onSearchTabs = (query, {tabType, offset}) async => [
        SearchTab(
          title: '综合',
          items: [
            _book('low', '低分', score: 8.1, creationStatus: 1, wordNumber: 500000),
            _book('high', '高分完结', score: 9.3, creationStatus: 0, wordNumber: 2000000),
          ],
          hasMore: false,
        ),
      ];

      await viewModel.search('测试');
      expect(viewModel.state.filteredResults, hasLength(2));

      final scoreSaved = await viewModel.selectMinimumScore(9.0);
      expect(scoreSaved, isTrue);
      expect(viewModel.state.filteredResults.map((e) => e.id), ['high']);

      viewModel.setFilters(const SearchFilters(status: 1)); // 连载中
      expect(viewModel.state.filteredResults, isEmpty);
      expect(viewModel.state.emptyMessage(), '已加载结果中暂无符合筛选的作品');

      await viewModel.clearLoadedFilters();
      expect(viewModel.state.minimumScore, 0);
      expect(viewModel.state.filters.isActive, isFalse);
      expect(viewModel.state.filteredResults, hasLength(2));
    });

    test('reports failed layout/score saves without losing in-memory choice', () async {
      prefs.failSaves = true;

      final layoutSaved = await viewModel.toggleLayout();
      final scoreSaved = await viewModel.selectMinimumScore(8.0);

      expect(layoutSaved, isFalse);
      expect(scoreSaved, isFalse);
      expect(viewModel.state.listView, isFalse);
      expect(viewModel.state.minimumScore, 8.0);
    });

    test('surfaces search and Shuqi errors and retries via loadMore', () async {
      var attempts = 0;
      catalog.onSearchTabs = (query, {tabType, offset}) async {
        attempts++;
        if (attempts == 1) throw Exception('network timeout');
        return [
          SearchTab(title: '综合', items: [_book('ok', '重试成功')], hasMore: false),
        ];
      };

      await viewModel.search('重试');
      expect(viewModel.state.error, isNotNull);
      expect(viewModel.state.isSearching, isFalse);

      await viewModel.loadMore();
      expect(viewModel.state.error, isNull);
      expect(viewModel.state.results.map((e) => e.title), ['重试成功']);

      var shuqiAttempts = 0;
      catalog.onShuqiSearch = (query) async {
        shuqiAttempts++;
        if (shuqiAttempts == 1) throw Exception('shuqi down');
        return {
          'data': [
            {'bookId': '9', 'name': '书旗重试成功', 'author': '作者'},
          ],
        };
      };

      viewModel.selectSource(SearchSource.shuqi);
      await _flushAsync();
      expect(viewModel.state.error, isNotNull);

      await viewModel.loadMore();
      expect(viewModel.state.error, isNull);
      expect(viewModel.state.shuqiResults.map((e) => e.title), ['书旗重试成功']);
    });
  });
}

Future<void> _flushAsync() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

MediaItem _book(
  String id,
  String title, {
  double? score,
  int creationStatus = -1,
  int wordNumber = 0,
}) => MediaItem(
  id: id,
  title: title,
  cover: '',
  author: '作者',
  badge: '',
  ep: '',
  kind: 'book',
  score: score,
  creationStatus: creationStatus,
  wordNumber: wordNumber,
);

MediaItem _manga(String id, String title) => MediaItem(
  id: id,
  title: title,
  cover: '',
  author: '漫画家',
  badge: '',
  ep: '',
  kind: 'manga',
);

class _FakeCatalogRepository implements CatalogRepository {
  final List<(String, int?, int?)> searchCalls = [];
  final List<String> idLookupCalls = [];
  int cancelledRequests = 0;

  HotSearch hotSearchResponse = HotSearch.empty;
  Future<List<SearchTab>> Function(String query, {int? tabType, int? offset})?
  onSearchTabs;
  Future<MediaItem?> Function(String id)? onLookupById;
  Future<List<SearchSuggestion>> Function(String query)? onSuggestions;
  Future<Map<String, dynamic>> Function(String query)? onShuqiSearch;

  @override
  Future<T> withCancellation<T>(
    BackendRequest request,
    Future<T> Function() body,
  ) {
    request.register(() => cancelledRequests++);
    return body();
  }

  @override
  Future<List<SearchTab>> searchTabs(
    String query, {
    int page = 1,
    int? tabType,
    int? offset,
  }) async {
    searchCalls.add((query, tabType, offset));
    return onSearchTabs?.call(query, tabType: tabType, offset: offset) ??
        const [];
  }

  @override
  Future<MediaItem?> lookupMediaById(String input) async {
    idLookupCalls.add(input);
    return onLookupById?.call(input);
  }

  @override
  Future<List<SearchSuggestion>> searchSuggestions(String query) async =>
      onSuggestions?.call(query) ?? const [];

  @override
  Future<HotSearch> hotSearch() async => hotSearchResponse;

  @override
  Future<Map<String, dynamic>> shuqiSearch(String key) async =>
      onShuqiSearch?.call(key) ?? const {'data': <dynamic>[]};

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakePreferencesRepository implements AppPreferencesRepository {
  List<String> history = <String>[];
  bool? savedListView;
  double? savedMinimumScore;
  bool failSaves = false;
  Completer<bool?>? listViewLoadCompleter;

  @override
  Future<List<String>> loadSearchHistory() async => List.unmodifiable(history);

  @override
  Future<List<String>> addSearchHistory(String query) async {
    history = [query, ...history.where((e) => e != query)];
    return List.unmodifiable(history);
  }

  @override
  Future<List<String>> removeSearchHistory(String query) async {
    history = history.where((e) => e != query).toList();
    return List.unmodifiable(history);
  }

  @override
  Future<void> clearSearchHistory() async {
    history = <String>[];
  }

  @override
  Future<bool?> loadSearchListView() =>
      listViewLoadCompleter?.future ?? Future.value(savedListView);

  @override
  Future<bool> saveSearchListView(bool listView) async {
    if (failSaves) return false;
    savedListView = listView;
    return true;
  }

  @override
  Future<double?> loadSearchMinimumScore() async => savedMinimumScore;

  @override
  Future<bool> saveSearchMinimumScore(double score) async {
    if (failSaves) return false;
    savedMinimumScore = score;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
