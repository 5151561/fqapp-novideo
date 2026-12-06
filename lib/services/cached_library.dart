import 'package:flutter/foundation.dart';

import '../models/media_item.dart';
import 'chapter_cache_store.dart';

/// A transient projection of the chapter cache, never a new cache log.
class CachedContent {
  const CachedContent({
    required this.item,
    required this.chapters,
    required this.cachedIds,
    required this.bytes,
  });

  final MediaItem item;
  final List<Chapter> chapters;
  final Set<String> cachedIds;
  final int bytes;

  String get key => '${item.kind}:${item.id}';
  String get progress => '${cachedIds.length} 章';
  int get firstCachedIndex =>
      chapters.indexWhere((chapter) => cachedIds.contains(chapter.itemId));
}

class CachedLibrarySnapshot {
  const CachedLibrarySnapshot(this.entries, {this.failedKinds = const {}});
  final List<CachedContent> entries;
  final Set<String> failedKinds;
  int get bytes => entries.fold(0, (sum, entry) => sum + entry.bytes);
}

class CachedLibrary {
  CachedLibrary({ChapterCacheStore? novels})
    : novels = novels ?? ChapterCacheStore.instance;

  final ChapterCacheStore novels;

  Listenable get changes => novels.changes;

  Future<CachedLibrarySnapshot> load() async {
    try {
      return CachedLibrarySnapshot(List.unmodifiable(await _novels()));
    } catch (_) {
      return const CachedLibrarySnapshot([], failedKinds: {'小说'});
    }
  }

  Future<List<CachedContent>> _novels() async {
    final entries = <CachedContent>[];
    for (final summary in await novels.verifiedBooks()) {
      final book = summary.book;
      entries.add(
        CachedContent(
          item: MediaItem(
            id: book.id,
            title: book.title,
            cover: book.cover,
            author: '',
            badge: '',
            ep: '',
            kind: 'book',
          ),
          chapters: book.chapters,
          cachedIds: await novels.cachedChapterIds(book.id),
          bytes: summary.stats.byteCount,
        ),
      );
    }
    return entries;
  }

  Future<void> remove(CachedContent entry) =>
      novels.clear(bookId: entry.item.id);
}
