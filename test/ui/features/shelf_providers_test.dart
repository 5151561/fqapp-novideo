import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/app/providers.dart';
import 'package:fqapp/data/repositories/repositories.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/models/shelf_categories.dart';
import 'package:fqapp/models/shelf_view_state.dart';
import 'package:fqapp/services/cached_library.dart';
import 'package:fqapp/services/chapter_cache_store.dart';
import 'package:fqapp/services/connectivity_status.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:fqapp/ui/features/shelf/shelf.dart';

import '../../support/book_detail_fakes.dart';
import '../../support/fakes.dart';

void main() {
  group('shelfViewModelProvider & shelfStateProvider', () {
    late _InMemoryShelfRepo shelfRepo;
    late _InMemoryHistoryRepo historyRepo;
    late _InMemoryCacheRepo cacheRepo;
    late _InMemoryPrefsRepo prefsRepo;
    late _InMemoryViewPrefs viewPrefs;

    setUp(() {
      shelfRepo = _InMemoryShelfRepo();
      historyRepo = _InMemoryHistoryRepo();
      cacheRepo = _InMemoryCacheRepo();
      prefsRepo = _InMemoryPrefsRepo();
      viewPrefs = _InMemoryViewPrefs();
    });

    ProviderContainer createContainer({
      ChapterCache? cacheOverride,
      Future<ConnectivityView> Function()? connectivity,
      Future<int> Function(String)? chapterCountLoader,
      Duration? updateCheckInterval,
    }) {
      return ProviderContainer(
        overrides: [
          shelfRepositoryProvider.overrideWithValue(shelfRepo),
          readingHistoryRepositoryProvider.overrideWithValue(historyRepo),
          chapterCacheRepositoryProvider.overrideWithValue(cacheRepo),
          catalogRepositoryProvider.overrideWithValue(
            FakeBookDetailCatalogRepository(),
          ),
          preferencesRepositoryProvider.overrideWithValue(prefsRepo),
          shelfViewPreferencesProvider.overrideWithValue(viewPrefs),
          if (cacheOverride != null)
            shelfChapterCacheProvider.overrideWithValue(cacheOverride),
          shelfConnectivityProvider.overrideWithValue(
            connectivity ?? () async => (online: false, metered: false),
          ),
          if (chapterCountLoader != null)
            shelfChapterCountLoaderProvider.overrideWithValue(
              chapterCountLoader,
            ),
          if (updateCheckInterval != null)
            shelfUpdateCheckIntervalProvider.overrideWithValue(
              updateCheckInterval,
            ),
        ],
      );
    }

    test(
      'constructs ShelfViewModel from Riverpod providers, initializes, and exposes reactive ShelfState',
      () async {
        shelfRepo.seedRecords([
          ShelfRecord(item: _book('b1', '第一本'), addedAt: DateTime(2026, 12, 1)),
        ]);
        final container = createContainer(
          updateCheckInterval: const Duration(minutes: 5),
        );
        addTearDown(container.dispose);

        final sub = container.listen(shelfStateProvider, (_, _) {});
        final vm = container.read(shelfViewModelProvider);
        expect(vm.updateCheckInterval, const Duration(minutes: 5));

        vm.setVisible(true);
        await Future<void>.delayed(Duration.zero);

        expect(viewPrefs.loaded, isTrue);
        expect(prefsRepo.bookOpenLoaded, isTrue);
        expect(shelfRepo.layoutLoaded, isTrue);

        final state = container.read(shelfStateProvider);
        expect(state.shelfEntries, hasLength(1));
        expect(state.shelfEntries.single.item.title, '第一本');
        expect(state.cacheScanComplete, isTrue);

        // Selector notifications fire only when selected slice changes.
        final observedTabs = <int>[];
        container.listen<int>(
          shelfStateProvider.select((s) => s.activeTab),
          (_, next) => observedTabs.add(next),
        );

        vm.selectTab(ShelfState.historyTabIndex);
        expect(container.read(shelfStateProvider).activeTab, 1);
        expect(observedTabs, [1]);

        vm.setKindFilter('book');
        expect(container.read(shelfStateProvider).kindFilter, 'book');
        expect(observedTabs, [1]);

        sub.close();
      },
    );

    test('disposes ShelfViewModel via ref.onDispose when container closes', () {
      final container = createContainer();
      final sub = container.listen(shelfStateProvider, (_, _) {});
      final vm = container.read(shelfViewModelProvider);
      expect(shelfRepo.shelfListeners, greaterThan(0));

      sub.close();
      container.dispose();

      expect(shelfRepo.shelfListeners, 0);
      expect(() => vm.addListener(() {}), throwsStateError);
    });

    test('shelfStateProvider tracks an overridden shelfViewModelProvider', () {
      final customVm = ShelfViewModel(
        shelfRepository: shelfRepo,
        readingHistoryRepository: historyRepo,
        chapterCacheRepository: cacheRepo,
        catalogRepository: FakeBookDetailCatalogRepository(),
        connectivity: () async => (online: false, metered: false),
      );
      addTearDown(customVm.dispose);

      final container = ProviderContainer(
        overrides: [shelfViewModelProvider.overrideWithValue(customVm)],
      );
      addTearDown(container.dispose);

      final sub = container.listen(shelfStateProvider, (_, _) {});
      expect(container.read(shelfStateProvider).activeTab, 0);

      customVm.selectTab(ShelfState.cachedTabIndex);
      expect(
        container.read(shelfStateProvider).activeTab,
        ShelfState.cachedTabIndex,
      );

      sub.close();
    });

    test(
      'cachedLibraryProvider picks up ChapterCacheStore override and supports direct override',
      () {
        final store = _FakeChapterCacheStore();
        final container1 = ProviderContainer(
          overrides: [shelfChapterCacheProvider.overrideWithValue(store)],
        );
        addTearDown(container1.dispose);
        expect(container1.read(cachedLibraryProvider).novels, same(store));

        final direct = CachedLibrary(novels: store);
        final container2 = ProviderContainer(
          overrides: [cachedLibraryProvider.overrideWithValue(direct)],
        );
        addTearDown(container2.dispose);
        expect(container2.read(cachedLibraryProvider), same(direct));
      },
    );

    test(
      'chapterCountLoader override participates in refreshUpdates',
      () async {
        shelfRepo.seedRecords([
          ShelfRecord(item: _book('u1', '连载中'), addedAt: DateTime(2026, 12, 1)),
        ]);
        var checkedId = '';
        final container = createContainer(
          cacheOverride: MemoryChapterCache(),
          updateCheckInterval: Duration.zero,
          connectivity: () async => (online: true, metered: false),
          chapterCountLoader: (id) async {
            checkedId = id;
            return 42;
          },
        );
        addTearDown(container.dispose);

        final sub = container.listen(shelfStateProvider, (_, _) {});
        final vm = container.read(shelfViewModelProvider);
        vm.setVisible(true);
        await vm.refreshUpdates(force: true);

        expect(checkedId, 'u1');
        expect(
          container
              .read(shelfStateProvider)
              .shelfEntries
              .single
              .latestChapterCount,
          42,
        );
        sub.close();
      },
    );
  });
}

MediaItem _book(String id, String title) => MediaItem(
  id: id,
  title: title,
  cover: '',
  author: '测试作者',
  badge: '',
  ep: '10',
  kind: 'book',
);

class _TrackingNotifier extends ValueNotifier<int> {
  _TrackingNotifier() : super(0);

  int listenerCount = 0;

  @override
  void addListener(VoidCallback listener) {
    listenerCount++;
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    listenerCount--;
    super.removeListener(listener);
  }
}

class _InMemoryShelfRepo implements ShelfRepository {
  final _shelfRevision = _TrackingNotifier();
  final _groupsRevision = ValueNotifier<int>(0);
  final _layoutRevision = ChangeNotifier();
  final List<ShelfRecord> _records = [];
  ShelfLayoutMode _layoutMode = ShelfLayoutMode.grid;
  bool layoutLoaded = false;

  int get shelfListeners => _shelfRevision.listenerCount;

  void seedRecords(List<ShelfRecord> records) {
    _records
      ..clear()
      ..addAll(records);
  }

  @override
  bool get isReady => true;

  @override
  bool get isGroupsReady => true;

  @override
  ValueListenable<int> get shelfListenable => _shelfRevision;

  @override
  ValueListenable<int> get groupsListenable => _groupsRevision;

  @override
  Listenable get layoutListenable => _layoutRevision;

  @override
  List<ShelfRecord> records() => List.unmodifiable(_records);

  @override
  Map<String, String> get groups => const {};

  @override
  String groupOfKey(String contentKey) => ShelfCategory.unfiled;

  @override
  String groupNameOf(String category) => '全部书籍';

  @override
  String? resolveCategory(String category) => ShelfCategory.all;

  @override
  ShelfLayoutMode get layoutMode => _layoutMode;

  @override
  Future<void> loadLayout() async {
    layoutLoaded = true;
  }

  @override
  Future<void> setLayoutMode(ShelfLayoutMode mode) async {
    _layoutMode = mode;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _InMemoryHistoryRepo implements ReadingHistoryRepository {
  final _changes = ValueNotifier<int>(0);
  final _readTimeChanges = ValueNotifier<int>(0);

  @override
  Listenable? get historyListenable => _changes;

  @override
  Listenable? get readTimeListenable => _readTimeChanges;

  @override
  List<Map<String, dynamic>> historySnapshot() => const [];

  @override
  Map<String, Map<String, double>> readTimeSnapshot() => const {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _InMemoryCacheRepo implements ChapterCacheRepository {
  @override
  Future<List<CachedBookSummary>> books() async => const [];

  @override
  Future<CachedBook?> savedCatalogue(String bookId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _InMemoryPrefsRepo implements AppPreferencesRepository {
  final ValueNotifier<bool> _directReader = ValueNotifier<bool>(false);
  bool bookOpenLoaded = false;

  @override
  ValueListenable<bool> get shelfDirectReaderListenable => _directReader;

  @override
  bool get hapticsEnabled => false;

  @override
  Future<void> loadBookOpenPreferences() async {
    bookOpenLoaded = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _InMemoryViewPrefs extends ChangeNotifier
    implements ShelfViewPreferencesAdapter {
  bool loaded = false;
  ShelfSort _sort = ShelfSort.recentRead;
  ShelfReadingFilter _filter = ShelfReadingFilter.all;
  ShelfSourceFilter _source = ShelfSourceFilter.all;
  final Map<ShelfTabScope, String> _categories = {};

  @override
  Listenable get listenable => this;

  @override
  ShelfSort get sort => _sort;

  @override
  ShelfReadingFilter get filter => _filter;

  @override
  ShelfSourceFilter get source => _source;

  @override
  String categoryOf(ShelfTabScope scope) =>
      _categories[scope] ?? ShelfCategory.all;

  @override
  Future<void> load() async {
    loaded = true;
  }

  @override
  Future<void> setSort(ShelfSort value) async {
    _sort = value;
    notifyListeners();
  }

  @override
  Future<void> setFilter(ShelfReadingFilter value) async {
    _filter = value;
    notifyListeners();
  }

  @override
  Future<void> setSource(ShelfSourceFilter value) async {
    _source = value;
    notifyListeners();
  }

  @override
  Future<void> setCategoryOf(ShelfTabScope scope, String value) async {
    _categories[scope] = value;
    notifyListeners();
  }
}

class _FakeChapterCacheStore extends ChapterCacheStore {}
