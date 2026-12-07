import 'dart:async';
import 'dart:collection';

/// In-memory chapter text for the open book: a small LRU plus, per chapter, a
/// revision counter that late results use to tell they are stale.
///
/// A prefetch, a disk read and a signature refresh can all be racing for the
/// same chapter. Each remembers the revision it started from and drops its
/// result when [revisionOf] has moved on.
class ReaderChapterTextCache {
  ReaderChapterTextCache({this.capacity = 5}) : assert(capacity > 0);

  /// How many chapters stay in memory.
  final int capacity;

  final LinkedHashMap<String, String> _texts = LinkedHashMap();
  final Map<String, int> _revisions = {};

  /// The cached text, without marking the chapter as recently used.
  String? operator [](String chapterId) => _texts[chapterId];

  bool contains(String chapterId) => _texts.containsKey(chapterId);

  /// The cached text, marking the chapter as the most recently used.
  String? touch(String chapterId) {
    final text = _texts.remove(chapterId);
    if (text != null) _texts[chapterId] = text;
    return text;
  }

  /// Stores [text] as the most recent entry and evicts the oldest chapters
  /// beyond [capacity]. [pinnedId] — the chapter on screen — is never evicted,
  /// however long ago it was touched.
  void remember(String chapterId, String text, {required String pinnedId}) {
    _texts.remove(chapterId);
    _texts[chapterId] = text;
    while (_texts.length > capacity) {
      // More than `capacity` (>= 1) entries means at least one is not pinned.
      _texts.remove(_texts.keys.firstWhere((id) => id != pinnedId));
    }
  }

  /// How many times newer content replaced this chapter's text.
  int revisionOf(String chapterId) => _revisions[chapterId] ?? 0;

  /// Marks the chapter's content as replaced; returns the new revision.
  int bumpRevision(String chapterId) =>
      _revisions.update(chapterId, (value) => value + 1, ifAbsent: () => 1);
}

/// De-duplicates concurrent work keyed by chapter id: a second caller for the
/// same id joins the first caller's future instead of starting again.
class InFlightRequests<T> {
  final Map<String, Future<T>> _pending = {};

  bool contains(String id) => _pending.containsKey(id);

  /// Runs [start] unless a request for [id] is already in flight, in which
  /// case that request's future is returned.
  Future<T> run(String id, Future<T> Function() start) async {
    final pending = _pending[id];
    if (pending != null) return pending;
    final request = start();
    _pending[id] = request;
    try {
      return await request;
    } finally {
      if (identical(_pending[id], request)) {
        unawaited(_pending.remove(id));
      }
    }
  }
}
