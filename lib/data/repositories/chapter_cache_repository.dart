import 'package:flutter/foundation.dart';

import '../../services/chapter_cache_store.dart';

/// Single source of truth for offline chapter text cache and cached book
/// catalogues.
abstract interface class ChapterCacheRepository implements ChapterCache {
  ValueListenable<int> get changes;

  Future<ChapterCacheStats> stats({String? bookId});

  Future<List<CachedBookSummary>> books();

  Future<List<CachedBookSummary>> verifiedBooks();

  Future<void> clear({String? bookId});
}

/// Default [ChapterCacheRepository] backed by [ChapterCacheStore].
class HiveChapterCacheRepository implements ChapterCacheRepository {
  HiveChapterCacheRepository({ChapterCacheStore? store})
    : _store = store ?? ChapterCacheStore.instance;

  final ChapterCacheStore _store;

  @override
  ValueListenable<int> get changes => _store.changes;

  @override
  int get chapterCapacity => _store.chapterCapacity;

  @override
  Future<String?> read({required String bookId, required String chapterId}) =>
      _store.read(bookId: bookId, chapterId: chapterId);

  @override
  Future<void> write({
    required String bookId,
    required String chapterId,
    required String title,
    required String text,
    bool pinned = false,
  }) => _store.write(
    bookId: bookId,
    chapterId: chapterId,
    title: title,
    text: text,
    pinned: pinned,
  );

  @override
  Future<void> saveBook(CachedBook book) => _store.saveBook(book);

  @override
  Future<Set<String>> cachedChapterIds(String bookId) =>
      _store.cachedChapterIds(bookId);

  @override
  Future<CachedBook?> cachedBook(String bookId) => _store.cachedBook(bookId);

  @override
  Future<CachedBook?> savedCatalogue(String bookId) =>
      _store.savedCatalogue(bookId);

  @override
  Future<ChapterCacheStats> stats({String? bookId}) =>
      _store.stats(bookId: bookId);

  @override
  Future<List<CachedBookSummary>> books() => _store.books();

  @override
  Future<List<CachedBookSummary>> verifiedBooks() => _store.verifiedBooks();

  @override
  Future<void> clear({String? bookId}) => _store.clear(bookId: bookId);
}
