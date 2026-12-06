import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/app/providers.dart';
import 'package:fqapp/data/repositories/repositories.dart';
import 'package:fqapp/models/home_cell.dart';
import 'package:fqapp/models/homepage_page.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/models/ugc_story.dart';
import 'package:fqapp/pages/home_provider.dart';
import 'package:fqapp/pages/ugc_story_provider.dart';
import 'package:fqapp/services/backend_transport.dart';
import 'package:fqapp/services/chapter_cache_store.dart';
import 'package:fqapp/services/eink_refresh.dart';
import 'package:fqapp/services/home_feed_cache.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/reader_preferences.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:fqapp/services/tablet_preferences.dart';
import 'package:fqapp/services/volume_key.dart';

MediaItem _book(String id, {String title = '', String kind = 'book'}) =>
    MediaItem(
      id: id,
      title: title.isEmpty ? 'Book $id' : title,
      cover: '',
      author: 'Author',
      badge: '',
      ep: '',
      kind: kind,
    );

UgcStoryItem _ugc(String postId, {String title = ''}) => UgcStoryItem(
  postId: postId,
  relatedBookId: 'book_$postId',
  relatedChapterId: 'chap_$postId',
  title: title.isEmpty ? 'Story $postId' : title,
  author: 'Short Author',
);

/// Minimal fake [CatalogRepository] backed purely by in-memory state.
class _FakeCatalogRepository implements CatalogRepository {
  final Map<int, HomeFeedSnapshot> snapshots = {};
  final List<int> savedSnapshotTabs = [];
  final List<({int tabType, int offset, String? sessionId, int? tabIndex})>
  homepageRequests = [];
  final List<({String query, int page, int? tabType, int? offset})>
  searchRequests = [];
  final List<({int offset, String? sessionId})> ugcRequests = [];
  int cancellationWraps = 0;

  Future<HomepagePage> Function({
    int tabType,
    int offset,
    String? sessionId,
    int? tabIndex,
    int? lastTabIndex,
  })?
  onHomepagePage;

  Future<List<SearchTab>> Function(
    String query, {
    int page,
    int? tabType,
    int? offset,
  })?
  onSearchTabs;

  Future<UgcStoryPage> Function({int offset, String? sessionId})? onUgcStories;

  @override
  Future<T> withCancellation<T>(
    BackendRequest request,
    Future<T> Function() body,
  ) {
    cancellationWraps++;
    if (request.isCancelled) {
      return Future<T>.error(BackendRequestAborted('请求已取消'));
    }
    return body();
  }

  @override
  Future<HomepagePage> fetchHomepagePage({
    int tabType = 2,
    int offset = 0,
    String? sessionId,
    int? tabIndex,
    int? lastTabIndex,
  }) async {
    homepageRequests.add((
      tabType: tabType,
      offset: offset,
      sessionId: sessionId,
      tabIndex: tabIndex,
    ));
    final handler = onHomepagePage;
    if (handler != null) {
      return handler(
        tabType: tabType,
        offset: offset,
        sessionId: sessionId,
        tabIndex: tabIndex,
        lastTabIndex: lastTabIndex,
      );
    }
    return const HomepagePage(items: [], nextOffset: null, sessionId: null);
  }

  @override
  HomeFeedSnapshot? loadHomeFeedSnapshot(int tabIndex) => snapshots[tabIndex];

  @override
  Future<void> saveHomeFeedSnapshot(
    int tabIndex,
    List<MediaItem> items, {
    required bool hasMore,
    List<HomeCell> cells = const [],
  }) async {
    savedSnapshotTabs.add(tabIndex);
    snapshots[tabIndex] = HomeFeedSnapshot(
      items: List.unmodifiable(items),
      cells: List.unmodifiable(cells),
      hasMore: hasMore,
      savedAt: DateTime.now(),
    );
  }

  @override
  Future<List<SearchTab>> searchTabs(
    String query, {
    int page = 1,
    int? tabType,
    int? offset,
  }) async {
    searchRequests.add((
      query: query,
      page: page,
      tabType: tabType,
      offset: offset,
    ));
    final handler = onSearchTabs;
    if (handler != null) {
      return handler(query, page: page, tabType: tabType, offset: offset);
    }
    return const [];
  }

  @override
  Future<UgcStoryPage> ugcStories({int offset = 0, String? sessionId}) async {
    ugcRequests.add((offset: offset, sessionId: sessionId));
    final handler = onUgcStories;
    if (handler != null) {
      return handler(offset: offset, sessionId: sessionId);
    }
    return const UgcStoryPage(
      items: [],
      nextOffset: null,
      sessionId: null,
      hasMore: false,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeShelfRepository implements ShelfRepository {
  final List<ShelfRecord> _records = [];
  final ValueNotifier<int> _shelfRev = ValueNotifier(0);
  final ValueNotifier<int> _groupsRev = ValueNotifier(0);
  final ValueNotifier<int> _layoutRev = ValueNotifier(0);
  ShelfLayoutMode _layoutMode = ShelfLayoutMode.grid;

  @override
  bool get isReady => true;

  @override
  bool get isGroupsReady => true;

  @override
  ValueListenable<int> get shelfListenable => _shelfRev;

  @override
  ValueListenable<int> get groupsListenable => _groupsRev;

  @override
  Listenable get layoutListenable => _layoutRev;

  @override
  List<ShelfRecord> records() => List.unmodifiable(_records);

  @override
  bool containsItem(MediaItem item) =>
      _records.any((record) => record.item.id == item.id);

  @override
  Future<void> add(MediaItem item) async {
    _records.add(ShelfRecord(item: item, addedAt: DateTime.now()));
    _shelfRev.value++;
  }

  @override
  ShelfLayoutMode get layoutMode => _layoutMode;

  @override
  Future<void> setLayoutMode(ShelfLayoutMode mode) async {
    _layoutMode = mode;
    _layoutRev.value++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeReadingHistoryRepository implements ReadingHistoryRepository {
  final Map<String, Map<String, dynamic>> _entries = {};
  final ValueNotifier<int> _historyRev = ValueNotifier(0);

  @override
  bool get isInitialized => true;

  @override
  Listenable? get historyListenable => _historyRev;

  @override
  List<Map<String, dynamic>> historySnapshot() =>
      List.unmodifiable(_entries.values);

  @override
  Future<Map<String, dynamic>?> historyEntry(String id) async => _entries[id];

  @override
  Future<void> addHistory(Map<String, dynamic> entry) async {
    _entries[entry['id'] as String] = Map<String, dynamic>.from(entry);
    _historyRev.value++;
  }

  @override
  Future<void> updateProgress(
    String id,
    int episode,
    double progress, {
    String? chapterId,
    double? position,
    double? maxScroll,
  }) async {
    final existing = _entries[id];
    if (existing == null) return;
    existing['episode'] = episode;
    existing['progress'] = progress;
    if (chapterId != null) existing['chapterId'] = chapterId;
    _historyRev.value++;
  }

  @override
  Future<void> accumulateReadTime(
    String bookId,
    String kind,
    double seconds, {
    DateTime? at,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeChapterCacheRepository implements ChapterCacheRepository {
  final Map<String, String> _chapters = {};
  final ValueNotifier<int> _changes = ValueNotifier(0);

  @override
  ValueListenable<int> get changes => _changes;

  @override
  int get chapterCapacity => 100;

  @override
  Future<String?> read({required String bookId, required String chapterId}) async =>
      _chapters['$bookId::$chapterId'];

  @override
  Future<void> write({
    required String bookId,
    required String chapterId,
    required String title,
    required String text,
    bool pinned = false,
  }) async {
    _chapters['$bookId::$chapterId'] = text;
    _changes.value++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePreferencesRepository implements AppPreferencesRepository {
  ReaderPreferences _readerPrefs = const ReaderPreferences();
  final ValueNotifier<bool> _tablet = ValueNotifier(false);
  final List<String> _history = [];

  @override
  Future<ReaderPreferences> loadReaderPreferences() async => _readerPrefs;

  @override
  Future<void> saveReaderPreferences(ReaderPreferences preferences) async {
    _readerPrefs = preferences;
  }

  @override
  ValueListenable<bool> get tabletModeListenable => _tablet;

  @override
  bool get tabletModeEnabled => _tablet.value;

  @override
  Future<void> setTabletModeEnabled(bool value) async {
    _tablet.value = value;
  }

  @override
  Future<List<String>> loadSearchHistory() async => List.unmodifiable(_history);

  @override
  Future<List<String>> addSearchHistory(String query) async {
    _history.insert(0, query);
    return List.unmodifiable(_history);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeEinkHardwareRepository implements EinkHardwareRepository {
  final ValueNotifier<int> _flash = ValueNotifier(0);
  final StreamController<int> _volume = StreamController<int>.broadcast();
  bool volumeEnabled = false;
  int fullRefreshCount = 0;

  @override
  Future<bool> isHardwareRefreshSupported() async => true;

  @override
  Future<String> vendorName() async => 'onyx';

  @override
  Future<bool> refreshHardwareIfSupported() async {
    fullRefreshCount++;
    return true;
  }

  @override
  Future<void> requestFullRefresh() async {
    fullRefreshCount++;
    _flash.value++;
  }

  @override
  ValueListenable<int> get flashRequestListenable => _flash;

  @override
  Stream<int> get volumeKeyDirections => _volume.stream;

  @override
  Future<void> setVolumeKeyEnabled(bool enabled) async {
    volumeEnabled = enabled;
  }

  void emitVolumeDirection(int direction) => _volume.add(direction);

  Future<void> dispose() => _volume.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingVolumeKeyService extends VolumeKeyService {
  void Function(int direction)? activeCallback;
  final List<bool> enabledCalls = [];

  @override
  void setOnVolumeKey(void Function(int direction)? callback) {
    activeCallback = callback;
  }

  @override
  Future<void> setEnabled(bool enabled) async {
    enabledCalls.add(enabled);
  }

  void dispatchKey(int direction) => activeCallback?.call(direction);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Riverpod DI container (lib/app/providers.dart)', () {
    test('wires all 6 data repositories and service providers cleanly', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(catalogRepositoryProvider), isA<ApiCatalogRepository>());
      expect(container.read(shelfRepositoryProvider), isA<HiveShelfRepository>());
      expect(
        container.read(readingHistoryRepositoryProvider),
        isA<HiveReadingHistoryRepository>(),
      );
      expect(
        container.read(chapterCacheRepositoryProvider),
        isA<HiveChapterCacheRepository>(),
      );
      expect(
        container.read(preferencesRepositoryProvider),
        isA<SharedPreferencesRepository>(),
      );
      expect(
        container.read(einkHardwareRepositoryProvider),
        isA<PlatformEinkHardwareRepository>(),
      );

      // Default service providers point to existing process singletons for
      // backwards-compatible incremental migration.
      expect(container.read(libraryStoreProvider), same(LibraryStore.instance));
      expect(container.read(shelfStoreProvider), same(ShelfStore.instance));
      expect(
        container.read(chapterCacheStoreProvider),
        same(ChapterCacheStore.instance),
      );
      expect(
        container.read(einkRefreshServiceProvider),
        same(EinkRefreshService.instance),
      );
      expect(
        container.read(volumeKeyServiceProvider),
        same(VolumeKeyService.instance),
      );
    });

    test(
      'supports full fake repository overrides without mutating global singletons',
      () async {
        final fakeCatalog = _FakeCatalogRepository();
        final fakeShelf = _FakeShelfRepository();
        final fakeHistory = _FakeReadingHistoryRepository();
        final fakeCache = _FakeChapterCacheRepository();
        final fakePrefs = _FakePreferencesRepository();
        final fakeEink = _FakeEinkHardwareRepository();
        addTearDown(fakeEink.dispose);

        final container = ProviderContainer(
          overrides: [
            catalogRepositoryProvider.overrideWithValue(fakeCatalog),
            shelfRepositoryProvider.overrideWithValue(fakeShelf),
            readingHistoryRepositoryProvider.overrideWithValue(fakeHistory),
            chapterCacheRepositoryProvider.overrideWithValue(fakeCache),
            preferencesRepositoryProvider.overrideWithValue(fakePrefs),
            einkHardwareRepositoryProvider.overrideWithValue(fakeEink),
          ],
        );
        addTearDown(container.dispose);

        // Shelf mutations stay strictly inside the fake repository.
        final item = _book('42', title: 'E-Ink Primer');
        await container.read(shelfRepositoryProvider).add(item);
        await container
            .read(shelfRepositoryProvider)
            .setLayoutMode(ShelfLayoutMode.list);
        expect(container.read(shelfRepositoryProvider).containsItem(item), isTrue);
        expect(
          container.read(shelfRepositoryProvider).layoutMode,
          ShelfLayoutMode.list,
        );
        expect(ShelfStore.instance.containsItem(item), isFalse);

        // Reading history mutations stay isolated.
        await container.read(readingHistoryRepositoryProvider).addHistory({
          'id': '42',
          'kind': 'book',
          'episode': 3,
          'progress': 0.5,
        });
        expect(
          (await container.read(readingHistoryRepositoryProvider).historyEntry('42'))?[
            'episode'
          ],
          3,
        );
        expect(LibraryStore.instance.isInitialized, isFalse);

        // Chapter cache stays isolated.
        await container.read(chapterCacheRepositoryProvider).write(
          bookId: '42',
          chapterId: 'c1',
          title: '第一章',
          text: '正文内容',
        );
        expect(
          await container
              .read(chapterCacheRepositoryProvider)
              .read(bookId: '42', chapterId: 'c1'),
          '正文内容',
        );

        // Preferences mutations do not leak to TabletPreferences.instance.
        await container
            .read(preferencesRepositoryProvider)
            .setTabletModeEnabled(true);
        await container
            .read(preferencesRepositoryProvider)
            .addSearchHistory('墨水屏');
        expect(
          container.read(preferencesRepositoryProvider).tabletModeEnabled,
          isTrue,
        );
        expect(TabletPreferences.instance.enabled.value, isFalse);
        expect(
          await container.read(preferencesRepositoryProvider).loadSearchHistory(),
          ['墨水屏'],
        );

        // E-Ink hardware interactions stay isolated.
        final directions = <int>[];
        final sub = container
            .read(einkHardwareRepositoryProvider)
            .volumeKeyDirections
            .listen(directions.add);
        addTearDown(sub.cancel);
        await container
            .read(einkHardwareRepositoryProvider)
            .setVolumeKeyEnabled(true);
        await container
            .read(einkHardwareRepositoryProvider)
            .requestFullRefresh();
        fakeEink.emitVolumeDirection(1);
        await Future<void>.delayed(Duration.zero);

        expect(fakeEink.volumeEnabled, isTrue);
        expect(fakeEink.fullRefreshCount, 1);
        expect(
          await container.read(einkHardwareRepositoryProvider).vendorName(),
          'onyx',
        );
        expect(directions, [1]);
        expect(EinkRefreshService.instance.flashRequest.value, 0);
      },
    );

    test(
      'PlatformEinkHardwareRepository attaches and detaches volume key stream cleanly',
      () async {
        final fakeVolume = _RecordingVolumeKeyService();
        final repo = PlatformEinkHardwareRepository(
          refreshService: EinkRefreshService(),
          volumeKeyService: fakeVolume,
        );

        // Before anyone listens, no callback is registered.
        expect(fakeVolume.activeCallback, isNull);

        final received = <int>[];
        final sub = repo.volumeKeyDirections.listen(received.add);
        expect(fakeVolume.activeCallback, isNotNull);

        fakeVolume.dispatchKey(1);
        fakeVolume.dispatchKey(-1);
        await Future<void>.delayed(Duration.zero);
        expect(received, [1, -1]);

        await sub.cancel();
        expect(fakeVolume.activeCallback, isNull);

        await repo.setVolumeKeyEnabled(true);
        expect(fakeVolume.enabledCalls, [true]);
        repo.dispose();
      },
    );
  });

  group('HomeNotifier DI via CatalogRepository', () {
    test(
      'seeds from cache snapshot, fetches page 1 + page 2, and saves snapshots via CatalogRepository',
      () async {
        final fakeCatalog = _FakeCatalogRepository();
        fakeCatalog.snapshots[0] = HomeFeedSnapshot(
          items: [_book('cached_1', title: 'Cached Book')],
          hasMore: true,
          savedAt: DateTime.now(),
        );
        fakeCatalog.onHomepagePage =
            ({
              int tabType = 2,
              int offset = 0,
              String? sessionId,
              int? tabIndex,
              int? lastTabIndex,
            }) async {
              if (offset == 0) {
                return HomepagePage(
                  items: [_book('live_1'), _book('live_2')],
                  nextOffset: 20,
                  sessionId: 'sess-1',
                  answeredTabType: tabType,
                  tabScoped: true,
                );
              }
              return HomepagePage(
                items: [_book('live_3')],
                nextOffset: 40,
                sessionId: 'sess-1',
                answeredTabType: tabType,
                tabScoped: true,
              );
            };

        final container = ProviderContainer(
          overrides: [catalogRepositoryProvider.overrideWithValue(fakeCatalog)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(homeProvider.notifier);

        // Observe the cached snapshot while the network load is in flight.
        final observedWhileLoading = <List<String>>[];
        final sub = container.listen(homeProvider, (prev, next) {
          if (next.isLoading) {
            observedWhileLoading.add([for (final item in next.items) item.id]);
          }
        });
        addTearDown(sub.close);

        await notifier.load();
        expect(observedWhileLoading, [
          ['cached_1'],
        ]);
        expect(
          container.read(homeProvider).items.map((item) => item.id).toList(),
          ['live_1', 'live_2'],
        );
        expect(fakeCatalog.cancellationWraps, 1);
        expect(fakeCatalog.savedSnapshotTabs, [0]);
        expect(
          fakeCatalog.snapshots[0]?.items.map((item) => item.id).toList(),
          ['live_1', 'live_2'],
        );

        // Paginate page 2 via the same overridden CatalogRepository.
        await notifier.loadMore();
        expect(
          container.read(homeProvider).items.map((item) => item.id).toList(),
          ['live_1', 'live_2', 'live_3'],
        );
        expect(fakeCatalog.homepageRequests.length, 2);
        expect(fakeCatalog.homepageRequests.last.offset, 20);
        expect(fakeCatalog.homepageRequests.last.sessionId, 'sess-1');
        expect(fakeCatalog.cancellationWraps, 2);
      },
    );

    test(
      'switches to manga tab and routes search through overridden CatalogRepository',
      () async {
        final fakeCatalog = _FakeCatalogRepository();
        fakeCatalog.onSearchTabs =
            (String query, {int page = 1, int? tabType, int? offset}) async => [
              SearchTab(
                title: '漫画',
                items: [_book('m1', kind: 'manga')],
                hasMore: false,
                nextOffset: null,
              ),
            ];

        final container = ProviderContainer(
          overrides: [catalogRepositoryProvider.overrideWithValue(fakeCatalog)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(homeProvider.notifier);
        notifier.selectTab(HomeNotifier.tabs.indexOf('漫画'));
        await Future<void>.delayed(const Duration(milliseconds: 10));

        final state = container.read(homeProvider);
        expect(state.tabIndex, HomeNotifier.tabs.indexOf('漫画'));
        expect(state.items.map((item) => item.id).toList(), ['m1']);
        expect(fakeCatalog.searchRequests.length, 1);
        expect(fakeCatalog.searchRequests.first.query, '漫画');
        expect(fakeCatalog.searchRequests.first.tabType, 8);
      },
    );
  });

  group('UgcStoriesNotifier DI via CatalogRepository', () {
    test(
      'fetches first page, paginates with server cursor, and retries errors via CatalogRepository',
      () async {
        final fakeCatalog = _FakeCatalogRepository();
        var failSecondPageOnce = true;
        fakeCatalog.onUgcStories = ({int offset = 0, String? sessionId}) async {
          if (offset == 0) {
            return UgcStoryPage(
              items: [_ugc('p1'), _ugc('p2')],
              nextOffset: 2,
              sessionId: 'ugc-sess-1',
              hasMore: true,
            );
          }
          if (failSecondPageOnce) {
            failSecondPageOnce = false;
            throw StateError('transient error');
          }
          return UgcStoryPage(
            items: [_ugc('p2'), _ugc('p3')],
            nextOffset: 4,
            sessionId: 'ugc-sess-2',
            hasMore: false,
          );
        };

        final container = ProviderContainer(
          overrides: [catalogRepositoryProvider.overrideWithValue(fakeCatalog)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(ugcStoriesProvider.notifier);
        await notifier.load();

        var state = container.read(ugcStoriesProvider);
        expect(state.items.map((item) => item.postId).toList(), ['p1', 'p2']);
        expect(state.hasMore, isTrue);
        expect(state.error, isNull);
        expect(fakeCatalog.cancellationWraps, 1);

        // First loadMore fails cleanly without losing loaded items.
        await notifier.loadMore();
        state = container.read(ugcStoriesProvider);
        expect(state.error, isNotNull);
        expect(state.hasMore, isFalse);
        expect(state.items.map((item) => item.postId).toList(), ['p1', 'p2']);

        // Retry replays the failed second page using the saved cursor and deduplicates p2.
        await notifier.retry();
        state = container.read(ugcStoriesProvider);
        expect(state.error, isNull);
        expect(state.hasMore, isFalse);
        expect(state.items.map((item) => item.postId).toList(), [
          'p1',
          'p2',
          'p3',
        ]);
        expect(fakeCatalog.ugcRequests.last.offset, 2);
        expect(fakeCatalog.ugcRequests.last.sessionId, 'ugc-sess-1');
        expect(fakeCatalog.cancellationWraps, 3);
      },
    );
  });
}
