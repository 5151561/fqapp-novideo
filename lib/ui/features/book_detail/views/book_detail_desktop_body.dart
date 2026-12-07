import 'dart:async';

import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../models/media_item.dart';
import '../../../../widgets/detail/desktop_detail_directory.dart';
import '../../../../widgets/detail/detail_archive.dart';
import '../../../../widgets/detail/detail_description.dart';
import '../../../../widgets/detail/detail_hero.dart';
import '../../../../widgets/detail/detail_id_row.dart';
import '../../../../widgets/detail/detail_states.dart';
import '../../../../widgets/detail/detail_style.dart';
import '../../../../widgets/home/home_design.dart';
import '../../../../widgets/home/home_media_card.dart';
import '../../../../widgets/home/home_shelf.dart';
import '../view_models/book_detail_state.dart';
import 'book_detail_classic_body.dart';

/// Wide desktop/tablet reading workspace layout for [BookDetailPage].
class BookDetailDesktopView extends StatelessWidget {
  const BookDetailDesktopView({
    super.key,
    required this.state,
    required this.scrollController,
    required this.onRefresh,
    required this.onToggleShelf,
    required this.onOpenAuthor,
    required this.onSynopsisExpandedChanged,
    required this.onToggleDownload,
    required this.onRead,
    required this.onRetryDirectory,
    required this.onToggleCatalogueOrder,
    required this.onOpenChapter,
    required this.onOpenDirectory,
    required this.onRetryReviews,
    required this.onLoadMoreComments,
    required this.onOpenAllReviews,
  });

  final BookDetailState state;
  final ScrollController scrollController;
  final Future<void> Function() onRefresh;
  final VoidCallback onToggleShelf;
  final VoidCallback? onOpenAuthor;
  final ValueChanged<bool> onSynopsisExpandedChanged;
  final VoidCallback onToggleDownload;
  final VoidCallback onRead;
  final VoidCallback onRetryDirectory;
  final VoidCallback onToggleCatalogueOrder;
  final ValueChanged<Chapter> onOpenChapter;
  final VoidCallback onOpenDirectory;
  final VoidCallback onRetryReviews;
  final Future<void> Function() onLoadMoreComments;
  final VoidCallback onOpenAllReviews;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final compact = MediaQuery.sizeOf(context).width < 1100;
    final child = !state.supported
        ? const BookDetailStateCard(
            icon: LucideIcons.file_question_mark,
            title: '暂不支持此内容类型',
            message: '可以返回继续发现其他故事。',
          )
        : state.loading
        ? BookDetailLoadingView(palette: palette)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context, palette),
              const SizedBox(height: 14),
              _actionStrip(palette),
              const SizedBox(height: 18),
              _cards(palette, compact: compact),
            ],
          );

    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(title: Text(state.item.title)),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1240),
          child: RefreshIndicator(
            onRefresh: onRefresh,
            color: Colors.black,
            backgroundColor: palette.surface,
            child: SingleChildScrollView(
              key: Key(
                compact ? 'desktop-detail-compact' : 'desktop-detail-workspace',
              ),
              controller: scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                compact ? 16 : 24,
                compact ? 16 : 24,
                compact ? 16 : 24,
                32,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }

  Widget _panel(HomePalette palette, Widget child, {Key? key}) => Material(
    key: key,
    color: palette.surface,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: palette.line),
    ),
    child: child,
  );

  Widget _heading(
    HomePalette palette, {
    required String title,
    required String kicker,
    Widget? trailing,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                kicker,
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 10,
                  letterSpacing: 1.1,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );

  Widget _header(BuildContext context, HomePalette palette) => _panel(
    palette,
    Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DetailHero(
            item: state.item,
            detail: state.bookDetail,
            onOpenAuthor: onOpenAuthor,
            lastChapterTitle: state.latestChapterTitle,
            desktop: true,
            compactDesktop: MediaQuery.sizeOf(context).width < 1100,
            horizontalDesktop: true,
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: palette.line),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 8,
            children: [
              DetailShelfPill(
                inShelf: state.onShelf,
                enabled: !state.loading && state.supported,
                onTap: onToggleShelf,
                keyName: 'detail_shelf_button_desktop',
              ),
              DetailIdRow(id: state.contentId, compact: true),
            ],
          ),
        ],
      ),
    ),
    key: const Key('desktop_detail_masthead'),
  );

  Widget? get _archiveProgress {
    final index = state.resumeIndex;
    if (index == null || state.allChapters.isEmpty) return null;
    final number = (index + 1).clamp(1, state.allChapters.length);
    final percent = (number / state.allChapters.length * 100).round();
    final time = state.resumeTimeLabel();
    return DetailArchiveProgress(
      number: number,
      total: state.allChapters.length,
      percent: percent,
      label: time == null || time.isEmpty
          ? '已读 $percent%'
          : '已读 $percent% · $time',
    );
  }

  Widget _resume(HomePalette palette) {
    final index = state.resumeIndex;
    final progress = _archiveProgress;
    final chapter =
        index != null && index >= 0 && index < state.allChapters.length
        ? state.allChapters[index].title
        : state.directoryCountLabel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          index == null ? '尚未开始' : '接着上次读到的地方',
          style: TextStyle(
            color: palette.muted,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: .3,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          chapter,
          key: const Key('desktop_detail_resume_title'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.ink,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        ...?(progress == null
            ? null
            : <Widget>[const SizedBox(height: 8), progress]),
      ],
    );
  }

  Widget _downloadButton(HomePalette palette) => OutlinedButton.icon(
    key: const Key('detail_download_button_desktop'),
    onPressed: state.loading || state.allChapters.isEmpty
        ? null
        : onToggleDownload,
    style: detailOutlineButtonStyle(palette, minimumSize: const Size(108, 44)),
    icon: const Icon(LucideIcons.download, size: 16),
    label: Text(state.downloadProgress == null ? '下载' : '下载中'),
  );

  Widget _actions(HomePalette palette, {required bool stacked}) {
    final primary = FilledButton.icon(
      key: const Key('detail_read_button_desktop'),
      onPressed: state.opening || state.loading || state.allChapters.isEmpty
          ? null
          : onRead,
      style: detailPrimaryButtonStyle(
        palette,
        minimumSize: const Size.fromHeight(44),
      ),
      icon: Icon(homeKindIcon(state.item.kind), size: 18),
      label: Text(
        state.opening ? '正在打开…' : state.readBarLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          primary,
          if (state.isBook) ...[
            const SizedBox(height: 8),
            _downloadButton(palette),
          ],
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(width: 204, child: primary),
        if (state.isBook) ...[
          const SizedBox(width: 8),
          _downloadButton(palette),
        ],
      ],
    );
  }

  Widget _actionStrip(HomePalette palette) => _panel(
    palette,
    Padding(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked = constraints.maxWidth < 940;
          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _resume(palette),
                const SizedBox(height: 14),
                _actions(palette, stacked: true),
              ],
            );
          }
          return Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 20),
                  child: _resume(palette),
                ),
              ),
              _actions(palette, stacked: false),
            ],
          );
        },
      ),
    ),
    key: const Key('desktop_detail_actions'),
  );

  Widget _synopsis(HomePalette palette) => _panel(
    palette,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(palette, title: '作品简介', kicker: 'SYNOPSIS'),
        Divider(height: 1, color: palette.line),
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: state.detailError == null
              ? DetailDescription(
                  text: state.synopsisText,
                  desktop: true,
                  showHeader: false,
                  expanded: state.synopsisExpanded,
                  onExpandedChanged: onSynopsisExpandedChanged,
                )
              : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: homeGutter),
                  child: DetailInlineError(
                    message: state.detailError!,
                    onRetry: () => unawaited(onRefresh()),
                  ),
                ),
        ),
        const SizedBox(height: 18),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Divider(height: 1, color: palette.line),
        ),
        if (state.reviewsError != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: BookDetailReviewsSection(
              state: state,
              palette: palette,
              showEmpty: true,
              flush: true,
              onRetryReviews: onRetryReviews,
              onLoadMoreComments: onLoadMoreComments,
              onOpenAllReviews: onOpenAllReviews,
            ),
          )
        else if (state.hasReviews)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: BookDetailReviewsSection(
              state: state,
              palette: palette,
              showEmpty: false,
              flush: true,
              onRetryReviews: onRetryReviews,
              onLoadMoreComments: onLoadMoreComments,
              onOpenAllReviews: onOpenAllReviews,
            ),
          )
        else ...[
          _heading(
            palette,
            title: '读者书评',
            kicker: 'REVIEWS',
            trailing: Text(
              '暂无',
              style: TextStyle(color: palette.muted, fontSize: 12),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: BookDetailEmptyReviews(palette: palette),
          ),
        ],
      ],
    ),
    key: const Key('desktop_detail_synopsis'),
  );

  Widget _directory() => DesktopDetailDirectory(
    chapters: state.allChapters,
    currentIndex: state.resumeIndex,
    countLabel: state.directoryCountLabel,
    reversed: state.catalogueReversed,
    orderSaving: state.catalogueOrderSaving,
    error: state.directoryError,
    retrying: state.directoryRetrying,
    onRetry: state.directoryError == null ? null : onRetryDirectory,
    onToggleOrder: onToggleCatalogueOrder,
    onSelected: (index) => onOpenChapter(state.allChapters[index]),
    onOpenAll: onOpenDirectory,
  );

  Widget _cards(HomePalette palette, {required bool compact}) => LayoutBuilder(
    builder: (context, constraints) {
      if (compact || constraints.maxWidth < 900) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _synopsis(palette),
            const SizedBox(height: 16),
            _directory(),
          ],
        );
      }
      return Row(
        key: const Key('desktop_detail_workspace_columns'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 9, child: _synopsis(palette)),
          const SizedBox(width: 16),
          Expanded(flex: 11, child: _directory()),
        ],
      );
    },
  );
}
