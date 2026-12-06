import 'package:flutter/foundation.dart';

import '../../models/shelf_identity.dart';
import '../../services/library_store.dart';
import '../../services/reader_bookmark_store.dart';
import '../../services/reader_underline_store.dart';

/// Single source of truth for reading progress, reading history, read-time
/// statistics, bookmarks, and underlines.
abstract interface class ReadingHistoryRepository implements ReaderStore {
  bool get isInitialized;

  /// Listenable for history updates, or `null` before storage is initialized.
  Listenable? get historyListenable;

  /// Listenable for read-time updates, or `null` before storage is initialized.
  Listenable? get readTimeListenable;

  ValueListenable<int> get bookmarksListenable;
  ValueListenable<int> get underlinesListenable;

  Future<void> init();

  // --- History & progress ---------------------------------------------------

  List<Map<String, dynamic>> historySnapshot();

  Future<List<Map<String, dynamic>>> history();

  Future<bool> removeHistoryEntry(
    String contentId,
    String kind, {
    String source = ShelfIdentity.fanqie,
  });

  Future<int> removeHistoryEntries(
    Iterable<({String contentId, String kind, String source})> targets,
  );

  Future<void> clearHistory();

  Future<void> clearReadingData();

  Future<List<Map<String, dynamic>>> backupSnapshot();

  Future<int> mergeBackup(List<Map<String, dynamic>> history);

  Future<int> mergeFanqie(List<Map<String, dynamic>> records);

  // --- Read-time statistics -------------------------------------------------

  Map<String, Map<String, double>> readTimeSnapshot();

  Future<Map<String, Map<String, double>>> readTimeMap();

  Map<String, String> readTimeKindSnapshot();

  // --- Bookmarks & underlines coordination ----------------------------------

  Future<List<ReaderBookmark>> loadBookmarks(String bookId);

  Future<void> addBookmark(ReaderBookmark record);

  Future<void> removeBookmark(String key);

  Future<Map<String, ReaderUnderline>> loadChapterUnderlines(
    String bookId,
    String chapterId,
  );

  Future<List<ReaderUnderline>> loadBookUnderlines(String bookId);

  Future<List<ReaderRangeUnderline>> loadChapterRangeUnderlines(
    String bookId,
    String chapterId,
  );

  Future<List<ReaderRangeUnderline>> loadBookRangeUnderlines(String bookId);

  Future<void> addUnderline(ReaderUnderline underline);

  Future<void> addRangeUnderline(ReaderRangeUnderline underline);

  Future<void> removeUnderline(String key);

  Future<void> clearBookUnderlines(String bookId);
}

/// Default [ReadingHistoryRepository] backed by [LibraryStore],
/// [ReaderBookmarkStore], and [ReaderUnderlineStore].
class HiveReadingHistoryRepository implements ReadingHistoryRepository {
  HiveReadingHistoryRepository({
    LibraryStore? libraryStore,
    ReaderBookmarkStore? bookmarkStore,
    ReaderUnderlineStore? underlineStore,
  }) : _libraryStore = libraryStore ?? LibraryStore.instance,
       _bookmarkStore = bookmarkStore ?? ReaderBookmarkStore.instance,
       _underlineStore = underlineStore ?? ReaderUnderlineStore.instance;

  final LibraryStore _libraryStore;
  final ReaderBookmarkStore _bookmarkStore;
  final ReaderUnderlineStore _underlineStore;

  @override
  bool get isInitialized => _libraryStore.isInitialized;

  @override
  Listenable? get historyListenable =>
      _libraryStore.isInitialized ? _libraryStore.historyListenable : null;

  @override
  Listenable? get readTimeListenable =>
      _libraryStore.isInitialized ? _libraryStore.readTimeListenable : null;

  @override
  ValueListenable<int> get bookmarksListenable => _bookmarkStore.changes;

  @override
  ValueListenable<int> get underlinesListenable => _underlineStore.changes;

  @override
  Future<void> init() => _libraryStore.init();

  @override
  List<Map<String, dynamic>> historySnapshot() =>
      _libraryStore.historySnapshot();

  @override
  Future<List<Map<String, dynamic>>> history() => _libraryStore.history();

  @override
  Future<Map<String, dynamic>?> historyEntry(String id) =>
      _libraryStore.historyEntry(id);

  @override
  Future<void> addHistory(Map<String, dynamic> entry) =>
      _libraryStore.addHistory(entry);

  @override
  Future<void> updateProgress(
    String id,
    int episode,
    double progress, {
    String? chapterId,
    double? position,
    double? maxScroll,
  }) => _libraryStore.updateProgress(
    id,
    episode,
    progress,
    chapterId: chapterId,
    position: position,
    maxScroll: maxScroll,
  );

  @override
  Future<bool> removeHistoryEntry(
    String contentId,
    String kind, {
    String source = ShelfIdentity.fanqie,
  }) => _libraryStore.removeHistoryEntry(contentId, kind, source: source);

  @override
  Future<int> removeHistoryEntries(
    Iterable<({String contentId, String kind, String source})> targets,
  ) => _libraryStore.removeHistoryEntries(targets);

  @override
  Future<void> clearHistory() => _libraryStore.clearHistory();

  @override
  Future<void> clearReadingData() => _libraryStore.clearReadingData();

  @override
  Future<List<Map<String, dynamic>>> backupSnapshot() =>
      _libraryStore.backupSnapshot();

  @override
  Future<int> mergeBackup(List<Map<String, dynamic>> history) =>
      _libraryStore.mergeBackup(history);

  @override
  Future<int> mergeFanqie(List<Map<String, dynamic>> records) =>
      _libraryStore.mergeFanqie(records);

  @override
  Map<String, Map<String, double>> readTimeSnapshot() =>
      _libraryStore.readTimeSnapshot();

  @override
  Future<Map<String, Map<String, double>>> readTimeMap() =>
      _libraryStore.readTimeMap();

  @override
  Map<String, String> readTimeKindSnapshot() =>
      _libraryStore.readTimeKindSnapshot();

  @override
  Future<void> accumulateReadTime(
    String bookId,
    String kind,
    double seconds, {
    DateTime? at,
  }) => _libraryStore.accumulateReadTime(bookId, kind, seconds, at: at);

  @override
  Future<List<ReaderBookmark>> loadBookmarks(String bookId) =>
      _bookmarkStore.loadBook(bookId);

  @override
  Future<void> addBookmark(ReaderBookmark record) => _bookmarkStore.add(record);

  @override
  Future<void> removeBookmark(String key) => _bookmarkStore.remove(key);

  @override
  Future<Map<String, ReaderUnderline>> loadChapterUnderlines(
    String bookId,
    String chapterId,
  ) => _underlineStore.load(bookId, chapterId);

  @override
  Future<List<ReaderUnderline>> loadBookUnderlines(String bookId) =>
      _underlineStore.loadBook(bookId);

  @override
  Future<List<ReaderRangeUnderline>> loadChapterRangeUnderlines(
    String bookId,
    String chapterId,
  ) => _underlineStore.loadRanges(bookId, chapterId);

  @override
  Future<List<ReaderRangeUnderline>> loadBookRangeUnderlines(String bookId) =>
      _underlineStore.loadBookRanges(bookId);

  @override
  Future<void> addUnderline(ReaderUnderline underline) =>
      _underlineStore.add(underline);

  @override
  Future<void> addRangeUnderline(ReaderRangeUnderline underline) =>
      _underlineStore.addRange(underline);

  @override
  Future<void> removeUnderline(String key) => _underlineStore.remove(key);

  @override
  Future<void> clearBookUnderlines(String bookId) =>
      _underlineStore.clearBook(bookId);
}
