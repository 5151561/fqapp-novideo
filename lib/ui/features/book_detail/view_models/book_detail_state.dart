import 'package:flutter/foundation.dart';

import '../../../../models/book_comment.dart';
import '../../../../models/book_detail.dart';
import '../../../../models/media_description.dart';
import '../../../../models/media_item.dart';
import '../../../../services/chapter_cache_store.dart';

/// Supported detail content kinds mapped to their upstream tab label.
const bookDetailKindLabels = <String, String>{'book': '小说', 'manga': '漫画'};

/// How many chapter rows the classic 目录 preview lists (current ±1).
const _classicPreviewChapterCount = 3;

/// One-shot user feedback emitted by [BookDetailNotifier] for the view to
/// present (e.g., via `SnackBar`). Monotonic [id] ensures identical consecutive
/// messages are still delivered.
@immutable
class BookDetailNotice {
  const BookDetailNotice({
    required this.id,
    required this.message,
    this.duration,
  });

  final int id;
  final String message;
  final Duration? duration;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BookDetailNotice &&
        other.id == id &&
        other.message == message &&
        other.duration == duration;
  }

  @override
  int get hashCode => Object.hash(id, message, duration);
}

/// Immutable presentation state for the book detail screen.
@immutable
class BookDetailState {
  const BookDetailState({
    required this.item,
    required this.tab,
    this.rawDetail,
    this.bookDetail,
    this.comments = const BookCommentPage(),
    this.commentsLoadingMore = false,
    this.allChapters = const [],
    this.loading = true,
    this.detailError,
    this.directoryError,
    this.directoryRetrying = false,
    this.reviewsError,
    this.resumeIndex,
    this.resumeTime,
    this.onShelf = false,
    this.cachedBook,
    this.cachedChapterIds = const {},
    this.downloadRunning = false,
    this.downloadProgress,
    this.catalogueReversed = false,
    this.catalogueOrderSaving = false,
    this.synopsisExpanded = false,
    this.synopsisOwner = '',
    this.opening = false,
    this.autoOpenRequestId = 0,
    this.notice,
  });

  final MediaItem item;
  final String tab;
  final Map<String, dynamic>? rawDetail;
  final BookDetail? bookDetail;
  final BookCommentPage comments;
  final bool commentsLoadingMore;
  final List<Chapter> allChapters;
  final bool loading;
  final String? detailError;
  final String? directoryError;
  final bool directoryRetrying;
  final String? reviewsError;
  final int? resumeIndex;

  /// Epoch milliseconds when the saved place was recorded, for `3 天前`.
  final int? resumeTime;
  final bool onShelf;

  /// Offline cached book catalogue found on directory failure or offline load.
  final CachedBook? cachedBook;
  final Set<String> cachedChapterIds;
  final bool downloadRunning;
  final ({int completed, int total})? downloadProgress;
  final bool catalogueReversed;
  final bool catalogueOrderSaving;
  final bool synopsisExpanded;
  final String synopsisOwner;
  final bool opening;

  /// Incremented once when `autoOpenReader` is enabled and the catalogue loads.
  final int autoOpenRequestId;
  final BookDetailNotice? notice;

  bool get supported => bookDetailKindLabels.containsKey(item.kind);
  bool get isManga => item.kind == 'manga';
  bool get isBook => item.kind == 'book';
  String get contentId => item.id;
  String get chapterUnit => isManga ? '话' : '章';
  String get pageTitle => '${bookDetailKindLabels[item.kind] ?? '小说'}详情';

  /// One summary for every renderer: the payload abstract first, the
  /// description fallback otherwise.
  String get synopsisText => bookDetail?.abstract.isNotEmpty == true
      ? bookDetail!.abstract
      : extractMediaDescription(rawDetail);

  /// The newest chapter for the hero's `更新至 …` line: the payload's own
  /// title first, then the last catalogue entry.
  String? get latestChapterTitle {
    final payload = bookDetail?.lastChapterTitle.trim() ?? '';
    if (payload.isNotEmpty) return payload;
    if (allChapters.isEmpty) return null;
    final title = allChapters.last.title.trim();
    return title.isEmpty ? null : title;
  }

  /// Number of consecutive non-empty volume runs in [allChapters].
  int get volumeCount {
    var count = 0;
    String? current;
    for (final chapter in allChapters) {
      final name = chapter.volumeName.trim();
      if (name != current) {
        current = name;
        if (name.isNotEmpty) count++;
      }
    }
    return count;
  }

  /// `5 卷 · 146 章` — the one place the catalogue count appears.
  String get directoryCountLabel {
    final volumes = volumeCount;
    return '${volumes > 0 ? '$volumes 卷 · ' : ''}${allChapters.length} $chapterUnit';
  }

  String get readLabel => resumeIndex == null ? '开始阅读' : '继续阅读';

  /// Primary CTA label, e.g. `继续阅读 · 第205章`; without progress keeps plain CTA.
  String get readBarLabel {
    final index = resumeIndex;
    if (index == null || allChapters.isEmpty) return readLabel;
    final chapter = allChapters[index.clamp(0, allChapters.length - 1)];
    return '$readLabel · ${chapterNumberLabel(chapter.title)}';
  }

  /// `完结 共820章` — metadata line under the classic 目录 heading.
  String get classicDirectoryStatus {
    if (allChapters.isEmpty) return '';
    final status = bookDetail?.statusLabel ?? '';
    final count = '共${allChapters.length}$chapterUnit';
    return '${status.isEmpty ? '' : '$status '}$count';
  }

  /// Chapter rows the classic directory preview shows: current ±1, or first 3.
  List<Chapter> get classicPreviewChapters {
    if (allChapters.isEmpty) return const [];
    final current = resumeIndex;
    if (current == null) {
      return allChapters
          .take(_classicPreviewChapterCount)
          .toList(growable: false);
    }
    final last = allChapters.length - 1;
    final start = (current.clamp(0, last) - 1).clamp(
      0,
      (allChapters.length - _classicPreviewChapterCount).clamp(0, last),
    );
    final end = (start + _classicPreviewChapterCount).clamp(
      0,
      allChapters.length,
    );
    return allChapters.sublist(start, end);
  }

  /// Index of the current chapter inside [classicPreviewChapters], or null.
  int? get classicPreviewCurrentIndex {
    final current = resumeIndex;
    if (current == null || allChapters.isEmpty) return null;
    final id = allChapters[current.clamp(0, allChapters.length - 1)].itemId;
    final index = classicPreviewChapters.indexWhere(
      (chapter) => chapter.itemId == id,
    );
    return index < 0 ? null : index;
  }

  bool get hasReviews =>
      comments.comments.isNotEmpty || comments.totalCount > 0;

  /// Author navigation target when the detail payload carries a valid author id.
  ({String id, String name})? get authorTarget {
    final author = bookDetail?.author;
    if (author == null || author.id.isEmpty) return null;
    return (id: author.id, name: author.name);
  }

  /// `3 天前` — when the saved place was written, muted in 目录 progress.
  String? resumeTimeLabel([DateTime? now]) {
    final time = resumeTime;
    if (time == null) return null;
    final date = DateTime.fromMillisecondsSinceEpoch(time);
    final diff = (now ?? DateTime.now()).difference(date);
    if (diff.isNegative || diff.inMinutes < 1) return '刚刚';
    if (diff.inHours < 1) return '${diff.inMinutes} 分钟前';
    if (diff.inDays < 1) return '${diff.inHours} 小时前';
    if (diff.inDays < 7) return '${diff.inDays} 天前';
    return '${date.month}月${date.day}日';
  }

  /// `第205章 风起` → `第205章`; the CTA carries the chapter number only.
  static String chapterNumberLabel(String title) {
    final match = RegExp(
      r'^第\s*[0-9０-９一二三四五六七八九十百千零两]+\s*[章节回集话]',
    ).firstMatch(title.trim());
    return match?.group(0)?.replaceAll(RegExp(r'\s+'), '') ?? title;
  }

  BookDetailState copyWith({
    MediaItem? item,
    String? tab,
    Map<String, dynamic>? rawDetail,
    bool clearRawDetail = false,
    BookDetail? bookDetail,
    bool clearBookDetail = false,
    BookCommentPage? comments,
    bool? commentsLoadingMore,
    List<Chapter>? allChapters,
    bool? loading,
    String? detailError,
    bool clearDetailError = false,
    String? directoryError,
    bool clearDirectoryError = false,
    bool? directoryRetrying,
    String? reviewsError,
    bool clearReviewsError = false,
    int? resumeIndex,
    bool clearResumeIndex = false,
    int? resumeTime,
    bool clearResumeTime = false,
    bool? onShelf,
    CachedBook? cachedBook,
    bool clearCachedBook = false,
    Set<String>? cachedChapterIds,
    bool? downloadRunning,
    ({int completed, int total})? downloadProgress,
    bool clearDownloadProgress = false,
    bool? catalogueReversed,
    bool? catalogueOrderSaving,
    bool? synopsisExpanded,
    String? synopsisOwner,
    bool? opening,
    int? autoOpenRequestId,
    BookDetailNotice? notice,
    bool clearNotice = false,
  }) {
    return BookDetailState(
      item: item ?? this.item,
      tab: tab ?? this.tab,
      rawDetail: clearRawDetail ? null : (rawDetail ?? this.rawDetail),
      bookDetail: clearBookDetail ? null : (bookDetail ?? this.bookDetail),
      comments: comments ?? this.comments,
      commentsLoadingMore: commentsLoadingMore ?? this.commentsLoadingMore,
      allChapters: allChapters ?? this.allChapters,
      loading: loading ?? this.loading,
      detailError: clearDetailError ? null : (detailError ?? this.detailError),
      directoryError: clearDirectoryError
          ? null
          : (directoryError ?? this.directoryError),
      directoryRetrying: directoryRetrying ?? this.directoryRetrying,
      reviewsError: clearReviewsError
          ? null
          : (reviewsError ?? this.reviewsError),
      resumeIndex: clearResumeIndex ? null : (resumeIndex ?? this.resumeIndex),
      resumeTime: clearResumeTime ? null : (resumeTime ?? this.resumeTime),
      onShelf: onShelf ?? this.onShelf,
      cachedBook: clearCachedBook ? null : (cachedBook ?? this.cachedBook),
      cachedChapterIds: cachedChapterIds ?? this.cachedChapterIds,
      downloadRunning: downloadRunning ?? this.downloadRunning,
      downloadProgress: clearDownloadProgress
          ? null
          : (downloadProgress ?? this.downloadProgress),
      catalogueReversed: catalogueReversed ?? this.catalogueReversed,
      catalogueOrderSaving: catalogueOrderSaving ?? this.catalogueOrderSaving,
      synopsisExpanded: synopsisExpanded ?? this.synopsisExpanded,
      synopsisOwner: synopsisOwner ?? this.synopsisOwner,
      opening: opening ?? this.opening,
      autoOpenRequestId: autoOpenRequestId ?? this.autoOpenRequestId,
      notice: clearNotice ? null : (notice ?? this.notice),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BookDetailState &&
        other.item == item &&
        other.tab == tab &&
        mapEquals(other.rawDetail, rawDetail) &&
        other.bookDetail == bookDetail &&
        other.comments == comments &&
        other.commentsLoadingMore == commentsLoadingMore &&
        listEquals(other.allChapters, allChapters) &&
        other.loading == loading &&
        other.detailError == detailError &&
        other.directoryError == directoryError &&
        other.directoryRetrying == directoryRetrying &&
        other.reviewsError == reviewsError &&
        other.resumeIndex == resumeIndex &&
        other.resumeTime == resumeTime &&
        other.onShelf == onShelf &&
        other.cachedBook == cachedBook &&
        setEquals(other.cachedChapterIds, cachedChapterIds) &&
        other.downloadRunning == downloadRunning &&
        other.downloadProgress == downloadProgress &&
        other.catalogueReversed == catalogueReversed &&
        other.catalogueOrderSaving == catalogueOrderSaving &&
        other.synopsisExpanded == synopsisExpanded &&
        other.synopsisOwner == synopsisOwner &&
        other.opening == opening &&
        other.autoOpenRequestId == autoOpenRequestId &&
        other.notice == notice;
  }

  @override
  int get hashCode => Object.hashAll([
    item,
    tab,
    rawDetail == null
        ? null
        : Object.hashAllUnordered(
            rawDetail!.entries.map((e) => Object.hash(e.key, e.value)),
          ),
    bookDetail,
    comments,
    commentsLoadingMore,
    Object.hashAll(allChapters),
    loading,
    detailError,
    directoryError,
    directoryRetrying,
    reviewsError,
    resumeIndex,
    resumeTime,
    onShelf,
    cachedBook,
    Object.hashAllUnordered(cachedChapterIds),
    downloadRunning,
    downloadProgress,
    catalogueReversed,
    catalogueOrderSaving,
    synopsisExpanded,
    synopsisOwner,
    opening,
    autoOpenRequestId,
    notice,
  ]);
}
