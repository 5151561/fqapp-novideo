import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/routes.dart';
import '../../../../data/repositories/repositories.dart';
import '../../../../models/media_item.dart';
import '../../../../models/shelf_categories.dart';
import '../../../../models/shelf_identity.dart';
import '../../../../models/shelf_view_state.dart';
import '../../../../models/shuqi_book.dart';
import '../../../../pages/cached_book_reader.dart';
import '../../../../pages/reader_page.dart';
import '../../../../services/app_log.dart';
import '../../../../services/book_open_preferences.dart';
import '../../../../services/book_updates.dart';
import '../../../../services/chapter_cache_store.dart';
import '../../../../services/connectivity_status.dart';
import '../../../../services/imported_book_store.dart';
import '../../../../services/library_store.dart';
import '../../../../services/reader_history.dart';
import '../../../../services/shelf_group_store.dart';
import '../../../../services/shelf_store.dart';
import '../../../../widgets/shelf/shelf_design.dart';
import '../../../../widgets/shelf/shelf_groups_sheet.dart';
import '../../../../widgets/wenku/shelf_options_sheet.dart';
import '../../../../widgets/wenku/wenku_overlay.dart';
import '../../book_detail/book_detail_navigation.dart';
import '../view_models/shelf_view_model.dart';
import 'library_classic_widgets.dart';

/// UI action coordinator for the Bookshelf / Library screen.
///
/// Handles route navigation, confirmation sheets, SnackBar feedback, and
/// forwards domain commands to [ShelfViewModel] using pre-captured repository
/// dependencies (never calling `.instance` or touching `ref` across `await`).
class LibraryActions {
  const LibraryActions({
    required this.viewModel,
    required this.readingHistoryRepository,
    required this.chapterCacheRepository,
    required this.shelfGroupStore,
    required this.connectivityChecker,
    this.cacheStoreOverride,
    this.readerStoreOverride,
    this.connectivityOverride,
    this.directoryLoaderOverride,
  });

  final ShelfViewModel viewModel;
  final ReadingHistoryRepository readingHistoryRepository;
  final ChapterCacheRepository chapterCacheRepository;
  final ShelfGroupStore shelfGroupStore;
  final Future<ConnectivityView> Function() connectivityChecker;
  final ChapterCache? cacheStoreOverride;
  final ReaderStore? readerStoreOverride;
  final Future<ConnectivityView> Function()? connectivityOverride;
  final BookDirectoryLoader? directoryLoaderOverride;

  ShelfState get _state => viewModel.state;

  void showSnack(BuildContext context, String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> persist(
    BuildContext context,
    Future<void> Function() action, {
    String message = '设置已更新，但未能保存',
  }) async {
    try {
      await action();
    } catch (_) {
      if (context.mounted) showSnack(context, message);
    }
  }

  void setClassicLayout(BuildContext context, BookshelfLayout layout) {
    unawaited(
      persist(
        context,
        () => viewModel.setLayoutMode(ShelfLayoutMode.values[layout.index]),
        message: '布局已更新，但未能保存',
      ),
    );
  }

  void handleClassicMenu(BuildContext context, ClassicMenuAction action) {
    final layout = action.layout;
    if (layout != null) {
      setClassicLayout(context, layout);
      return;
    }
    switch (action) {
      case ClassicMenuAction.importBook:
        unawaited(importLocalBook(context));
      case ClassicMenuAction.cachedBooks:
        openCachedBooks();
      case ClassicMenuAction.filter:
        unawaited(openFilterSheet(context));
      case ClassicMenuAction.categories:
        unawaited(openCategorySheet(context));
      case ClassicMenuAction.clearFilters:
        unawaited(clearFilters(context));
      case ClassicMenuAction.edit:
        viewModel.enterEdit();
      case ClassicMenuAction.clearHistory:
        unawaited(confirmClearHistory(context));
      case ClassicMenuAction.switchGrid:
      case ClassicMenuAction.switchDouble:
      case ClassicMenuAction.switchList:
        break;
    }
  }

  Future<void> openFilterSheet(BuildContext context) async {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    await showJellySheet<void>(
      context: context,
      reduceMotion: reduceMotion,
      heightFactor: .82,
      builder: (sheet) => ListenableBuilder(
        listenable: viewModel,
        builder: (sheetContext, _) {
          final state = viewModel.state;
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: ShelfFilterOptions(
              sort: state.sort,
              reading: state.readingFilter,
              source: state.sourceFilter,
              cachedAvailable: state.cacheScanComplete,
              onSort: (value) =>
                  persist(sheetContext, () => viewModel.setSort(value)),
              onReading: (value) => persist(
                sheetContext,
                () => viewModel.setReadingFilter(value),
              ),
              onSource: (value) =>
                  persist(sheetContext, () => viewModel.setSourceFilter(value)),
            ),
          );
        },
      ),
    );
  }

  Future<void> openCategorySheet(BuildContext context) async {
    final store = shelfGroupStore;
    final scope = _state.activeScope;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final items = [
      for (final entry in _state.entriesForScope(scope)) entry.item,
    ];
    final result = await showShelfGroupsSheet(
      context,
      store: store,
      selected: viewModel.categoryForSheet(scope),
      reduceMotion: reduceMotion,
      items: items,
    );
    if (!context.mounted || result == null || !store.isReady) return;
    await persist(
      context,
      () => viewModel.setCategory(scope, result),
      message: '分类已更新，但未能保存',
    );
  }

  Future<void> clearFilters(BuildContext context) async {
    await persist(context, () => viewModel.setSort(ShelfSort.recentRead));
    if (!context.mounted) return;
    await persist(
      context,
      () => viewModel.setReadingFilter(ShelfReadingFilter.all),
    );
    if (!context.mounted) return;
    await persist(
      context,
      () => viewModel.setSourceFilter(ShelfSourceFilter.all),
    );
    if (!context.mounted) return;
    await persist(
      context,
      () => viewModel.setCategory(_state.activeScope, ShelfCategory.all),
    );
    if (context.mounted &&
        _state.activeTab == ShelfState.shelfTabIndex &&
        _state.kindFilter != null) {
      viewModel.setKindFilter(null);
    }
  }

  Future<void> importLocalBook(BuildContext context) async {
    if (_state.isImporting) return;
    try {
      final book = await viewModel.importLocalBook();
      if (book == null || !context.mounted) return;
      showSnack(context, '已导入《${book.title}》');
    } catch (e) {
      if (context.mounted) {
        final message = e is FormatException ? e.message : '请重试';
        showSnack(context, '导入失败：$message');
      }
    }
  }

  void openSearch(BuildContext context) {
    context.push<void>(AppRoutes.search);
  }

  Future<void> open(
    BuildContext context,
    MediaItem item, {
    bool importedResume = false,
  }) async {
    if (isShuqiItem(item)) {
      if (await _openCached(context, item) || !context.mounted) return;
      if (await openRecentBook(
        context,
        item,
        cache: cacheStoreOverride,
        readerStore: readerStoreOverride,
        directoryLoader: directoryLoaderOverride,
      )) {
        return;
      }
      if (!context.mounted) return;
      await openBookDetail(context, item, entry: BookOpenEntry.shelf);
      return;
    }
    if (ImportedBookStore.isLocalBookId(item.id)) {
      await _openLocalBook(context, item);
      return;
    }
    await viewModel.loadBookOpenPreferences();
    if (!context.mounted) return;
    if (item.source == ShelfIdentity.fanqie &&
        (importedResume || viewModel.shelfDirectReader) &&
        await openRecentBook(
          context,
          item,
          cache: cacheStoreOverride,
          readerStore: readerStoreOverride,
          directoryLoader: directoryLoaderOverride,
        )) {
      return;
    }
    if (!context.mounted) return;
    if (item.source == ShelfIdentity.fanqie &&
        await _openCached(context, item)) {
      return;
    }
    if (!context.mounted) return;
    if (importedResume) {
      await pushBookDetail(context, item, autoOpenReader: true);
      return;
    }
    await openBookDetail(context, item, entry: BookOpenEntry.shelf);
  }

  Future<void> _openLocalBook(BuildContext context, MediaItem item) async {
    final book = await viewModel.loadImportedBook(item.id);
    if (!context.mounted) return;
    if (book == null || book.chapters.isEmpty) {
      showSnack(context, '本地书籍文件不可用');
      return;
    }
    final readerStore = readerStoreOverride ?? readingHistoryRepository;
    Map<String, dynamic>? saved;
    try {
      saved = await ReaderHistory(readerStore).load(book.id);
    } catch (error) {
      AppLog.w('library', '读取本地书籍阅读进度失败，回退第一章', error: error);
    }
    if (!context.mounted) return;
    var startIndex = book.chapters.indexWhere(
      (chapter) => chapter.itemId == saved?['chapterId']?.toString(),
    );
    if (startIndex < 0) {
      final episode = num.tryParse(saved?['episode']?.toString() ?? '');
      startIndex = episode != null && episode.isFinite
          ? episode.toInt().clamp(0, book.chapters.length - 1).toInt()
          : 0;
    }
    await context.pushPage<void>(
      AppRoutes.reader,
      ReaderPage(
        bookId: book.id,
        title: book.title,
        chapters: book.chapters,
        startIndex: startIndex,
        localOnly: true,
        readerStore: readerStore,
        chapterLoader: (chapter) =>
            viewModel.loadImportedChapterText(book.id, chapter.itemId),
      ),
    );
  }

  Future<bool> _openCached(BuildContext context, MediaItem item) async {
    if (item.source != ShelfIdentity.fanqie && !isShuqiItem(item)) return false;
    final cache = cacheStoreOverride ?? chapterCacheRepository;
    final connectivity = await (connectivityOverride ?? connectivityChecker)();
    if (!context.mounted) return false;
    final book = await cachedBookForOfflineOpen(
      item,
      cache: cache,
      connectivity: connectivity,
    );
    if (book == null || !context.mounted) return false;
    return openCachedBook(
      context,
      book: book,
      cache: cache,
      readerStore: readerStoreOverride,
      shelfItem: item,
    );
  }

  void openCachedBooks() => viewModel.selectTab(ShelfState.cachedTabIndex);

  void longPress(ShelfEntry entry) {
    if (viewModel.hapticsEnabled) {
      HapticFeedback.mediumImpact();
    }
    viewModel.enterEdit(entry);
  }

  void tap(BuildContext context, ShelfEntry entry) {
    if (_state.editMode) {
      viewModel.toggleSelected(entry.selectionKey);
    } else {
      unawaited(
        open(context, entry.item, importedResume: entry.importedResume),
      );
    }
  }

  Future<void> moveToCategory(BuildContext context) async {
    if (_state.isAssigningCategory) return;
    final scope = _state.activeScope;
    final keys = viewModel.selectedContentKeysForScope(scope);
    if (keys.isEmpty) return;
    if (!viewModel.isGroupsReady) {
      showSnack(context, '分类暂不可用，请稍后再试');
      return;
    }
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final groups = {for (final key in keys) viewModel.groupOfKey(key)};
    viewModel.setAssigningCategory(true);
    try {
      final category = await chooseShelfCategory(
        context,
        store: shelfGroupStore,
        selected: groups.length == 1 ? groups.single : ShelfCategory.all,
        reduceMotion: reduceMotion,
      );
      if (!context.mounted ||
          category == null ||
          _state.activeScope != scope ||
          !_state.editMode) {
        return;
      }
      final groupName = await viewModel.assignKeysToCategory(
        keys,
        category,
        scope: scope,
      );
      if (!context.mounted) return;
      showSnack(context, '已移至「$groupName」');
    } catch (error, stack) {
      AppLog.w('shelf', '移动分类失败', error: error, stack: stack);
      if (context.mounted) {
        showSnack(
          context,
          error is FormatException ? error.message : '移动分类失败，请重试',
        );
      }
    } finally {
      if (context.mounted) viewModel.setAssigningCategory(false);
    }
  }

  Future<void> removeFromShelf(BuildContext context) async {
    final ShelfRemoveResult result;
    try {
      result = await viewModel.removeSelectedFromShelf();
    } catch (_) {
      if (context.mounted) showSnack(context, '移出书架失败，请重试');
      return;
    }
    if (result.isEmpty || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text('已移出 ${result.removedCount} 本，阅读记录会保留'),
        duration: const Duration(seconds: 4),
        persist: MediaQuery.accessibleNavigationOf(context),
        action: SnackBarAction(
          key: const Key('shelf-undo-button'),
          label: '撤销',
          onPressed: () =>
              unawaited(_undoRemove(messenger, result.undoRecords)),
        ),
      ),
    );
  }

  Future<void> _undoRemove(
    ScaffoldMessengerState messenger,
    List<ShelfRecord> records,
  ) async {
    try {
      await viewModel.undoRemoveFromShelf(records);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('撤销失败，请重新添加')));
    }
  }

  Future<void> deleteHistory(BuildContext context) async {
    final selected = _state.selectedIds;
    final selectedCount = _state.recentEntries
        .where((entry) => selected.contains(entry.selectionKey))
        .length;
    if (selectedCount == 0) return;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final confirmed = await confirmArchiveAction(
      context,
      title: '删除历史记录',
      message: '确定删除选中的 $selectedCount 条记录吗？此操作无法撤销。',
      confirmLabel: '删除',
      reduceMotion: reduceMotion,
      destructive: true,
      confirmKey: const Key('history-delete-confirm'),
      cancelKey: const Key('history-delete-cancel'),
    );
    if (!confirmed || !context.mounted) return;
    try {
      await viewModel.deleteSelectedHistory();
    } catch (_) {
      if (context.mounted) showSnack(context, '删除失败，请重试');
    }
  }

  Future<void> confirmClearHistory(BuildContext context) async {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final confirmed = await confirmArchiveAction(
      context,
      title: '清空历史',
      message: '确定清空全部阅读历史吗？',
      confirmLabel: '清空',
      reduceMotion: reduceMotion,
      destructive: false,
      confirmKey: const Key('clear-history-confirm'),
      cancelKey: const Key('clear-history-cancel'),
    );
    if (!confirmed || !context.mounted) return;
    try {
      await viewModel.clearHistory();
    } catch (_) {
      if (context.mounted) showSnack(context, '清空失败，请重试');
    }
  }
}
