import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/providers.dart';
import '../../../../app/routes.dart';
import '../../../../data/repositories/repositories.dart';
import '../../../../models/media_item.dart';
import '../../../../pages/ai_reading/settings/ai_book_settings_page.dart';
import '../../../../pages/author_page.dart';
import '../../../../pages/cached_book_reader.dart';
import '../../../../pages/comic_reader_page.dart';
import '../../../../pages/reader_page.dart';
import '../../../../widgets/detail/detail_directory_sheet.dart';
import '../../../../widgets/detail/detail_reviews_sheet.dart';
import '../../../../widgets/detail/detail_states.dart';
import '../../../../widgets/home/home_design.dart';
import '../../../../widgets/tablet_layout.dart';
import '../models/book_detail_route_args.dart';
import '../view_models/book_detail_notifier.dart';
import '../view_models/book_detail_state.dart';
import 'book_detail_classic_body.dart';
import 'book_detail_desktop_body.dart';

/// Book / manga detail screen backed by [bookDetailProvider].
///
/// Purely domain-parameterized: all repositories and services are injected via
/// Riverpod providers so deep links (`/book/:bookId`) and widget tests work
/// identically without constructor test-injection hooks.
class BookDetailPage extends ConsumerStatefulWidget {
  const BookDetailPage({
    super.key,
    required this.bookId,
    this.kind = 'book',
    this.source = 'fanqie',
    this.initialItem,
    this.autoOpenReader = false,
  });

  final String bookId;
  final String kind;
  final String source;

  /// Optional seed metadata for first-frame display before detail loads.
  final MediaItem? initialItem;

  /// 「点击书籍直接进入阅读」（issue #19 第 3 条）：详情页加载出目录后，
  /// 直接按上次进度进阅读器，并用 pushReplacement 顶掉详情页。仅小说/漫画
  /// 走这条路；加载失败时仍停留在详情页。
  final bool autoOpenReader;

  @override
  ConsumerState<BookDetailPage> createState() => _BookDetailPageState();
}

class _BookDetailPageState extends ConsumerState<BookDetailPage> {
  final ScrollController _scroll = ScrollController();

  BookDetailRouteArgs get _args => BookDetailRouteArgs(
    bookId: widget.bookId,
    kind: widget.kind,
    source: widget.source,
    autoOpenReader: widget.autoOpenReader,
    initialItem: widget.initialItem,
  );

  BookDetailNotifier get _notifier =>
      ref.read(bookDetailProvider(_args).notifier);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final args = _args;
    final state = ref.watch(bookDetailProvider(args));

    ref.listen<BookDetailNotice?>(
      bookDetailProvider(args).select((value) => value.notice),
      (previous, next) {
        if (next == null || next.id == previous?.id || !mounted) return;
        _showSnack(next.message, duration: next.duration);
      },
    );

    ref.listen<int>(
      bookDetailProvider(args).select((value) => value.autoOpenRequestId),
      (previous, next) {
        if (next <= (previous ?? 0) || !mounted) return;
        unawaited(_openLastPosition(replace: true));
      },
    );

    final palette = HomePalette.of(context);
    final desktop = TabletLayout.activeOf(context, minWidth: 840);
    final overlay =
        (palette.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: palette.canvas,
            );
    final authorTarget = state.authorTarget;
    final openAuthor = authorTarget == null
        ? null
        : () => unawaited(_openAuthor(authorTarget.id, authorTarget.name));

    final Widget page = desktop
        ? BookDetailDesktopView(
            state: state,
            scrollController: _scroll,
            onRefresh: () => _notifier.load(),
            onToggleShelf: () => unawaited(_notifier.toggleShelf()),
            onOpenAuthor: openAuthor,
            onSynopsisExpandedChanged: _notifier.setSynopsisExpanded,
            onToggleDownload: _notifier.toggleWholeBookDownload,
            onRead: () => unawaited(_openLastPosition()),
            onRetryDirectory: () => unawaited(_notifier.retryDirectory()),
            onToggleCatalogueOrder: () =>
                unawaited(_notifier.toggleCatalogueOrder()),
            onOpenChapter: (chapter) => unawaited(_openChapter(chapter)),
            onOpenDirectory: () => unawaited(_openDirectory()),
            onRetryReviews: () => unawaited(_notifier.retryReviews()),
            onLoadMoreComments: () => _notifier.loadMoreComments(),
            onOpenAllReviews: _openAllReviews,
          )
        : BookDetailClassicView(
            state: state,
            scrollController: _scroll,
            onRefresh: () => _notifier.load(),
            onToggleShelf: () => unawaited(_notifier.toggleShelf()),
            onOpenAiSettings: _openAiSettings,
            onOpenAuthor: openAuthor,
            onSynopsisExpandedChanged: _notifier.setSynopsisExpanded,
            onOpenDirectory: () => unawaited(_openDirectory()),
            onOpenChapter: (chapter) => unawaited(_openChapter(chapter)),
            onRetryReviews: () => unawaited(_notifier.retryReviews()),
            onLoadMoreComments: () => _notifier.loadMoreComments(),
            onOpenAllReviews: _openAllReviews,
            onRead: () => unawaited(_openLastPosition()),
            onShowDownloadSheet: () => unawaited(_showDownloadSheet()),
          );

    return AnnotatedRegion<SystemUiOverlayStyle>(value: overlay, child: page);
  }

  void _showSnack(String message, {Duration? duration}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      duration == null
          ? SnackBar(content: Text(message))
          : SnackBar(content: Text(message), duration: duration),
    );
  }

  void _openAiSettings() {
    final state = ref.read(bookDetailProvider(_args));
    if (state.allChapters.isEmpty) return;
    unawaited(
      context.pushPage<void>(
        AppRoutes.aiBookSettings,
        AiBookSettingsPage(
          bookId: state.contentId,
          title: state.item.title,
          chapters: state.allChapters,
        ),
      ),
    );
  }

  Future<void> _openAuthor(String authorId, String name) async {
    await context.pushPage<void>(
      AppRoutes.author,
      AuthorPage(authorId: authorId, fallbackName: name),
    );
    if (mounted) unawaited(_notifier.refreshResume());
  }

  Future<void> _openDirectory() async {
    final state = ref.read(bookDetailProvider(_args));
    if (state.allChapters.isEmpty) return;
    // Browsing the catalog supersedes a pending asynchronous resume action.
    _notifier.cancelPendingOpen();
    final chapter = await showDetailDirectory(
      context,
      chapters: state.allChapters,
      chapterUnit: state.chapterUnit,
      currentIndex: state.resumeIndex,
    );
    if (mounted && chapter != null) unawaited(_openChapter(chapter));
  }

  void _openAllReviews() {
    final state = ref.read(bookDetailProvider(_args));
    final notifier = _notifier;
    unawaited(
      showDetailReviewsSheet(
        context,
        bookId: state.contentId,
        title: state.bookDetail?.title.isNotEmpty == true
            ? state.bookDetail!.title
            : state.item.title,
        initialComments: state.comments,
        replyLoader: state.contentId.isEmpty
            ? null
            : notifier.fetchCommentReplies,
        loader: state.contentId.isEmpty ? null : notifier.fetchCommentsPage,
      ),
    );
  }

  /// 底栏「下载」：整本下载与离线缓存收进同一个弹层，手机上不再多摆按钮。
  Future<void> _showDownloadSheet() async {
    final state = ref.read(bookDetailProvider(_args));
    final palette = HomePalette.of(context);
    final progress = state.downloadProgress;
    final cached = state.cachedBook != null;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: homeSheetColor(palette),
      shape: homeSheetShape(palette),
      sheetAnimationStyle: AnimationStyle.noAnimation,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          key: const Key('detail_download_sheet'),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DetailSheetOption(
                key: const Key('detail_download_all'),
                icon: LucideIcons.download,
                title: '整本下载',
                subtitle: progress != null
                    ? '下载中 ${progress.completed}/${progress.total}'
                    : (state.allChapters.isEmpty
                          ? '目录加载中'
                          : '缓存全部 ${state.allChapters.length}${state.chapterUnit}'),
                enabled: state.allChapters.isNotEmpty,
                onTap: () {
                  Navigator.pop(sheetContext);
                  _notifier.toggleWholeBookDownload();
                },
              ),
              DetailSheetOption(
                key: const Key('detail_download_cached'),
                icon: LucideIcons.book_open,
                title: '离线缓存',
                subtitle: cached ? '用本地整本缓存直接阅读' : '暂无本地缓存',
                enabled: cached,
                onTap: () {
                  Navigator.pop(sheetContext);
                  unawaited(_readCached());
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openLastPosition({bool replace = false}) async {
    final index = await _notifier.resolveOpenLastPosition();
    if (!mounted || index == null) return;
    final state = ref.read(bookDetailProvider(_args));
    if (state.allChapters.isEmpty) return;
    final chapter =
        state.allChapters[index.clamp(0, state.allChapters.length - 1)];
    unawaited(_openChapter(chapter, replace: replace));
  }

  Future<void> _openChapter(Chapter chapter, {bool replace = false}) async {
    // An explicit chapter selection supersedes any pending resume lookup.
    _notifier.cancelPendingOpen(cancelHistory: true);
    final state = ref.read(bookDetailProvider(_args));
    final index = state.allChapters.indexWhere(
      (candidate) => candidate.itemId == chapter.itemId,
    );
    final startIndex = index < 0 ? 0 : index;
    // Production Hive repositories pass `null` to ReaderPage so it keeps its
    // live online mode (including paragraph ideas). Overridden in-memory
    // repositories in tests are forwarded directly so ReaderPage stays offline.
    final cacheRepo = ref.read(chapterCacheRepositoryProvider);
    final historyRepo = ref.read(readingHistoryRepositoryProvider);
    final customCache = cacheRepo is HiveChapterCacheRepository
        ? null
        : cacheRepo;
    final customHistory = historyRepo is HiveReadingHistoryRepository
        ? null
        : historyRepo;

    final page = switch (state.item.kind) {
      'manga' => ComicReaderPage(
        bookId: state.contentId,
        title: state.item.title,
        cover: state.item.cover,
        readerStore: customHistory,
        chapters: state.allChapters,
        startIndex: startIndex,
        // 阅读器内「加入书架」沿用它：书架 key 需要 id/kind 一致（#103）。
        shelfItem: state.item,
      ),
      _ => ReaderPage(
        bookDetail: state.bookDetail,
        bookId: state.contentId,
        title: state.item.title,
        cover: state.item.cover,
        readerStore: customHistory,
        chapters: state.allChapters,
        startIndex: startIndex,
        shelfItem: state.item,
        chapterCache: customCache,
      ),
    };
    final route = page is ComicReaderPage
        ? AppRoutes.comicReader
        : AppRoutes.reader;
    if (replace) {
      // 直接进入阅读：顶掉详情页，阅读器返回时回到点书的页面，而不是详情页。
      await context.replacePage<void>(route, page);
    } else {
      await context.pushPage<void>(route, page);
    }
    if (mounted) unawaited(_notifier.refreshResume());
  }

  Future<void> _readCached() async {
    final state = ref.read(bookDetailProvider(_args));
    final book = state.cachedBook;
    if (book == null) return;
    final opened = await openCachedBook(
      context,
      book: book,
      cache: ref.read(chapterCacheRepositoryProvider),
      readerStore: ref.read(readingHistoryRepositoryProvider),
      shelfItem: state.item,
    );
    if (!opened && mounted) {
      _showSnack('缓存已失效，请联网后重试');
    }
  }
}
