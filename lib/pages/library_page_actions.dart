part of 'library_page.dart';

/// 书架页的 UI 动作胶水：路由导航、确认弹层、SnackBar 反馈，以及将用户意图
/// 转发给 [ShelfViewModel]。
mixin _LibraryPageActions on _LibraryPageStateBase {
  ShelfTabScope get _scope => _shelfState.activeScope;

  String _categoryForTab(int tab) => _shelfState.categoryForTab(tab);

  String get _categoryForSheet => _viewModel.categoryForSheet(_scope);

  void _selectTab(int tab) => _viewModel.selectTab(tab);

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _persist(
    Future<void> Function() action, {
    String message = '设置已更新，但未能保存',
  }) async {
    try {
      await action();
    } catch (_) {
      _showSnack(message);
    }
  }

  Future<void> _openFilterSheet() async {
    await showJellySheet<void>(
      context: context,
      reduceMotion: _reduceMotion,
      heightFactor: .82,
      builder: (sheet) => ListenableBuilder(
        listenable: _viewModel,
        builder: (context, _) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: ShelfFilterOptions(
            sort: _shelfState.sort,
            reading: _shelfState.readingFilter,
            source: _shelfState.sourceFilter,
            cachedAvailable: _shelfState.cacheScanComplete,
            onSort: (value) => _persist(() => _viewModel.setSort(value)),
            onReading: (value) =>
                _persist(() => _viewModel.setReadingFilter(value)),
            onSource: (value) =>
                _persist(() => _viewModel.setSourceFilter(value)),
          ),
        ),
      ),
    );
  }

  Future<void> _openCategorySheet() async {
    final store = _shelfGroupStore;
    final scope = _scope;
    final items = [
      for (final entry in _shelfState.entriesForScope(scope)) entry.item,
    ];
    final result = await showShelfGroupsSheet(
      context,
      store: store,
      selected: _categoryForSheet,
      reduceMotion: _reduceMotion,
      items: items,
    );
    if (!mounted || result == null || !store.isReady) return;
    await _persist(
      () => _viewModel.setCategory(scope, result),
      message: '分类已更新，但未能保存',
    );
  }

  Future<void> _clearFilters() async {
    await _persist(() => _viewModel.setSort(ShelfSort.recentRead));
    await _persist(() => _viewModel.setReadingFilter(ShelfReadingFilter.all));
    await _persist(() => _viewModel.setSourceFilter(ShelfSourceFilter.all));
    await _persist(() => _viewModel.setCategory(_scope, ShelfCategory.all));
    if (mounted &&
        _tab == ShelfState.shelfTabIndex &&
        _shelfState.kindFilter != null) {
      _viewModel.setKindFilter(null);
    }
  }

  Future<void> _importLocalBook() async {
    if (_shelfState.isImporting) return;
    try {
      final book = await _viewModel.importLocalBook();
      if (book == null || !mounted) return;
      _showSnack('已导入《${book.title}》');
    } catch (e) {
      if (mounted) {
        final message = e is FormatException ? e.message : '请重试';
        _showSnack('导入失败：$message');
      }
    }
  }

  void _openSearch() {
    Navigator.push(
      context,
      SearchRoute.open<void>(context, builder: (_) => const SearchPage()),
    );
  }

  Future<void> _open(MediaItem item, {bool importedResume = false}) async {
    if (isShuqiItem(item)) {
      if (await _openCached(item) || !mounted) return;
      if (await openRecentBook(
        context,
        item,
        cache: widget.cacheStore,
        readerStore: widget.readerStore,
        directoryLoader: widget.directoryLoader,
      )) {
        return;
      }
      if (!mounted) return;
      await openBookDetail(context, item, entry: BookOpenEntry.shelf);
      return;
    }
    if (ImportedBookStore.isLocalBookId(item.id)) {
      await _openLocalBook(item);
      return;
    }
    await _viewModel.loadBookOpenPreferences();
    if (!mounted) return;
    if (item.source == ShelfIdentity.fanqie &&
        (importedResume || _viewModel.shelfDirectReader) &&
        await openRecentBook(
          context,
          item,
          cache: widget.cacheStore,
          readerStore: widget.readerStore,
          directoryLoader: widget.directoryLoader,
        )) {
      return;
    }
    if (!mounted) return;
    if (item.source == ShelfIdentity.fanqie && await _openCached(item)) return;
    if (!mounted) return;
    if (importedResume) {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => DetailPage(
            item: item,
            readerStore: widget.readerStore,
            autoOpenReader: true,
          ),
        ),
      );
      return;
    }
    await openBookDetail(context, item, entry: BookOpenEntry.shelf);
  }

  Future<void> _openLocalBook(MediaItem item) async {
    final book = await _viewModel.loadImportedBook(item.id);
    if (!mounted) return;
    if (book == null || book.chapters.isEmpty) {
      _showSnack('本地书籍文件不可用');
      return;
    }
    final readerStore = widget.readerStore ?? _readingHistoryRepository;
    Map<String, dynamic>? saved;
    try {
      saved = await ReaderHistory(readerStore).load(book.id);
    } catch (_) {}
    if (!mounted) return;
    var startIndex = book.chapters.indexWhere(
      (chapter) => chapter.itemId == saved?['chapterId']?.toString(),
    );
    if (startIndex < 0) {
      final episode = num.tryParse(saved?['episode']?.toString() ?? '');
      startIndex = episode != null && episode.isFinite
          ? episode.toInt().clamp(0, book.chapters.length - 1).toInt()
          : 0;
    }
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ReaderPage(
          bookId: book.id,
          title: book.title,
          chapters: book.chapters,
          startIndex: startIndex,
          localOnly: true,
          readerStore: readerStore,
          chapterLoader: (chapter) =>
              _viewModel.loadImportedChapterText(book.id, chapter.itemId),
        ),
      ),
    );
  }

  Future<bool> _openCached(MediaItem item) async {
    if (item.source != ShelfIdentity.fanqie && !isShuqiItem(item)) return false;
    final cache = widget.cacheStore ?? _chapterCacheRepository;
    final book = await cachedBookForOfflineOpen(
      item,
      cache: cache,
      connectivity: await (widget.connectivity ?? currentConnectivity)(),
    );
    if (book == null || !mounted) return false;
    return openCachedBook(
      context,
      book: book,
      cache: cache,
      readerStore: widget.readerStore,
      shelfItem: item,
    );
  }

  void _openCachedBooks() => _selectTab(_cachedTabIndex);

  List<ShelfEntry> get _visibleEntries => _viewModel.visibleEntries;

  List<ShelfEntry> _visibleEntriesForTab(int tab) =>
      _viewModel.visibleEntriesForTab(tab);

  void _toggleSelected(ShelfEntry entry) =>
      _viewModel.toggleSelected(entry.selectionKey);

  void _toggleSelectAll() => _viewModel.toggleSelectAll();

  void _enterEdit([ShelfEntry? entry]) => _viewModel.enterEdit(entry);

  void _exitEdit() => _viewModel.exitEdit();

  void _longPress(ShelfEntry entry) {
    if (_viewModel.hapticsEnabled) {
      HapticFeedback.mediumImpact();
    }
    _enterEdit(entry);
  }

  void _tap(ShelfEntry entry) {
    if (_editing) {
      _toggleSelected(entry);
    } else {
      _open(entry.item, importedResume: entry.importedResume);
    }
  }

  Future<void> _moveToCategory() async {
    if (_shelfState.isAssigningCategory) return;
    final scope = _scope;
    final keys = _viewModel.selectedContentKeysForScope(scope);
    if (keys.isEmpty) return;
    if (!_viewModel.isGroupsReady) {
      _showSnack('分类暂不可用，请稍后再试');
      return;
    }
    final groups = {for (final key in keys) _viewModel.groupOfKey(key)};
    _viewModel.setAssigningCategory(true);
    try {
      final category = await chooseShelfCategory(
        context,
        store: _shelfGroupStore,
        selected: groups.length == 1 ? groups.single : ShelfCategory.all,
        reduceMotion: _reduceMotion,
      );
      if (!mounted || category == null || _scope != scope || !_editing) return;
      final groupName = await _viewModel.assignKeysToCategory(
        keys,
        category,
        scope: scope,
      );
      if (!mounted) return;
      _showSnack('已移至「$groupName」');
    } catch (error, stack) {
      AppLog.w('shelf', '移动分类失败', error: error, stack: stack);
      _showSnack(error is FormatException ? error.message : '移动分类失败，请重试');
    } finally {
      if (mounted) _viewModel.setAssigningCategory(false);
    }
  }

  Future<void> _removeFromShelf() async {
    final ShelfRemoveResult result;
    try {
      result = await _viewModel.removeSelectedFromShelf();
    } catch (_) {
      _showSnack('移出书架失败，请重试');
      return;
    }
    if (result.isEmpty || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已移出 ${result.removedCount} 本，阅读记录会保留'),
        duration: const Duration(seconds: 4),
        persist: MediaQuery.accessibleNavigationOf(context),
        action: SnackBarAction(
          key: const Key('shelf-undo-button'),
          label: '撤销',
          onPressed: () => _undoRemove(result.undoRecords),
        ),
      ),
    );
  }

  Future<void> _undoRemove(List<ShelfRecord> records) async {
    try {
      await _viewModel.undoRemoveFromShelf(records);
    } catch (_) {
      _showSnack('撤销失败，请重新添加');
    }
  }

  Future<void> _deleteHistory() async {
    final selectedCount = _shelfState.recentEntries
        .where((entry) => _selected.contains(entry.selectionKey))
        .length;
    if (selectedCount == 0) return;
    final confirmed = await confirmArchiveAction(
      context,
      title: '删除历史记录',
      message: '确定删除选中的 $selectedCount 条记录吗？此操作无法撤销。',
      confirmLabel: '删除',
      reduceMotion: _reduceMotion,
      destructive: true,
      confirmKey: const Key('history-delete-confirm'),
      cancelKey: const Key('history-delete-cancel'),
    );
    if (!confirmed || !mounted) return;
    try {
      await _viewModel.deleteSelectedHistory();
    } catch (_) {
      _showSnack('删除失败，请重试');
    }
  }

  Future<void> _confirmClear() async {
    final confirmed = await confirmArchiveAction(
      context,
      title: '清空历史',
      message: '确定清空全部阅读历史吗？',
      confirmLabel: '清空',
      reduceMotion: _reduceMotion,
      destructive: false,
      confirmKey: const Key('clear-history-confirm'),
      cancelKey: const Key('clear-history-cancel'),
    );
    if (!confirmed || !mounted) return;
    try {
      await _viewModel.clearHistory();
    } catch (_) {
      _showSnack('清空失败，请重试');
    }
  }
}
