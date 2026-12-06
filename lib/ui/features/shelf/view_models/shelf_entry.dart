import 'package:flutter/foundation.dart';

import '../../../../models/media_item.dart';
import '../../../../models/shelf_identity.dart';
import '../../../../services/imported_book_store.dart';
import '../../../../services/library_store.dart';
import '../../../../services/media_history_store.dart';
import '../../../../services/shelf_projection.dart';
import '../../../../services/shelf_store.dart';

/// Immutable presentation entry shared by bookshelf and reading history rows.
///
/// Implements [ShelfProjectable] so sorting and filtering are handled uniformly
/// by [ShelfProjection]. [contentKey] matches `ShelfStore.keyOf` and group
/// assignments.
@immutable
class ShelfEntry implements ShelfProjectable {
  const ShelfEntry({
    required this.item,
    required this.contentId,
    required this.addedAt,
    this.readTime,
    this.progress,
    this.episode,
    this.chapterCount,
    this.latestChapterCount,
    this.importedResume = false,
    this.fanqieImported = false,
    this.cached = false,
    this.contentKeyOverride,
  });

  factory ShelfEntry.fromRecord(
    ShelfRecord record,
    Map<String, dynamic>? history, {
    int? latestChapterCount,
    bool cached = false,
  }) => ShelfEntry(
    item: record.item,
    contentId: record.item.id,
    addedAt: record.addedAt.millisecondsSinceEpoch,
    readTime: _timeOf(history),
    progress: _progressOf(history),
    episode: _episodeOf(history),
    chapterCount: _chapterCountOf(history),
    latestChapterCount: latestChapterCount,
    importedResume:
        record.item.kind == 'book' &&
        history?['fanqieImported'] == true &&
        history?['chapterId'] != null,
    fanqieImported: history?['fanqieImported'] == true,
    cached: cached,
  );

  factory ShelfEntry.fromHistory(Map<String, dynamic> history) {
    final contentId = historyContentId(history);
    final item = MediaItem(
      id: contentId,
      title: history['title']?.toString() ?? '未知作品',
      cover: history['cover']?.toString() ?? '',
      author: history['author']?.toString() ?? '',
      badge: '',
      ep: history['ep']?.toString() ?? '',
      kind: history['kind']?.toString() ?? 'book',
      source: historySource(history),
    );
    return ShelfEntry(
      item: item,
      contentId: contentId,
      addedAt: 0,
      readTime: _timeOf(history),
      progress: _progressOf(history),
      episode: _episodeOf(history),
      chapterCount: _chapterCountOf(history),
      importedResume:
          item.kind == 'book' &&
          history['fanqieImported'] == true &&
          history['chapterId'] != null,
      fanqieImported: history['fanqieImported'] == true,
      contentKeyOverride: ShelfIdentity.contentKeyFor(
        item.kind,
        contentId,
        source: item.source,
      ),
    );
  }

  final MediaItem item;

  @override
  final String contentId;

  @override
  final int? readTime;

  @override
  final int addedAt;

  final double? progress;
  final int? episode;
  final int? chapterCount;
  final int? latestChapterCount;
  final bool importedResume;
  final bool fanqieImported;
  final bool cached;
  final String? contentKeyOverride;

  @override
  String get contentKey =>
      contentKeyOverride ?? ShelfIdentity.contentKeyOf(item);

  String get selectionKey => contentKey;

  @override
  String get kind => item.kind;

  @override
  String get source => item.source;

  @override
  String get title => item.title;

  @override
  String get author => item.author;

  bool get isLocal => ImportedBookStore.isLocalBookId(item.id);

  @override
  bool get finished {
    final total = _totalChapterCount;
    final chapter = episode;
    if (total == null || chapter == null) return false;
    if (chapter < total - 1) return false;
    final value = progress;
    return value == null || value >= 1;
  }

  bool get hasUpdate =>
      chapterCount != null &&
      latestChapterCount != null &&
      latestChapterCount! > chapterCount!;

  int? get _totalChapterCount =>
      chapterCount != null &&
          (latestChapterCount == null || latestChapterCount! < chapterCount!)
      ? chapterCount
      : latestChapterCount;

  String? get badgeText {
    if (hasUpdate) return '更新';
    if (finished) return null;
    final total = _totalChapterCount;
    final chapter = episode;
    if (total != null && chapter != null && chapter >= 0) {
      return '${chapter + 1}/$total';
    }
    final value = progress;
    if (value == null || value <= 0) return null;
    return '${(value * 100).round()}%';
  }

  String? get readingText {
    final total = _totalChapterCount;
    final chapter = episode;
    if (total != null && chapter != null && chapter >= 0) {
      if (finished) return '共$total章·已读完';
      return '${hasUpdate ? '更新 · ' : ''}第${chapter + 1}章 · 共$total章';
    }
    final parts = <String>[];
    if (chapter != null && chapter >= 0) parts.add('第${chapter + 1}章');
    final value = progress;
    if (value != null && value > 0) {
      parts.add('${(value * 100).round()}%');
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }

  String? get metaText {
    if (item.author.trim().isNotEmpty) return item.author.trim();
    final relative = _relativeTime(readTime);
    if (relative != null) return relative;
    return _kindLabel(item.kind);
  }

  String? get infoText =>
      readingText ?? _relativeTime(readTime) ?? _kindLabel(item.kind);

  String? get subtitleText => item.author.trim().isEmpty
      ? _kindLabel(item.kind)
      : item.author.trim();
}

String _kindLabel(String kind) => switch (kind) {
  'book' => '小说',
  'manga' => '漫画',
  _ => kind,
};

double? _progressOf(Map<String, dynamic>? history) {
  final value = history?['progress'];
  if (value is! num || value <= 0) return null;
  return value.toDouble().clamp(0, 1);
}

int? _episodeOf(Map<String, dynamic>? history) {
  final value = history?['episode'];
  return value is num && value >= 0 ? value.toInt() : null;
}

int? _chapterCountOf(Map<String, dynamic>? history) {
  final value = history?['chapterCount'];
  return value is num && value > 0 ? value.toInt() : null;
}

int? _timeOf(Map<String, dynamic>? history) {
  final value = history?['time'];
  return value is num && value > 0 ? value.toInt() : null;
}

String? _relativeTime(int? time) {
  if (time == null) return null;
  final date = DateTime.fromMillisecondsSinceEpoch(time);
  final difference = DateTime.now().difference(date);
  if (difference.isNegative || difference.inMinutes < 1) return '刚刚';
  if (difference.inHours < 1) return '${difference.inMinutes}分钟前';
  if (difference.inDays < 1) return '${difference.inHours}小时前';
  if (difference.inDays < 7) return '${difference.inDays}天前';
  return '${date.month}月${date.day}日';
}
