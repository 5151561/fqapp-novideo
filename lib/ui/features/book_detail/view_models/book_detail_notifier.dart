import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers.dart';
import '../../../../data/repositories/repositories.dart';
import '../../../../models/book_comment.dart';
import '../../../../models/book_detail.dart';
import '../../../../models/comment_reply.dart';
import '../../../../models/media_description.dart';
import '../../../../models/media_item.dart';
import '../../../../services/chapter_cache_store.dart';
import '../../../../services/chapter_download.dart';
import '../../../../services/connectivity_status.dart';
import '../../../../services/fanqie_sync_service.dart';
import '../../../../services/media_history_store.dart';
import '../../../../services/reader_history.dart';
import '../../../../services/reading_resume.dart';
import '../../../../services/user_facing_error.dart';
import '../models/book_detail_route_args.dart';
import 'book_detail_state.dart';

class _Captured<T> {
  final T? value;
  final Object? error;

  const _Captured.value(T this.value) : error = null;
  const _Captured.error(this.error) : value = null;
}

Future<_Captured<T>> _capture<T>(Future<T> future) async {
  try {
    return _Captured<T>.value(await future);
  } catch (error) {
    return _Captured<T>.error(error);
  }
}

/// View-model driving [BookDetailPage].
///
/// Pure Dart (no `BuildContext` or widget imports) so every loading, retry,
/// pagination, shelf, history, cache, and download workflow is independently
/// unit-testable through [ProviderContainer].
class BookDetailNotifier extends Notifier<BookDetailState> {
  BookDetailNotifier(this.args);

  final BookDetailRouteArgs args;

  late CatalogRepository _catalog;
  late ShelfRepository _shelf;
  late ReadingHistoryRepository _history;
  late ChapterCacheRepository _cache;
  late AppPreferencesRepository _preferences;
  late FanqieSync _fanqieSync;
  late Future<ConnectivityView> Function() _checkConnectivity;

  int _loadGeneration = 0;
  int _directoryRetryGeneration = 0;
  int _openGeneration = 0;
  int _historyGeneration = 0;
  int _cacheIdsGeneration = 0;
  int _noticeId = 0;
  bool _autoOpened = false;
  ChapterDownload? _download;

  @override
  BookDetailState build() {
    // Capture dependencies synchronously during build so async continuations
    // (such as shelf persistence completing after navigation) never touch `ref`
    // after disposal.
    _catalog = ref.read(catalogRepositoryProvider);
    _shelf = ref.read(shelfRepositoryProvider);
    _history = ref.read(readingHistoryRepositoryProvider);
    _cache = ref.read(chapterCacheRepositoryProvider);
    _preferences = ref.read(preferencesRepositoryProvider);
    _fanqieSync = ref.read(fanqieSyncProvider);
    _checkConnectivity = ref.read(connectivityCheckerProvider);

    final seedItem = _resolveInitialItem();
    final tab = bookDetailKindLabels[seedItem.kind] ?? '小说';
    final supported = bookDetailKindLabels.containsKey(seedItem.kind);

    var downloadRunning = false;
    ({int completed, int total})? downloadProgress;
    // A whole-book download outlives the page: coming back re-attaches to the
    // same batch instead of starting a second one.
    final active = WholeBookDownload.active;
    if (active != null) {
      if (!active.value.running) {
        WholeBookDownload.release(active);
      } else if (active.book.id == seedItem.id) {
        _download = active;
        active.addListener(_onDownloadChanged);
        downloadRunning = true;
        downloadProgress = (
          completed: active.value.completed,
          total: active.value.total,
        );
      }
    }

    final shelfListenable = _shelf.shelfListenable;
    final historyListenable = _history.historyListenable;
    final cacheChanges = _cache.changes;

    shelfListenable.addListener(_onShelfChanged);
    historyListenable?.addListener(_onHistoryChanged);
    cacheChanges.addListener(_onCacheChanged);

    ref.onDispose(() {
      ++_loadGeneration;
      ++_directoryRetryGeneration;
      ++_openGeneration;
      ++_historyGeneration;
      ++_cacheIdsGeneration;
      shelfListenable.removeListener(_onShelfChanged);
      historyListenable?.removeListener(_onHistoryChanged);
      cacheChanges.removeListener(_onCacheChanged);
      final download = _download;
      if (download != null) {
        download.removeListener(_onDownloadChanged);
        _download = null;
        // A running batch keeps going; a finished one can be collected.
        WholeBookDownload.release(download);
      }
    });

    Future.microtask(() {
      if (!ref.mounted) return;
      unawaited(_loadInternal(resetState: false));
      unawaited(_loadCatalogueOrder());
    });

    return BookDetailState(
      item: seedItem,
      tab: tab,
      loading: supported,
      onShelf: _shelf.containsItem(seedItem),
      downloadRunning: downloadRunning,
      downloadProgress: downloadProgress,
      catalogueReversed: _preferences.catalogueReversed,
    );
  }

  MediaItem _resolveInitialItem() {
    final provided = args.initialItem;
    if (provided != null) return provided;
    for (final record in _shelf.records()) {
      final candidate = record.item;
      if (candidate.id == args.bookId &&
          candidate.kind == args.kind &&
          candidate.source == args.source) {
        return candidate;
      }
    }
    return MediaItem(
      id: args.bookId,
      title: '',
      cover: '',
      author: '',
      badge: '',
      ep: '',
      kind: args.kind,
      source: args.source,
    );
  }

  void _onShelfChanged() {
    if (!ref.mounted) return;
    final inShelf = _shelf.containsItem(state.item);
    if (inShelf != state.onShelf) {
      state = state.copyWith(onShelf: inShelf);
    }
  }

  void _onHistoryChanged() {
    if (!ref.mounted || state.allChapters.isEmpty) return;
    unawaited(refreshResume());
  }

  void _onCacheChanged() {
    if (!ref.mounted) return;
    unawaited(refreshCachedChapterIds());
  }

  void _emitNotice(String message, {Duration? duration}) {
    if (!ref.mounted) return;
    state = state.copyWith(
      notice: BookDetailNotice(
        id: ++_noticeId,
        message: message,
        duration: duration,
      ),
    );
  }

  /// Reloads book detail, chapter directory, and reviews concurrently.
  Future<void> load() => _loadInternal(resetState: true);

  Future<void> _loadInternal({required bool resetState}) async {
    final generation = ++_loadGeneration;
    ++_directoryRetryGeneration;
    ++_openGeneration;
    ++_historyGeneration;
    if (resetState) {
      state = state.copyWith(
        loading: true,
        clearDetailError: true,
        clearDirectoryError: true,
        directoryRetrying: false,
        clearReviewsError: true,
        clearRawDetail: true,
        clearBookDetail: true,
        comments: const BookCommentPage(),
        commentsLoadingMore: false,
        allChapters: const [],
        opening: false,
        clearResumeIndex: true,
        clearResumeTime: true,
        clearCachedBook: true,
      );
    }

    if (!state.supported) {
      if (!ref.mounted || generation != _loadGeneration) return;
      if (state.loading) state = state.copyWith(loading: false);
      return;
    }

    // 离线时先摸清本地有没有整本缓存：详情页这条路离线必然失败，不该让用户
    // 对着骨架屏等到目录请求超时。联网时直接返回，在线路径一次缓存都不查。
    unawaited(_resolveCachedCatalogue(generation));

    final contentId = state.contentId;
    final tab = state.tab;

    // Detail and directory are independent. Start both before awaiting either
    // so the page waits for the slower request, not the sum of both request
    // times.
    final detailFuture = _capture(_catalog.detailRaw(contentId, tab: tab));
    final directoryFuture = _capture(
      _catalog.directoryChapters(contentId, tab: tab),
    );
    // Reviews are cosmetic: they load alongside and never gate the page. They
    // keep their own inline error so a failure is visible and retryable.
    final commentsFuture = _capture(_catalog.bookComments(contentId));

    final detailResult = await detailFuture;
    final directoryResult = await directoryFuture;
    if (!ref.mounted || generation != _loadGeneration) return;

    final detail = detailResult.value;
    final volumes = directoryResult.value ?? const <List<Chapter>>[];

    final directoryFailed =
        volumes.every((volume) => volume.isEmpty) &&
        directoryResult.error != null;
    CachedBook? cached = state.cachedBook;
    if (directoryFailed && state.isBook) {
      // 联网取目录失败：先看本地有没有整本缓存。有就把「从缓存阅读」的入口
      // 摆出来，而不是只给一个离线时永远不会成功的重试按钮。
      cached = await _cachedCatalogue();
      if (!ref.mounted || generation != _loadGeneration) return;
    }

    final nextBook = detail == null ? null : BookDetail.fromPayload(detail);
    final nextItem = _mergeItemMetadata(
      state.item,
      detail: nextBook,
      cached: cached,
    );
    final nextSummary = nextBook?.abstract.isNotEmpty == true
        ? nextBook!.abstract
        : extractMediaDescription(detail);
    final nextChapters = directoryFailed
        ? const <Chapter>[]
        : volumes.expand((volume) => volume).toList(growable: false);

    var synopsisOwner = state.synopsisOwner;
    var synopsisExpanded = state.synopsisExpanded;
    // A different synopsis is a different book/edition: the old expansion no
    // longer applies. Refreshing the same text keeps it open.
    if (nextSummary.isNotEmpty && nextSummary != synopsisOwner) {
      synopsisOwner = nextSummary;
      synopsisExpanded = false;
    }

    var autoOpenRequestId = state.autoOpenRequestId;
    if (args.autoOpenReader &&
        !_autoOpened &&
        (state.isBook || state.isManga) &&
        nextChapters.isNotEmpty) {
      _autoOpened = true;
      autoOpenRequestId++;
    }

    state = state.copyWith(
      item: nextItem,
      rawDetail: detail,
      clearRawDetail: detail == null,
      bookDetail: nextBook,
      clearBookDetail: nextBook == null,
      synopsisOwner: synopsisOwner,
      synopsisExpanded: synopsisExpanded,
      allChapters: nextChapters,
      cachedBook: cached,
      clearCachedBook: cached == null,
      detailError: detail == null && detailResult.error != null
          ? userFacingError(detailResult.error!)
          : null,
      clearDetailError: !(detail == null && detailResult.error != null),
      directoryError: directoryFailed
          ? userFacingError(directoryResult.error!)
          : null,
      clearDirectoryError: !directoryFailed,
      loading: false,
      onShelf: _shelf.containsItem(nextItem),
      autoOpenRequestId: autoOpenRequestId,
    );

    unawaited(refreshResume());
    await _applyComments(commentsFuture, generation);
  }

  MediaItem _mergeItemMetadata(
    MediaItem current, {
    BookDetail? detail,
    CachedBook? cached,
  }) {
    var result = current;
    if (detail != null) {
      result = result.copyWith(
        title: detail.title.isNotEmpty ? detail.title : null,
        author: detail.author.name.isNotEmpty ? detail.author.name : null,
        cover: detail.cover.isNotEmpty ? detail.cover : null,
        badge: current.badge.isEmpty && detail.category.isNotEmpty
            ? detail.category
            : null,
        intro: detail.abstract.isNotEmpty ? detail.abstract : null,
        categories: detail.tags.isNotEmpty
            ? detail.tags
            : detail.category.isNotEmpty
            ? [detail.category]
            : null,
        creationStatus: detail.creationStatus >= 0
            ? detail.creationStatus
            : null,
        wordNumber: detail.wordNumber > 0 ? detail.wordNumber : null,
        score: detail.scoreValue,
        readCount: detail.readCount.isNotEmpty ? detail.readCount : null,
      );
    }
    if (cached != null) {
      result = result.copyWith(
        title: result.title.isEmpty && cached.title.isNotEmpty
            ? cached.title
            : null,
        cover: result.cover.isEmpty && cached.cover.isNotEmpty
            ? cached.cover
            : null,
      );
    }
    return result;
  }

  Future<void> _applyComments(
    Future<_Captured<BookCommentPage>> future,
    int generation,
  ) async {
    final result = await future;
    if (!ref.mounted || generation != _loadGeneration) return;
    if (result.value case final BookCommentPage loaded) {
      state = state.copyWith(
        comments: loaded,
        commentsLoadingMore: false,
        clearReviewsError: true,
      );
    } else {
      state = state.copyWith(
        reviewsError: userFacingError(result.error ?? '书评加载失败'),
      );
    }
  }

  /// Retries only the review section; the rest of the page keeps its data.
  Future<void> retryReviews() async {
    final generation = _loadGeneration;
    state = state.copyWith(clearReviewsError: true);
    await _applyComments(
      _capture(_catalog.bookComments(state.contentId)),
      generation,
    );
  }

  /// Retries the novel/comic catalogue without restarting unrelated detail and
  /// review requests.
  Future<void> retryDirectory() async {
    if (state.directoryRetrying) return;
    final pageGeneration = _loadGeneration;
    final retryGeneration = ++_directoryRetryGeneration;
    state = state.copyWith(directoryRetrying: true);
    final result = await _capture(
      _catalog.directoryChapters(state.contentId, tab: state.tab),
    );
    if (!ref.mounted ||
        pageGeneration != _loadGeneration ||
        retryGeneration != _directoryRetryGeneration) {
      return;
    }
    final volumes = result.value ?? const <List<Chapter>>[];
    final failed =
        volumes.every((volume) => volume.isEmpty) && result.error != null;
    if (failed) {
      state = state.copyWith(
        directoryRetrying: false,
        directoryError: userFacingError(result.error!),
      );
      return;
    }
    final chapters = volumes.expand((volume) => volume).toList(growable: false);
    state = state.copyWith(
      directoryRetrying: false,
      clearDirectoryError: true,
      allChapters: chapters,
      clearCachedBook: true,
    );
    unawaited(refreshResume());
  }

  /// Appends the next review page. A failure keeps the loaded list and
  /// re-enables the affordance so it can be retried.
  Future<void> loadMoreComments() async {
    if (state.commentsLoadingMore ||
        !state.comments.hasMore ||
        state.contentId.isEmpty) {
      return;
    }
    final generation = _loadGeneration;
    final page = state.comments;
    final offset = page.nextOffset;
    bool isCurrent() =>
        ref.mounted &&
        generation == _loadGeneration &&
        identical(page, state.comments) &&
        offset == state.comments.nextOffset;

    state = state.copyWith(commentsLoadingMore: true);
    try {
      final next = await _catalog.bookComments(state.contentId, offset: offset);
      if (!isCurrent()) return;
      state = state.copyWith(
        comments: BookCommentPage(
          comments: [...state.comments.comments, ...next.comments],
          totalCount: next.totalCount > 0
              ? next.totalCount
              : state.comments.totalCount,
          scoreCount: state.comments.scoreCount,
          scoreContext: state.comments.scoreContext,
          hasMore: next.hasMore,
          nextOffset: next.nextOffset,
        ),
        commentsLoadingMore: false,
      );
    } catch (_) {
      if (isCurrent()) {
        state = state.copyWith(commentsLoadingMore: false);
      }
    }
  }

  /// Loads a review page for the full reviews modal sheet.
  Future<BookCommentPage> fetchCommentsPage(int offset) =>
      _catalog.bookComments(state.contentId, offset: offset);

  /// Loads replies to a single review inside the full reviews modal sheet.
  Future<CommentReplyPage> fetchCommentReplies(String commentId) => _catalog
      .commentReplies(state.contentId, commentId, groupId: state.contentId);

  /// Expands or collapses the synopsis paragraph.
  void setSynopsisExpanded(bool value) {
    if (!ref.mounted || state.synopsisExpanded == value) return;
    state = state.copyWith(synopsisExpanded: value);
  }

  /// Toggles this book on the local shelf, optimistically updating state and
  /// notifying [FanqieSync] once persisted.
  Future<void> toggleShelf() async {
    if (!_shelf.isReady) {
      _emitNotice('本地书架暂不可用，请重试');
      return;
    }
    final item = _mergeItemMetadata(state.item, detail: state.bookDetail);
    // 反馈不等落盘：书架在内存里已经变了（见 [ShelfStore.toggleNow]），按钮和提示
    // 立刻跟上，磁盘写入在后面走完。
    final toggled = _shelf.toggleNow(item);
    state = state.copyWith(
      item: item,
      onShelf: toggled.onShelf,
      notice: BookDetailNotice(
        id: ++_noticeId,
        message: toggled.onShelf ? '已加入书架' : '已移出书架',
        duration: const Duration(seconds: 2),
      ),
    );
    try {
      await toggled.persisted;
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(
        onShelf: _shelf.containsItem(state.item),
        notice: BookDetailNotice(id: ++_noticeId, message: '书架保存失败，请重试'),
      );
      return;
    }
    _fanqieSync.shelfChanged(item, onShelf: toggled.onShelf);
  }

  Future<void> _loadCatalogueOrder() async {
    final reversed = await _preferences.loadCatalogueReversed();
    if (!ref.mounted || reversed == state.catalogueReversed) return;
    state = state.copyWith(catalogueReversed: reversed);
  }

  /// Flips the inline catalogue order and persists the choice.
  Future<void> toggleCatalogueOrder() async {
    if (state.catalogueOrderSaving) return;
    final next = !state.catalogueReversed;
    state = state.copyWith(catalogueOrderSaving: true, catalogueReversed: next);
    final saved = await _preferences.saveCatalogueReversed(next);
    if (!ref.mounted) return;
    state = state.copyWith(catalogueOrderSaving: false);
    if (!saved) {
      _emitNotice('目录顺序保存失败，请重试', duration: const Duration(seconds: 2));
    }
  }

  Future<Map<String, dynamic>?> _readSavedRecord() async {
    try {
      final saved = state.isManga
          ? await ReaderHistory(
              scopedHistoryStore(_history, 'manga'),
            ).load(state.contentId)
          : await ReaderHistory(_history).load(state.contentId);
      if (saved?['kind'] != null && saved?['kind'] != state.item.kind) {
        return null;
      }
      // Legacy text-reading records sometimes encode the chapter ID as a number.
      return saved != null
          ? {
              ...saved,
              if (saved['chapterId'] != null)
                'chapterId': saved['chapterId'].toString(),
            }
          : saved;
    } catch (_) {
      // History is optional. Its absence must not block opening a book.
      return null;
    }
  }

  /// Re-reads saved reading history and updates [BookDetailState.resumeIndex].
  Future<void> refreshResume() async {
    final generation = ++_historyGeneration;
    final saved = await _readSavedRecord();
    if (!ref.mounted || generation != _historyGeneration) return;
    final next = resumeChapterIndex(saved, state.allChapters);
    final time = switch (saved?['time']) {
      final num value when value > 0 => value.toInt(),
      _ => null,
    };
    if (next == state.resumeIndex && time == state.resumeTime) return;
    state = state.copyWith(
      resumeIndex: next,
      clearResumeIndex: next == null,
      resumeTime: time,
      clearResumeTime: time == null,
    );
  }

  /// Re-reads cached chapter IDs for this book from [ChapterCacheRepository].
  Future<void> refreshCachedChapterIds() async {
    if (!state.isBook) return;
    final generation = ++_cacheIdsGeneration;
    try {
      final ids = await _cache.cachedChapterIds(state.contentId);
      if (!ref.mounted || generation != _cacheIdsGeneration) return;
      if (!setEquals(ids, state.cachedChapterIds)) {
        state = state.copyWith(cachedChapterIds: Set<String>.unmodifiable(ids));
      }
    } catch (_) {
      // Cache inspection is best-effort.
    }
  }

  /// Cancels any in-flight resume lookup (e.g. when the user explicitly picks
  /// a chapter or opens the directory sheet).
  void cancelPendingOpen({bool cancelHistory = false}) {
    ++_openGeneration;
    if (cancelHistory) ++_historyGeneration;
    if (state.opening) state = state.copyWith(opening: false);
  }

  /// Resolves the target chapter index to resume reading from.
  ///
  /// Returns `null` if cancelled by a newer user action, if the catalogue is
  /// empty, or if an imported Fanqie anchor chapter is missing from the
  /// catalogue (in which case a notice is emitted).
  Future<int?> resolveOpenLastPosition() async {
    if (state.opening || state.allChapters.isEmpty) return null;
    final generation = ++_openGeneration;
    state = state.copyWith(opening: true);
    try {
      final saved = await _readSavedRecord();
      if (!ref.mounted ||
          generation != _openGeneration ||
          state.allChapters.isEmpty) {
        return null;
      }
      final restored = resumeChapterIndex(saved, state.allChapters);
      if (saved?['fanqieImported'] == true &&
          saved?['chapterId'] != null &&
          restored == null) {
        _emitNotice('导入的章节暂不在当前目录中，请在目录中选择可阅读章节');
        return null;
      }
      return restored ?? 0;
    } finally {
      if (ref.mounted && generation == _openGeneration && state.opening) {
        state = state.copyWith(opening: false);
      }
    }
  }

  /// Starts — or, while a batch runs, cancels — the whole-book download.
  void toggleWholeBookDownload() {
    if (state.allChapters.isEmpty) return;
    final running = _download;
    if (running != null && running.value.running) {
      running.cancel();
      return;
    }
    unawaited(
      _startWholeBookDownload().catchError((Object _) {
        _emitNotice('缓存未能开始，请重试');
      }),
    );
  }

  Future<void> _startWholeBookDownload() async {
    final chapters = state.allChapters;
    final contentId = state.contentId;
    final cached = await _cache.cachedChapterIds(contentId);
    if (!ref.mounted) return;
    var startIndex = -1;
    for (var i = 0; i < chapters.length; i++) {
      if (!cached.contains(chapters[i].itemId)) {
        startIndex = i;
        break;
      }
    }
    if (startIndex < 0) {
      _emitNotice('已全部缓存');
      return;
    }
    final count = chapters.length - startIndex;
    _attachDownload(
      WholeBookDownload.start(
        cache: _cache,
        book: CachedBook(
          id: contentId,
          title: state.item.title,
          cover: state.item.cover,
          chapters: chapters,
        ),
        loader: (chapter) => _catalog.contentText(chapter.itemId),
        startIndex: startIndex,
        count: count,
      ),
    );
  }

  void _attachDownload(ChapterDownload download) {
    _download?.removeListener(_onDownloadChanged);
    _download = download;
    download.addListener(_onDownloadChanged);
    final dlState = download.value;
    state = state.copyWith(
      downloadRunning: dlState.running,
      downloadProgress: dlState.running
          ? (completed: dlState.completed, total: dlState.total)
          : null,
      clearDownloadProgress: !dlState.running,
    );
  }

  void _onDownloadChanged() {
    final download = _download;
    if (download == null || !ref.mounted) return;
    final dlState = download.value;
    if (!dlState.running) {
      download.removeListener(_onDownloadChanged);
      _download = null;
      WholeBookDownload.release(download);
      final message = dlState.message;
      state = state.copyWith(
        downloadRunning: false,
        clearDownloadProgress: true,
        notice: message == null
            ? null
            : BookDetailNotice(id: ++_noticeId, message: message),
      );
      unawaited(refreshCachedChapterIds());
      return;
    }
    state = state.copyWith(
      downloadRunning: true,
      downloadProgress: (completed: dlState.completed, total: dlState.total),
    );
  }

  Future<CachedBook?> _cachedCatalogue() async {
    try {
      return await _cache.cachedBook(state.contentId);
    } catch (_) {
      return null;
    }
  }

  /// 离线时提前查一次本地缓存：详情页这条路离线必然失败，不该等目录请求超时
  /// 才把「从缓存阅读」给出来。联网时立即返回，在线路径一次缓存都不查。
  Future<void> _resolveCachedCatalogue(int generation) async {
    if (!state.isBook) return;
    final connectivity = await _checkConnectivity();
    if (connectivity.online || !ref.mounted || generation != _loadGeneration) {
      return;
    }
    final cached = await _cachedCatalogue();
    if (cached == null || !ref.mounted || generation != _loadGeneration) return;
    state = state.copyWith(
      cachedBook: cached,
      item: _mergeItemMetadata(state.item, cached: cached),
    );
  }
}

/// Family provider scoping each [BookDetailNotifier] to its book identity.
final bookDetailProvider = NotifierProvider.autoDispose
    .family<BookDetailNotifier, BookDetailState, BookDetailRouteArgs>(
      BookDetailNotifier.new,
    );
