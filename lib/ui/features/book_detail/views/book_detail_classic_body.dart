import 'dart:async';

import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../models/media_item.dart';
import '../../../../widgets/detail/classic_detail_directory_section.dart';
import '../../../../widgets/detail/classic_detail_read_bar.dart';
import '../../../../widgets/detail/detail_description.dart';
import '../../../../widgets/detail/detail_hero.dart';
import '../../../../widgets/detail/detail_id_row.dart';
import '../../../../widgets/detail/detail_reviews.dart';
import '../../../../widgets/detail/detail_states.dart';
import '../../../../widgets/home/home_design.dart';
import '../../../../widgets/home/home_shelf.dart';
import '../../../../widgets/wenku/wenku_ui.dart';
import '../view_models/book_detail_state.dart';

/// Classic phone layout for [BookDetailPage].
///
/// Presentation-only widget: all state comes from [state] and all user actions
/// are forwarded through callbacks to [BookDetailPage] / [BookDetailNotifier].
class BookDetailClassicView extends StatelessWidget {
  const BookDetailClassicView({
    super.key,
    required this.state,
    required this.scrollController,
    required this.onRefresh,
    required this.onToggleShelf,
    required this.onOpenAiSettings,
    required this.onOpenAuthor,
    required this.onSynopsisExpandedChanged,
    required this.onOpenDirectory,
    required this.onOpenChapter,
    required this.onRetryReviews,
    required this.onLoadMoreComments,
    required this.onOpenAllReviews,
    required this.onRead,
    required this.onShowDownloadSheet,
  });

  final BookDetailState state;
  final ScrollController scrollController;
  final Future<void> Function() onRefresh;
  final VoidCallback onToggleShelf;
  final VoidCallback onOpenAiSettings;
  final VoidCallback? onOpenAuthor;
  final ValueChanged<bool> onSynopsisExpandedChanged;
  final VoidCallback onOpenDirectory;
  final ValueChanged<Chapter> onOpenChapter;
  final VoidCallback onRetryReviews;
  final Future<void> Function() onLoadMoreComments;
  final VoidCallback onOpenAllReviews;
  final VoidCallback onRead;
  final VoidCallback onShowDownloadSheet;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return Scaffold(
      key: const Key('detail_classic_page'),
      backgroundColor: palette.canvas,
      appBar: _buildAppBar(context, palette),
      body: _buildBody(context, palette),
      bottomNavigationBar: ClassicDetailReadBar(
        label: state.readBarLabel,
        opening: state.opening,
        enabled:
            state.supported && !state.loading && state.allChapters.isNotEmpty,
        actionsEnabled: state.supported && state.isBook,
        onRead: onRead,
        onDownload: state.isBook ? onShowDownloadSheet : null,
        download: state.isBook ? state.downloadProgress : null,
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context, HomePalette palette) =>
      AppBar(
        backgroundColor: palette.canvas,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        toolbarHeight: 52,
        leadingWidth: 56,
        leading: Padding(
          // 左 8 + 48dp 热区 = leadingWidth 56；留 10 会把热区挤成 46dp。
          padding: const EdgeInsets.only(left: 8),
          child: Center(
            child: IconButton(
              key: const Key('detail_classic_back'),
              tooltip: '返回',
              onPressed: () => Navigator.maybePop(context),
              style: IconButton.styleFrom(
                foregroundColor: palette.ink,
                fixedSize: const Size(36, 36),
                minimumSize: const Size(36, 36),
                padding: EdgeInsets.zero,
              ),
              icon: const Icon(LucideIcons.chevron_left, size: 20),
            ),
          ),
        ),
        titleSpacing: 0,
        title: Text(
          state.pageTitle,
          key: const Key('detail_page_title'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.ink,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          if (state.isBook && state.allChapters.isNotEmpty)
            IconButton(
              key: const Key('detail_action_ai'),
              tooltip: '本书 AI 阅读优化',
              onPressed: onOpenAiSettings,
              icon: const Icon(LucideIcons.sparkles, size: 20),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Center(
              child: DetailShelfPill(
                inShelf: state.onShelf,
                enabled: !state.loading && state.supported,
                onTap: onToggleShelf,
                minTapHeight: 48,
              ),
            ),
          ),
        ],
      );

  Widget _buildBody(BuildContext context, HomePalette palette) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 840),
      // The mockup resets CSS letter-spacing to normal; Material's body styles
      // carry 0.25, which reflows CJK paragraphs by a character per line.
      child: DefaultTextStyle.merge(
        style: const TextStyle(letterSpacing: 0),
        child: RefreshIndicator(
          onRefresh: onRefresh,
          color: Colors.black,
          backgroundColor: palette.surface,
          child: CustomScrollView(
            key: const Key('detail_scroll'),
            controller: scrollController,
            physics: const ClampingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(
                child: DetailHero(
                  item: state.item,
                  detail: state.bookDetail,
                  onOpenAuthor: onOpenAuthor,
                  lastChapterTitle: state.latestChapterTitle,
                  // 标签整宽下移只针对窄屏手机;≥600dp 的经典平板版式保持原样。
                  tagsBelowCover: MediaQuery.sizeOf(context).width < 600,
                ),
              ),
              SliverToBoxAdapter(
                child: !state.supported
                    ? const Padding(
                        padding: EdgeInsets.symmetric(horizontal: homeGutter),
                        child: BookDetailStateCard(
                          icon: LucideIcons.file_question_mark,
                          title: '暂不支持此内容类型',
                          message: '可以返回继续发现其他故事。',
                        ),
                      )
                    : state.loading
                    ? BookDetailLoadingView(palette: palette)
                    : _buildContent(palette),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _buildContent(HomePalette palette) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _buildIntroSection(),
      _buildDirectorySection(),
      BookDetailReviewsSection(
        state: state,
        palette: palette,
        showEmpty: false,
        onRetryReviews: onRetryReviews,
        onLoadMoreComments: onLoadMoreComments,
        onOpenAllReviews: onOpenAllReviews,
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: homeGutter),
        child: DetailIdRow(id: state.contentId),
      ),
    ],
  );

  Widget _buildIntroSection() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (state.detailError != null) ...[
        const DetailSectionHeader(title: '简介'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: homeGutter),
          child: DetailInlineError(
            message: state.detailError!,
            onRetry: () => unawaited(onRefresh()),
          ),
        ),
      ] else
        DetailDescription(
          text: state.synopsisText,
          expanded: state.synopsisExpanded,
          onExpandedChanged: onSynopsisExpandedChanged,
        ),
    ],
  );

  Widget _buildDirectorySection() => ClassicDetailDirectorySection(
    statusLabel: state.classicDirectoryStatus,
    catalogueComplete: true,
    preview: state.classicPreviewChapters,
    currentIndex: state.classicPreviewCurrentIndex,
    resumeIndex: state.resumeIndex,
    chapterCount: state.allChapters.length,
    readTimeLabel: state.resumeTimeLabel(),
    error: state.directoryError,
    onOpenAll: onOpenDirectory,
    onRetry: () => unawaited(onRefresh()),
    onOpenChapter: onOpenChapter,
  );
}

/// Shared review block used by both classic phone and desktop detail layouts.
class BookDetailReviewsSection extends StatelessWidget {
  const BookDetailReviewsSection({
    super.key,
    required this.state,
    required this.palette,
    required this.showEmpty,
    required this.onRetryReviews,
    required this.onLoadMoreComments,
    required this.onOpenAllReviews,
    this.flush = false,
  });

  final BookDetailState state;
  final HomePalette palette;
  final bool showEmpty;
  final VoidCallback onRetryReviews;
  final Future<void> Function() onLoadMoreComments;
  final VoidCallback onOpenAllReviews;
  final bool flush;

  @override
  Widget build(BuildContext context) {
    if (state.reviewsError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!flush)
            const DetailSectionHeader(title: '书评')
          else
            const ArchiveSection(
              title: '书评',
              code: '03 / REVIEWS',
              subtitle: '',
            ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: flush ? 0 : homeGutter),
            child: DetailInlineError(
              message: state.reviewsError!,
              onRetry: onRetryReviews,
            ),
          ),
        ],
      );
    }
    if (!state.hasReviews) {
      return showEmpty
          ? BookDetailEmptyReviews(palette: palette)
          : const SizedBox.shrink();
    }
    return DetailReviews(
      page: state.comments,
      detail: state.bookDetail,
      bookId: state.contentId,
      onLoadMore: state.comments.hasMore ? onLoadMoreComments : null,
      onOpenAll: onOpenAllReviews,
      loadingMore: state.commentsLoadingMore,
      flush: flush,
    );
  }
}

class BookDetailEmptyReviews extends StatelessWidget {
  const BookDetailEmptyReviews({super.key, required this.palette});

  final HomePalette palette;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Text(
      '还没有读者评论',
      style: TextStyle(color: palette.muted, fontSize: 13),
    ),
  );
}

class BookDetailLoadingView extends StatelessWidget {
  const BookDetailLoadingView({super.key, required this.palette});

  final HomePalette palette;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const DetailSkeleton(),
      Padding(
        padding: const EdgeInsets.fromLTRB(homeGutter, 18, homeGutter, 24),
        child: Text(
          '正在加载书籍与目录',
          style: TextStyle(color: palette.muted, fontSize: 13),
        ),
      ),
    ],
  );
}

class BookDetailStateCard extends StatelessWidget {
  const BookDetailStateCard({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        children: [
          Icon(icon, color: palette.muted, size: 30),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: palette.ink,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.muted, fontSize: 13, height: 1.6),
          ),
        ],
      ),
    );
  }
}
