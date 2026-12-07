import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:fqapp/app/providers.dart';
import 'package:fqapp/data/repositories/repositories.dart';
import 'package:fqapp/models/book_comment.dart';
import 'package:fqapp/models/comment_reply.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/services/book_open_preferences.dart';
import 'package:fqapp/services/chapter_cache_store.dart';
import 'package:fqapp/services/connectivity_status.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/shelf_store.dart';

import 'fakes.dart';

/// Offline fake [CatalogRepository] for [BookDetailPage] and
/// [BookDetailNotifier] tests.
class FakeBookDetailCatalogRepository implements CatalogRepository {
  FakeBookDetailCatalogRepository({
    this.detailLoader,
    this.directoryLoader,
    this.commentsLoader,
    this.repliesLoader,
    this.contentLoader,
  });

  final Future<Map<String, dynamic>> Function(String bookId, {String tab})?
  detailLoader;
  final Future<List<List<Chapter>>> Function(String bookId, {String tab})?
  directoryLoader;
  final Future<BookCommentPage> Function(
    String bookId, {
    int count,
    int offset,
  })?
  commentsLoader;
  final Future<CommentReplyPage> Function(String bookId, String commentId)?
  repliesLoader;
  final Future<String> Function(String itemId, {String tab})? contentLoader;

  @override
  Future<Map<String, dynamic>> detailRaw(
    String bookId, {
    String tab = '小说',
  }) async => detailLoader != null
      ? detailLoader!(bookId, tab: tab)
      : const <String, dynamic>{};

  @override
  Future<List<List<Chapter>>> directoryChapters(
    String bookId, {
    String tab = '小说',
  }) async => directoryLoader != null
      ? directoryLoader!(bookId, tab: tab)
      : const <List<Chapter>>[];

  @override
  Future<BookCommentPage> bookComments(
    String bookId, {
    int count = 10,
    int offset = 0,
  }) async => commentsLoader != null
      ? commentsLoader!(bookId, count: count, offset: offset)
      : const BookCommentPage();

  @override
  Future<CommentReplyPage> commentReplies(
    String bookId,
    String commentId, {
    required String groupId,
    int commentSource = 501,
    int count = 20,
    int? commentType,
    int? groupType,
    int? serverChannel,
    String? itemId,
    int? paraIndex,
    String? itemVersion,
  }) async => repliesLoader != null
      ? repliesLoader!(bookId, commentId)
      : const CommentReplyPage();

  @override
  Future<String> contentText(
    String itemId, {
    String tab = '小说',
    Duration? timeout,
  }) async => contentLoader != null ? contentLoader!(itemId, tab: tab) : '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Adapts a [ReaderStore] (e.g. [MemoryReaderStore]) into a
/// [ReadingHistoryRepository] for Riverpod overrides.
class MemoryReadingHistoryRepository implements ReadingHistoryRepository {
  MemoryReadingHistoryRepository([ReaderStore? store])
    : _store = store ?? MemoryReaderStore();

  final ReaderStore _store;
  final ValueNotifier<int> _historyChanges = ValueNotifier<int>(0);
  final ValueNotifier<int> _bookmarksChanges = ValueNotifier<int>(0);
  final ValueNotifier<int> _underlinesChanges = ValueNotifier<int>(0);

  void notifyHistoryChanged() => _historyChanges.value++;

  @override
  bool get isInitialized => true;

  @override
  Listenable? get historyListenable => _historyChanges;

  @override
  Listenable? get readTimeListenable => null;

  @override
  ValueListenable<int> get bookmarksListenable => _bookmarksChanges;

  @override
  ValueListenable<int> get underlinesListenable => _underlinesChanges;

  @override
  Future<Map<String, dynamic>?> historyEntry(String id) =>
      _store.historyEntry(id);

  @override
  Future<void> addHistory(Map<String, dynamic> entry) async {
    await _store.addHistory(entry);
    _historyChanges.value++;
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
    await _store.updateProgress(
      id,
      episode,
      progress,
      chapterId: chapterId,
      position: position,
      maxScroll: maxScroll,
    );
    _historyChanges.value++;
  }

  @override
  Future<void> accumulateReadTime(
    String bookId,
    String kind,
    double seconds, {
    DateTime? at,
  }) => _store.accumulateReadTime(bookId, kind, seconds, at: at);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Adapts a [ChapterCache] (e.g. [MemoryChapterCache]) into a
/// [ChapterCacheRepository] for Riverpod overrides.
class MemoryChapterCacheRepository implements ChapterCacheRepository {
  MemoryChapterCacheRepository([ChapterCache? cache])
    : _cache = cache ?? MemoryChapterCache();

  final ChapterCache _cache;
  final ValueNotifier<int> _changes = ValueNotifier<int>(0);

  @override
  ValueListenable<int> get changes => _changes;

  @override
  int get chapterCapacity => _cache.chapterCapacity;

  @override
  Future<String?> read({required String bookId, required String chapterId}) =>
      _cache.read(bookId: bookId, chapterId: chapterId);

  @override
  Future<void> write({
    required String bookId,
    required String chapterId,
    required String title,
    required String text,
    bool pinned = false,
  }) async {
    await _cache.write(
      bookId: bookId,
      chapterId: chapterId,
      title: title,
      text: text,
      pinned: pinned,
    );
    _changes.value++;
  }

  @override
  Future<void> saveBook(CachedBook book) async {
    await _cache.saveBook(book);
    _changes.value++;
  }

  @override
  Future<Set<String>> cachedChapterIds(String bookId) =>
      _cache.cachedChapterIds(bookId);

  @override
  Future<CachedBook?> cachedBook(String bookId) => _cache.cachedBook(bookId);

  @override
  Future<CachedBook?> savedCatalogue(String bookId) =>
      _cache.savedCatalogue(bookId);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// In-memory [ShelfRepository] for pure-Dart unit tests.
class MemoryShelfRepository implements ShelfRepository {
  MemoryShelfRepository({
    this.ready = true,
    List<ShelfRecord>? initialRecords,
  }) {
    if (initialRecords != null) _records.addAll(initialRecords);
  }

  bool ready;
  bool failNextPersist = false;
  final List<ShelfRecord> _records = <ShelfRecord>[];
  final ValueNotifier<int> _shelfRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> _groupsRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> _layoutRevision = ValueNotifier<int>(0);

  @override
  bool get isReady => ready;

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
  bool contains(String kind, String id, {String source = 'fanqie'}) =>
      _records.any(
        (r) =>
            r.item.id == id && r.item.kind == kind && r.item.source == source,
      );

  @override
  bool containsItem(MediaItem item) =>
      contains(item.kind, item.id, source: item.source);

  @override
  ({bool onShelf, Future<void> persisted}) toggleNow(MediaItem item) {
    final existingIndex = _records.indexWhere(
      (r) =>
          r.item.id == item.id &&
          r.item.kind == item.kind &&
          r.item.source == item.source,
    );
    final removing = existingIndex >= 0;
    final removed = removing ? _records.removeAt(existingIndex) : null;
    if (!removing) {
      _records.add(ShelfRecord(item: item, addedAt: DateTime.now()));
    }
    _shelfRevision.value++;
    if (failNextPersist) {
      failNextPersist = false;
      final persisted = Future<void>.microtask(() {
        if (removing && removed != null) {
          _records.add(removed);
        } else {
          _records.removeWhere(
            (r) =>
                r.item.id == item.id &&
                r.item.kind == item.kind &&
                r.item.source == item.source,
          );
        }
        _shelfRevision.value++;
        throw StateError('disk write failed');
      });
      return (onShelf: !removing, persisted: persisted);
    }
    return (onShelf: !removing, persisted: Future<void>.value());
  }

  @override
  Future<bool> toggle(MediaItem item) async {
    final toggled = toggleNow(item);
    await toggled.persisted;
    return toggled.onShelf;
  }

  @override
  Future<void> add(MediaItem item) async {
    if (!containsItem(item)) {
      _records.add(ShelfRecord(item: item, addedAt: DateTime.now()));
      _shelfRevision.value++;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// In-memory [AppPreferencesRepository] for pure-Dart unit tests.
class MemoryPreferencesRepository implements AppPreferencesRepository {
  MemoryPreferencesRepository({
    this.initialCatalogueReversed = false,
    this.saveCatalogueSucceeds = true,
    this.shelfDirect = true,
    this.discoverDirect = false,
  }) : _catalogueReversed = initialCatalogueReversed;

  final bool initialCatalogueReversed;
  bool saveCatalogueSucceeds;
  bool shelfDirect;
  bool discoverDirect;
  bool _catalogueReversed;

  @override
  bool get catalogueReversed => _catalogueReversed;

  @override
  Future<bool> loadCatalogueReversed() async => _catalogueReversed;

  @override
  Future<bool> saveCatalogueReversed(bool value) async {
    _catalogueReversed = value;
    return saveCatalogueSucceeds;
  }

  @override
  Future<void> loadBookOpenPreferences() async {}

  @override
  bool directReaderFor(BookOpenEntry entry) => switch (entry) {
    BookOpenEntry.shelf => shelfDirect,
    BookOpenEntry.discover => discoverDirect,
  };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Builds Riverpod [Override]s for testing [BookDetailPage] /
/// [BookDetailNotifier] cleanly without constructor test-injection hooks.
List<Override> bookDetailOverrides({
  Future<Map<String, dynamic>> Function(String bookId, {String tab})?
  detailLoader,
  Future<List<List<Chapter>>> Function(String bookId, {String tab})?
  directoryLoader,
  Future<BookCommentPage> Function(String bookId, {int count, int offset})?
  commentsLoader,
  Future<CommentReplyPage> Function(String bookId, String commentId)?
  repliesLoader,
  Future<String> Function(String itemId, {String tab})? contentLoader,
  CatalogRepository? catalogRepository,
  ReaderStore? readerStore,
  ReadingHistoryRepository? readingHistoryRepository,
  ChapterCache? chapterCache,
  ChapterCacheRepository? chapterCacheRepository,
  ShelfRepository? shelfRepository,
  AppPreferencesRepository? preferencesRepository,
  Future<ConnectivityView> Function()? connectivity,
}) {
  return [
    catalogRepositoryProvider.overrideWithValue(
      catalogRepository ??
          FakeBookDetailCatalogRepository(
            detailLoader: detailLoader,
            directoryLoader: directoryLoader,
            commentsLoader: commentsLoader,
            repliesLoader: repliesLoader,
            contentLoader: contentLoader,
          ),
    ),
    readingHistoryRepositoryProvider.overrideWithValue(
      readingHistoryRepository ??
          MemoryReadingHistoryRepository(readerStore ?? MemoryReaderStore()),
    ),
    chapterCacheRepositoryProvider.overrideWithValue(
      chapterCacheRepository ??
          MemoryChapterCacheRepository(chapterCache ?? MemoryChapterCache()),
    ),
    if (shelfRepository != null)
      shelfRepositoryProvider.overrideWithValue(shelfRepository),
    if (preferencesRepository != null)
      preferencesRepositoryProvider.overrideWithValue(preferencesRepository),
    if (connectivity != null)
      connectivityCheckerProvider.overrideWithValue(connectivity),
  ];
}
