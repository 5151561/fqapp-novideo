import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fqapp/data/repositories/catalog_repository.dart';
import 'package:fqapp/data/repositories/chapter_cache_repository.dart';
import 'package:fqapp/data/repositories/reading_history_repository.dart';
import 'package:fqapp/data/repositories/shelf_repository.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/models/shelf_categories.dart';
import 'package:fqapp/models/shelf_identity.dart';
import 'package:fqapp/models/shelf_view_state.dart';
import 'package:fqapp/models/shuqi_book.dart';
import 'package:fqapp/services/chapter_cache_store.dart';
import 'package:fqapp/services/connectivity_status.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:fqapp/ui/features/shelf/view_models/shelf_view_model.dart';

void main() {
  late _FakeShelfRepository shelfRepo;
  late _FakeReadingHistoryRepository historyRepo;
  late _FakeChapterCacheRepository cacheRepo;
  late _FakeCatalogRepository catalogRepo;
  late List<(MediaItem, bool)> syncEvents;
  late ConnectivityView connectivity;
  late ShelfViewModel viewModel;

  final fixedNow = DateTime(2026, 12, 7, 10, 0);

  setUp(() {
    shelfRepo = _FakeShelfRepository();
    historyRepo = _FakeReadingHistoryRepository();
    cacheRepo = _FakeChapterCacheRepository();
    catalogRepo = _FakeCatalogRepository();
    syncEvents = [];
    connectivity = (online: true, metered: false);

    viewModel = ShelfViewModel(
      shelfRepository: shelfRepo,
      readingHistoryRepository: historyRepo,
      chapterCacheRepository: cacheRepo,
      catalogRepository: catalogRepo,
      connectivity: () async => connectivity,
      updateCheckInterval: Duration.zero,
      onShelfSyncChanged: (item, {required onShelf}) {
        syncEvents.add((item, onShelf));
      },
      clock: () => fixedNow,
    );
  });

  tearDown(() {
    viewModel.dispose();
  });

  group('data aggregation & repository reactivity', () {
    test('merges shelf records with reading history by source-qualified key and computes todayMinutes', () {
      final fqBook = _book('100', '番茄书', author: '作者A');
      final shuqiBook = _book(
        '100',
        '书旗书',
        author: '作者B',
        source: shuqiSourceId,
      );
      shelfRepo.seedRecords([
        ShelfRecord(item: fqBook, addedAt: DateTime(2026, 12, 1)),
        ShelfRecord(item: shuqiBook, addedAt: DateTime(2026, 12, 2)),
      ]);
      historyRepo.seedHistory([
        {
          'id': '100',
          'kind': 'book',
          'source': ShelfIdentity.fanqie,
          'title': '番茄书',
          'author': '作者A',
          'episode': 4,
          'chapterCount': 20,
          'progress': 0.5,
          'time': 2000,
        },
        {
          'id': '100',
          'kind': 'book',
          'source': shuqiSourceId,
          'title': '书旗书',
          'author': '作者B',
          'episode': 1,
          'chapterCount': 10,
          'progress': 0.2,
          'time': 1000,
        },
      ]);
      historyRepo.readTime = {
        'book:100': {'2026-12-7': 185.0},
        'book:200': {'2026-12-7': 120.0, '2026-12-6': 999.0},
      };

      viewModel.reload();

      expect(viewModel.state.shelfEntries, hasLength(2));
      expect(viewModel.state.recentEntries, hasLength(2));
      expect(viewModel.state.todayMinutes, 5); // 305s ~/ 60 == 5

      final fqEntry = viewModel.state.shelfEntries.firstWhere(
        (e) => e.source == ShelfIdentity.fanqie,
      );
      final sqEntry = viewModel.state.shelfEntries.firstWhere(
        (e) => e.source == shuqiSourceId,
      );
      expect(fqEntry.episode, 4);
      expect(fqEntry.chapterCount, 20);
      expect(sqEntry.episode, 1);
      expect(sqEntry.chapterCount, 10);
    });

    test('suppresses store reloads while hidden and catches up on visibility', () {
      viewModel.setVisible(false);
      shelfRepo.seedRecords([
        ShelfRecord(item: _book('1', '隐藏时新增'), addedAt: DateTime(2026, 12, 1)),
      ]);
      shelfRepo.notifyShelfChanged();

      expect(viewModel.state.shelfEntries, isEmpty);

      viewModel.setVisible(true);
      expect(viewModel.state.shelfEntries.map((e) => e.id), ['1']);
    });
  });

  group('group, kind, sort & source filtering', () {
    setUp(() {
      final b1 = _book('1', '修仙录', author: '忘语');
      final b2 = _book('2', '诡秘之主', author: '乌贼');
      final m1 = _manga('3', '一人之下', author: '米二');
      shelfRepo.seedRecords([
        ShelfRecord(item: b1, addedAt: DateTime(2026, 12, 3)),
        ShelfRecord(item: b2, addedAt: DateTime(2026, 12, 2)),
        ShelfRecord(item: m1, addedAt: DateTime(2026, 12, 1)),
      ]);
      shelfRepo.groupsMap = {
        'g1-aaa': '玄幻分组',
        'g2-bbb': '空分组',
      };
      shelfRepo.assignments = {
        ShelfIdentity.contentKeyOf(b1): 'g1-aaa',
      };
      historyRepo.seedHistory([
        {
          'id': '1',
          'kind': 'book',
          'title': '修仙录',
          'author': '忘语',
          'episode': 2,
          'chapterCount': 10,
          'time': 5000,
        },
      ]);
      viewModel.reload();
    });

    test('filters by custom group, detects empty group, and filters by author', () async {
      await viewModel.selectGroup('g1-aaa');
      expect(viewModel.state.selectedGroupId, 'g1-aaa');
      expect(viewModel.visibleEntries.map((e) => e.id), ['1']);
      expect(viewModel.isGroupEmptyForTab(0), isFalse);

      await viewModel.selectGroup('g2-bbb');
      expect(viewModel.visibleEntries, isEmpty);
      expect(viewModel.isGroupEmptyForTab(0), isTrue);

      await viewModel.selectGroup(shelfAuthorCategory('乌贼'));
      expect(viewModel.visibleEntries.map((e) => e.id), ['2']);
      expect(viewModel.isGroupEmptyForTab(0), isFalse);
    });

    test('filters by kind, reading status, sort order, and clears all filters', () async {
      viewModel.setKindFilter('manga');
      expect(viewModel.visibleEntries.map((e) => e.id), ['3']);

      viewModel.setKindFilter(null);
      await viewModel.setReadingFilter(ShelfReadingFilter.unread);
      expect(viewModel.visibleEntries.map((e) => e.id), ['2', '3']);

      await viewModel.setSort(ShelfSort.title);
      expect(viewModel.visibleEntries.map((e) => e.id), ['3', '2']);

      expect(viewModel.state.hasActiveFilters, isTrue);
      await viewModel.clearFilters();

      expect(viewModel.state.hasActiveFilters, isFalse);
      expect(viewModel.state.selectedGroupId, ShelfCategory.all);
      expect(viewModel.state.kindFilter, isNull);
      expect(viewModel.visibleEntries, hasLength(3));
    });
  });

  group('layout switching', () {
    test('switches layout mode and persists through ShelfRepository', () async {
      expect(viewModel.state.layoutMode, ShelfLayoutMode.grid);

      await viewModel.setLayoutMode(ShelfLayoutMode.doubleColumn);
      expect(viewModel.state.layoutMode, ShelfLayoutMode.doubleColumn);
      expect(shelfRepo.layoutMode, ShelfLayoutMode.doubleColumn);

      await viewModel.setLayoutMode(ShelfLayoutMode.list);
      expect(viewModel.state.layoutMode, ShelfLayoutMode.list);
      expect(shelfRepo.layoutMode, ShelfLayoutMode.list);
    });
  });

  group('batch edit: select, deselect, assign, remove, undo & history delete', () {
    setUp(() {
      shelfRepo.seedRecords([
        ShelfRecord(item: _book('1', '在线书'), addedAt: DateTime(2026, 12, 3)),
        ShelfRecord(
          item: _book('local_1700000000000_abcdef', '本地TXT'),
          addedAt: DateTime(2026, 12, 2),
        ),
        ShelfRecord(item: _manga('2', '漫画'), addedAt: DateTime(2026, 12, 1)),
      ]);
      shelfRepo.groupsMap = {'g1-aaa': '精选'};
      historyRepo.seedHistory([
        {'id': '1', 'kind': 'book', 'title': '在线书', 'time': 2000},
        {'id': '2', 'kind': 'manga', 'title': '漫画', 'time': 1000},
      ]);
      viewModel.reload();
    });

    test('enters edit mode, toggles individual items and visible select-all', () {
      final first = viewModel.state.shelfEntries.first;
      viewModel.enterEdit(first);
      expect(viewModel.state.editMode, isTrue);
      expect(viewModel.state.selectedIds, {first.selectionKey});

      // Toggle off.
      viewModel.toggleSelected(first.selectionKey);
      expect(viewModel.state.selectedIds, isEmpty);

      // Filter to books only; select-all should select only the 2 visible books.
      viewModel.setKindFilter('book');
      viewModel.toggleSelectAll();
      expect(viewModel.state.selectedIds, {
        'book:1',
        'book:local_1700000000000_abcdef',
      });
      expect(viewModel.allVisibleSelected, isTrue);

      // Toggle select-all again deselects visible items.
      viewModel.toggleSelectAll();
      expect(viewModel.state.selectedIds, isEmpty);

      viewModel.exitEdit();
      expect(viewModel.state.editMode, isFalse);
    });

    test('removes selected shelf entries, cleans local book data, and supports undo', () async {
      viewModel.enterEdit();
      viewModel.toggleSelected('book:1');
      viewModel.toggleSelected('book:local_1700000000000_abcdef');

      final result = await viewModel.removeSelectedFromShelf();

      expect(result.removedCount, 2);
      expect(result.undoRecords, hasLength(2));
      expect(viewModel.state.editMode, isFalse);
      expect(viewModel.state.selectedIds, isEmpty);
      expect(viewModel.state.shelfEntries.map((e) => e.id), ['2']);
      expect(shelfRepo.deletedLocalBookIds, ['local_1700000000000_abcdef']);
      expect(shelfRepo.removedAssignmentKeys, [
        'book:local_1700000000000_abcdef',
      ]);
      expect(syncEvents.map((e) => (e.$1.id, e.$2)), [('1', false)]);

      await viewModel.undoRemoveFromShelf(result.undoRecords);

      expect(viewModel.state.shelfEntries, hasLength(3));
      expect(syncEvents.last, (result.undoRecords.last.item, true));
    });

    test('rolls back optimistic removal and sets error when repository fails', () async {
      shelfRepo.failNextRemove = true;
      viewModel.enterEdit();
      viewModel.toggleSelected('book:1');

      await expectLater(
        viewModel.removeSelectedFromShelf(),
        throwsA(isA<StateError>()),
      );

      expect(viewModel.state.error, '移出书架失败，请重试');
      expect(viewModel.state.shelfEntries, hasLength(3));
    });

    test('assigns selected entries to category and exits edit mode', () async {
      viewModel.enterEdit();
      viewModel.toggleSelected('book:1');
      final keys = viewModel.selectedContentKeysForScope(ShelfTabScope.shelf);

      final groupName = await viewModel.assignKeysToCategory(
        keys,
        'g1-aaa',
        scope: ShelfTabScope.shelf,
      );

      expect(groupName, '精选');
      expect(shelfRepo.assignments['book:1'], 'g1-aaa');
      expect(viewModel.state.editMode, isFalse);
      expect(viewModel.state.selectedIds, isEmpty);
    });

    test('deletes selected history entries and clears history on history tab', () async {
      viewModel.selectTab(ShelfState.historyTabIndex);
      viewModel.enterEdit();
      viewModel.toggleSelected('book:1');

      final removed = await viewModel.deleteSelectedHistory();

      expect(removed, 1);
      expect(viewModel.state.editMode, isFalse);
      expect(viewModel.state.recentEntries.map((e) => e.id), ['2']);

      await viewModel.clearHistory();
      expect(viewModel.state.recentEntries, isEmpty);
    });
  });

  group('cache scan & update refresh orchestration', () {
    test('scans cached books and folds cached flag into shelf entries', () async {
      shelfRepo.seedRecords([
        ShelfRecord(item: _book('10', '已缓存书'), addedAt: DateTime(2026, 12, 2)),
        ShelfRecord(item: _book('11', '未缓存书'), addedAt: DateTime(2026, 12, 1)),
      ]);
      cacheRepo.summaries = [
        CachedBookSummary(
          CachedBook(
            id: '10',
            title: '已缓存书',
            cover: '',
            chapters: [
              Chapter(itemId: 'c1', title: '第一章', volumeName: '正文'),
            ],
          ),
          const ChapterCacheStats(chapterCount: 1, byteCount: 1024),
        ),
      ];
      viewModel.reload();

      await viewModel.scanCache();

      expect(viewModel.state.cacheScanComplete, isTrue);
      expect(viewModel.state.cacheScanFailed, isFalse);
      expect(viewModel.state.cachedEntries, hasLength(1));
      expect(viewModel.state.cachedContentKeys, {'book:10'});

      await viewModel.setSourceFilter(ShelfSourceFilter.cached);
      expect(viewModel.visibleEntries.map((e) => e.id), ['10']);
    });

    test('records cache scan failure without marking scan complete', () async {
      cacheRepo.failBooks = true;

      await viewModel.scanCache();

      expect(viewModel.state.cacheScanComplete, isFalse);
      expect(viewModel.state.cacheScanFailed, isTrue);
      expect(viewModel.state.error, '离线缓存暂不可用');
    });

    test('refreshes updates from cached catalogues and CatalogRepository while isolating errors', () async {
      shelfRepo.seedRecords([
        ShelfRecord(item: _book('10', '更新书'), addedAt: DateTime(2026, 12, 3)),
        ShelfRecord(item: _book('11', '失败书'), addedAt: DateTime(2026, 12, 2)),
        ShelfRecord(
          item: _book('local_1700000000001_1234ab', '本地书'),
          addedAt: DateTime(2026, 12, 1),
        ),
      ]);
      historyRepo.seedHistory([
        {
          'id': '10',
          'kind': 'book',
          'title': '更新书',
          'episode': 9,
          'chapterCount': 10,
          'progress': 1.0,
          'time': 5000,
        },
        {
          'id': '11',
          'kind': 'book',
          'title': '失败书',
          'episode': 4,
          'chapterCount': 10,
          'progress': 0.5,
          'time': 4000,
        },
      ]);
      catalogRepo.detailPayloads = {
        '10': {'serial_count': '15'},
      };
      catalogRepo.failingBookIds = {'11'};
      viewModel.reload();

      final refreshingStates = <bool>[];
      viewModel.addListener(() => refreshingStates.add(viewModel.state.isRefreshing));

      await viewModel.refreshUpdates(force: true);

      expect(refreshingStates, contains(true));
      expect(viewModel.state.isRefreshing, isFalse);
      // Local books are never queried against remote CatalogRepository.
      expect(catalogRepo.detailCalls, unorderedEquals(['10', '11']));

      final updated = viewModel.state.shelfEntries.firstWhere((e) => e.id == '10');
      final failed = viewModel.state.shelfEntries.firstWhere((e) => e.id == '11');
      expect(updated.latestChapterCount, 15);
      expect(updated.badgeText, '更新');
      expect(failed.episode, 4);
      expect(failed.chapterCount, 10);
    });
  });
}

MediaItem _book(
  String id,
  String title, {
  String author = '作者',
  String source = ShelfIdentity.fanqie,
}) => MediaItem(
  id: id,
  title: title,
  cover: '',
  author: author,
  badge: '',
  ep: '',
  kind: 'book',
  source: source,
);

MediaItem _manga(String id, String title, {String author = '漫画家'}) => MediaItem(
  id: id,
  title: title,
  cover: '',
  author: author,
  badge: '',
  ep: '',
  kind: 'manga',
);

extension on ShelfEntry {
  String get id => item.id;
}

class _FakeShelfRepository implements ShelfRepository {
  final ValueNotifier<int> _shelfChanges = ValueNotifier<int>(0);
  final ValueNotifier<int> _groupsChanges = ValueNotifier<int>(0);
  final ValueNotifier<int> _layoutChanges = ValueNotifier<int>(0);

  final List<ShelfRecord> _records = <ShelfRecord>[];
  Map<String, String> groupsMap = <String, String>{};
  Map<String, String> assignments = <String, String>{};
  ShelfLayoutMode _layoutMode = ShelfLayoutMode.grid;

  bool failNextRemove = false;
  final List<String> deletedLocalBookIds = <String>[];
  final List<String> removedAssignmentKeys = <String>[];

  void seedRecords(List<ShelfRecord> records) {
    _records
      ..clear()
      ..addAll(records);
  }

  void notifyShelfChanged() => _shelfChanges.value++;

  @override
  bool get isReady => true;

  @override
  bool get isGroupsReady => true;

  @override
  ValueListenable<int> get shelfListenable => _shelfChanges;

  @override
  ValueListenable<int> get groupsListenable => _groupsChanges;

  @override
  Listenable get layoutListenable => _layoutChanges;

  @override
  List<ShelfRecord> records() => List.unmodifiable(_records);

  @override
  Future<void> removeKeys(Iterable<String> keys) async {
    if (failNextRemove) {
      failNextRemove = false;
      throw StateError('disk error');
    }
    final set = keys.toSet();
    _records.removeWhere((r) => set.contains(ShelfStore.keyOf(r.item)));
    _shelfChanges.value++;
  }

  @override
  Future<void> restoreAll(Iterable<ShelfRecord> records) async {
    for (final record in records) {
      final key = ShelfStore.keyOf(record.item);
      _records.removeWhere((r) => ShelfStore.keyOf(r.item) == key);
      _records.add(record);
    }
    _shelfChanges.value++;
  }

  @override
  Map<String, String> get groups => Map.unmodifiable(groupsMap);

  @override
  String groupOfKey(String contentKey) =>
      assignments[contentKey] ?? ShelfCategory.unfiled;

  @override
  String groupNameOf(String category) {
    if (category == ShelfCategory.all) return '全部书籍';
    if (category == ShelfCategory.unfiled) return '未分类';
    final author = shelfCategoryAuthor(category);
    if (author != null) return author;
    return groupsMap[category] ?? '全部书籍';
  }

  @override
  String? resolveCategory(String category) {
    if (category == ShelfCategory.all || category == ShelfCategory.unfiled) {
      return category;
    }
    if (shelfCategoryAuthor(category) != null) return category;
    if (groupsMap.containsKey(category)) return category;
    return ShelfCategory.all;
  }

  @override
  Future<void> assignKeys(Iterable<String> contentKeys, String group) async {
    for (final key in contentKeys) {
      if (group == ShelfCategory.unfiled) {
        assignments.remove(key);
      } else {
        assignments[key] = group;
      }
    }
    _groupsChanges.value++;
  }

  @override
  Future<void> removeAssignments(Iterable<String> contentKeys) async {
    for (final key in contentKeys) {
      removedAssignmentKeys.add(key);
      assignments.remove(key);
    }
    _groupsChanges.value++;
  }

  @override
  ShelfLayoutMode get layoutMode => _layoutMode;

  @override
  Future<void> loadLayout() async {}

  @override
  Future<void> setLayoutMode(ShelfLayoutMode mode) async {
    _layoutMode = mode;
    _layoutChanges.value++;
  }

  @override
  Future<bool> deleteImportedBook(String id) async {
    deletedLocalBookIds.add(id);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeReadingHistoryRepository implements ReadingHistoryRepository {
  final ValueNotifier<int> _historyChanges = ValueNotifier<int>(0);
  final ValueNotifier<int> _readTimeChanges = ValueNotifier<int>(0);

  final List<Map<String, dynamic>> _history = <Map<String, dynamic>>[];
  Map<String, Map<String, double>> readTime = <String, Map<String, double>>{};

  void seedHistory(List<Map<String, dynamic>> entries) {
    _history
      ..clear()
      ..addAll(entries);
  }

  @override
  bool get isInitialized => true;

  @override
  Listenable? get historyListenable => _historyChanges;

  @override
  Listenable? get readTimeListenable => _readTimeChanges;

  @override
  List<Map<String, dynamic>> historySnapshot() => List.unmodifiable(_history);

  @override
  Map<String, Map<String, double>> readTimeSnapshot() => readTime;

  @override
  Future<int> removeHistoryEntries(
    Iterable<({String contentId, String kind, String source})> targets,
  ) async {
    final targetKeys = {
      for (final t in targets)
        ShelfIdentity.contentKeyFor(t.kind, t.contentId, source: t.source),
    };
    final before = _history.length;
    _history.removeWhere((entry) {
      final key = ShelfIdentity.contentKeyFor(
        entry['kind']?.toString() ?? 'book',
        entry['contentId']?.toString() ?? entry['id']?.toString() ?? '',
        source: entry['source']?.toString() ?? ShelfIdentity.fanqie,
      );
      return targetKeys.contains(key);
    });
    _historyChanges.value++;
    return before - _history.length;
  }

  @override
  Future<void> clearHistory() async {
    _history.clear();
    _historyChanges.value++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeChapterCacheRepository implements ChapterCacheRepository {
  List<CachedBookSummary> summaries = <CachedBookSummary>[];
  Map<String, CachedBook> catalogues = <String, CachedBook>{};
  bool failBooks = false;

  @override
  Future<List<CachedBookSummary>> books() async {
    if (failBooks) throw StateError('cache unavailable');
    return List.unmodifiable(summaries);
  }

  @override
  Future<CachedBook?> savedCatalogue(String bookId) async => catalogues[bookId];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeCatalogRepository implements CatalogRepository {
  final List<String> detailCalls = <String>[];
  Map<String, Map<String, dynamic>> detailPayloads = {};
  Set<String> failingBookIds = {};

  @override
  Future<Map<String, dynamic>> detailRaw(
    String bookId, {
    String tab = '小说',
  }) async {
    detailCalls.add(bookId);
    if (failingBookIds.contains(bookId)) {
      throw Exception('failed to fetch $bookId');
    }
    return detailPayloads[bookId] ?? const <String, dynamic>{};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
