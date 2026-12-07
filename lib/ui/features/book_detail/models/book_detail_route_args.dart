import 'package:flutter/foundation.dart';

import '../../../../models/media_item.dart';

/// Immutable route arguments identifying a [BookDetailPage] instance.
///
/// Value equality compares `(bookId, kind, source, autoOpenReader)` and
/// deliberately ignores [initialItem] so Riverpod `.family` providers never
/// recreate or reset when a parent rebuilds with a freshly constructed
/// [MediaItem] placeholder for the same book.
@immutable
class BookDetailRouteArgs {
  const BookDetailRouteArgs({
    required this.bookId,
    this.kind = 'book',
    this.source = 'fanqie',
    this.autoOpenReader = false,
    this.initialItem,
  });

  final String bookId;
  final String kind;
  final String source;
  final bool autoOpenReader;

  /// Optional seed metadata for immediate first-frame rendering.
  ///
  /// Null on deep links or Android process-death restoration (`/book/:bookId`),
  /// in which case [BookDetailNotifier] synthesizes a placeholder from the
  /// shelf or route id and enriches it once book detail finishes loading.
  final MediaItem? initialItem;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BookDetailRouteArgs &&
        other.bookId == bookId &&
        other.kind == kind &&
        other.source == source &&
        other.autoOpenReader == autoOpenReader;
  }

  @override
  int get hashCode => Object.hash(bookId, kind, source, autoOpenReader);
}
