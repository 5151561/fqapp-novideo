import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/home_cell.dart';
import 'package:fqapp/models/homepage_page.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/models/search_discovery.dart';
import 'package:fqapp/models/shelf_view_state.dart';
import 'package:fqapp/pages/home_provider.dart';
import 'package:fqapp/services/ai_reading/ai_client.dart';
import 'package:fqapp/services/chapter_cache_store.dart';
import 'package:fqapp/services/search_filters.dart';
import 'package:fqapp/ui/features/search/view_models/search_view_model.dart';
import 'package:fqapp/ui/features/shelf/view_models/shelf_view_model.dart';
import 'package:http/http.dart' as http;

MediaItem _item(String id) => MediaItem(
  id: id,
  title: 'Book $id',
  cover: '',
  author: 'Author',
  badge: '',
  ep: '',
  kind: 'book',
);

class _SpyHttpClient extends http.BaseClient {
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    throw UnimplementedError();
  }

  @override
  void close() {
    closed = true;
    super.close();
  }
}

void main() {
  group('HomeState equality', () {
    test('equal states with distinct list instances compare equal', () {
      final item = _item('1');
      final cell = HomeCell(
        showType: 1,
        name: '推荐',
        id: 'c1',
        style: const {},
        items: [item],
        children: const [],
      );
      final a = HomeState(
        items: [item],
        cells: [cell],
        cellsTabIndex: 1,
        tabs: const [HomeTabItem(type: 2, title: '推荐')],
        tabIndex: 1,
        isLoading: false,
        isLoadMore: true,
        hasMore: true,
        error: null,
      );
      final b = HomeState(
        items: [item],
        cells: [cell],
        cellsTabIndex: 1,
        tabs: const [HomeTabItem(type: 2, title: '推荐')],
        tabIndex: 1,
        isLoading: false,
        isLoadMore: true,
        hasMore: true,
        error: null,
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a.copyWith(), equals(a));
    });

    test('states differing in any field are not equal', () {
      const base = HomeState();
      expect(base, isNot(equals(base.copyWith(tabIndex: 2))));
      expect(base, isNot(equals(base.copyWith(isLoading: true))));
      expect(base, isNot(equals(base.copyWith(isLoadMore: true))));
      expect(base, isNot(equals(base.copyWith(hasMore: false))));
      expect(base, isNot(equals(base.copyWith(cellsTabIndex: 0))));
      expect(base, isNot(equals(base.copyWith(error: 'network'))));
      expect(base, isNot(equals(base.copyWith(items: [_item('1')]))));
      expect(
        base,
        isNot(
          equals(
            base.copyWith(tabs: const [HomeTabItem(type: 2, title: '小说')]),
          ),
        ),
      );
    });
  });

  group('ShelfState equality', () {
    test('equal states with distinct lists, sets, and maps compare equal', () {
      final entry = ShelfEntry(
        item: _item('10'),
        contentId: '10',
        addedAt: 1000,
      );
      final cached = CachedBookSummary(
        CachedBook(id: '10', title: 'Book 10', cover: '', chapters: const []),
        const ChapterCacheStats(chapterCount: 5, byteCount: 1024),
      );
      final a = ShelfState(
        activeTab: 1,
        shelfEntries: [entry],
        recentEntries: [entry],
        cachedEntries: [cached],
        cachedContentKeys: const {'a', 'b'},
        cacheScanComplete: true,
        groups: const {'g1': '想读', 'g2': '在读'},
        selectedGroupId: 'g1',
        sort: ShelfSort.title,
        readingFilter: ShelfReadingFilter.reading,
        sourceFilter: ShelfSourceFilter.online,
        kindFilter: 'book',
        layoutMode: ShelfLayoutMode.list,
        editMode: true,
        selectedIds: const {'k1', 'k2'},
        todayMinutes: 42,
      );
      final b = ShelfState(
        activeTab: 1,
        shelfEntries: [entry],
        recentEntries: [entry],
        cachedEntries: [cached],
        // Reversed insertion order for set & map to verify unordered hashing.
        cachedContentKeys: const {'b', 'a'},
        cacheScanComplete: true,
        groups: const {'g2': '在读', 'g1': '想读'},
        selectedGroupId: 'g1',
        sort: ShelfSort.title,
        readingFilter: ShelfReadingFilter.reading,
        sourceFilter: ShelfSourceFilter.online,
        kindFilter: 'book',
        layoutMode: ShelfLayoutMode.list,
        editMode: true,
        selectedIds: const {'k2', 'k1'},
        todayMinutes: 42,
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a.copyWith(), equals(a));
    });

    test('states differing in scalar or collection fields are not equal', () {
      const base = ShelfState();
      expect(base, isNot(equals(base.copyWith(activeTab: 2))));
      expect(base, isNot(equals(base.copyWith(cacheScanComplete: true))));
      expect(base, isNot(equals(base.copyWith(cacheScanFailed: true))));
      expect(base, isNot(equals(base.copyWith(groups: const {'g1': '想读'}))));
      expect(base, isNot(equals(base.copyWith(selectedIds: const {'book:1'}))));
      expect(base, isNot(equals(base.copyWith(kindFilter: 'manga'))));
      expect(base, isNot(equals(base.copyWith(todayMinutes: 5))));
      expect(base, isNot(equals(base.copyWith(isRefreshing: true))));
      expect(base, isNot(equals(base.copyWith(error: 'err'))));
    });
  });

  group('SearchState equality', () {
    test('equal states with distinct collections and feeds compare equal', () {
      final item = _item('20');
      const suggestion = SearchSuggestion(text: '三体');
      final a = SearchState(
        query: '三体',
        draft: '三体',
        source: SearchSource.fanqie,
        history: const ['三体', '球状闪电'],
        historyLoading: false,
        suggestions: const [suggestion],
        hotSearch: HotSearch.empty,
        searchTabs: SearchCategory.values,
        selectedTabIndex: 1,
        feeds: [
          SearchFeedSnapshot(
            items: [item],
            seenKeys: const {'book:20', 'book:21'},
            initialized: true,
            hasMore: true,
            nextOffset: 10,
          ),
        ],
        shuqiResults: [item],
        filters: const SearchFilters(status: 0, wordCount: 2, tag: '科幻'),
        minimumScore: 8.5,
        listView: false,
        requestGeneration: 3,
        paginationCheckGeneration: 1,
      );
      final b = SearchState(
        query: '三体',
        draft: '三体',
        source: SearchSource.fanqie,
        history: ['三体', '球状闪电'],
        historyLoading: false,
        suggestions: [suggestion],
        hotSearch: HotSearch.empty,
        searchTabs: List<SearchCategory>.of(SearchCategory.values),
        selectedTabIndex: 1,
        feeds: [
          SearchFeedSnapshot(
            items: [item],
            seenKeys: const {'book:21', 'book:20'},
            initialized: true,
            hasMore: true,
            nextOffset: 10,
          ),
        ],
        shuqiResults: [item],
        // Construct non-const SearchFilters via copyWith to verify value equality.
        filters: const SearchFilters().copyWith(
          status: 0,
          wordCount: 2,
          tag: '科幻',
        ),
        minimumScore: 8.5,
        listView: false,
        requestGeneration: 3,
        paginationCheckGeneration: 1,
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a.copyWith(), equals(a));
    });

    test('states differing in any field are not equal', () {
      final base = SearchState.initial();
      expect(base, equals(SearchState.initial()));
      expect(base, isNot(equals(base.copyWith(query: 'x'))));
      expect(base, isNot(equals(base.copyWith(draft: 'x'))));
      expect(base, isNot(equals(base.copyWith(idQuery: '123'))));
      expect(base, isNot(equals(base.copyWith(source: SearchSource.shuqi))));
      expect(base, isNot(equals(base.copyWith(history: const ['a']))));
      expect(base, isNot(equals(base.copyWith(selectedTabIndex: 1))));
      expect(
        base,
        isNot(equals(base.copyWith(filters: const SearchFilters(status: 1)))),
      );
      expect(base, isNot(equals(base.copyWith(minimumScore: 9))));
      expect(base, isNot(equals(base.copyWith(listView: false))));
      expect(base, isNot(equals(base.copyWith(requestGeneration: 1))));
      expect(
        base,
        isNot(
          equals(
            base.copyWith(
              feeds: const [
                SearchFeedSnapshot(loading: true),
                SearchFeedSnapshot(),
                SearchFeedSnapshot(),
              ],
            ),
          ),
        ),
      );
    });
  });

  group('AiChatCompletionsClient.close', () {
    test('does not close an injected http.Client', () {
      final spy = _SpyHttpClient();
      final client = AiChatCompletionsClient(client: spy);
      client.close();
      expect(spy.closed, isFalse);
    });

    test('closes an owned default http.Client cleanly', () {
      final client = AiChatCompletionsClient();
      expect(client.close, returnsNormally);
    });
  });
}
