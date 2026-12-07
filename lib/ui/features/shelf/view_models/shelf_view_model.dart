import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../data/repositories/catalog_repository.dart';
import '../../../../data/repositories/chapter_cache_repository.dart';
import '../../../../data/repositories/preferences_repository.dart';
import '../../../../data/repositories/reading_history_repository.dart';
import '../../../../data/repositories/shelf_repository.dart';
import '../../../../models/book_detail.dart';
import '../../../../models/media_item.dart';
import '../../../../models/shelf_categories.dart';
import '../../../../models/shelf_identity.dart';
import '../../../../models/shelf_view_state.dart';
import '../../../../services/app_log.dart';
import '../../../../services/book_updates.dart';
import '../../../../services/chapter_cache_store.dart';
import '../../../../services/connectivity_status.dart';
import '../../../../services/imported_book_store.dart';
import '../../../../services/library_store.dart';
import '../../../../services/media_history_store.dart';
import '../../../../services/shelf_projection.dart';
import '../../../../services/shelf_store.dart';
import '../../../../services/update_check_gate.dart';
import 'shelf_entry.dart';

export '../../../../data/repositories/shelf_repository.dart'
    show ShelfLayoutMode;
export 'shelf_entry.dart';

/// Optional adapter for persisting shelf sort/filter/category preferences.
///
/// When omitted (e.g. headless unit tests), [ShelfViewModel] manages these
/// preferences purely in memory.
abstract interface class ShelfViewPreferencesAdapter {
  Listenable get listenable;
  ShelfSort get sort;
  ShelfReadingFilter get filter;
  ShelfSourceFilter get source;
  String categoryOf(ShelfTabScope scope);

  Future<void> load();
  Future<void> setSort(ShelfSort value);
  Future<void> setFilter(ShelfReadingFilter value);
  Future<void> setSource(ShelfSourceFilter value);
  Future<void> setCategoryOf(ShelfTabScope scope, String value);
}

/// Result returned after removing selected entries from the bookshelf.
@immutable
class ShelfRemoveResult {
  const ShelfRemoveResult({
    required this.removedCount,
    required this.undoRecords,
  });

  final int removedCount;
  final List<ShelfRecord> undoRecords;

  bool get isEmpty => removedCount == 0;
}

/// Immutable UI state snapshot for the Bookshelf / Library feature.
@immutable
class ShelfState {
  const ShelfState({
    this.activeTab = 0,
    this.shelfEntries = const <ShelfEntry>[],
    this.recentEntries = const <ShelfEntry>[],
    this.cachedEntries = const <CachedBookSummary>[],
    this.cachedContentKeys = const <String>{},
    this.cacheScanComplete = false,
    this.cacheScanFailed = false,
    this.groups = const <String, String>{},
    this.selectedGroupId = ShelfCategory.all,
    this.selectedHistoryGroupId = ShelfCategory.all,
    this.rawShelfCategory = ShelfCategory.all,
    this.rawHistoryCategory = ShelfCategory.all,
    this.sort = ShelfSort.recentRead,
    this.readingFilter = ShelfReadingFilter.all,
    this.sourceFilter = ShelfSourceFilter.all,
    this.kindFilter,
    this.layoutMode = ShelfLayoutMode.grid,
    this.editMode = false,
    this.selectedIds = const <String>{},
    this.todayMinutes = 0,
    this.isRefreshing = false,
    this.isImporting = false,
    this.isAssigningCategory = false,
    this.error,
  });

  static const int shelfTabIndex = 0;
  static const int historyTabIndex = 1;
  static const int cachedTabIndex = 2;

  final int activeTab;
  final List<ShelfEntry> shelfEntries;
  final List<ShelfEntry> recentEntries;
  final List<CachedBookSummary> cachedEntries;
  final Set<String> cachedContentKeys;
  final bool cacheScanComplete;
  final bool cacheScanFailed;
  final Map<String, String> groups;
  final String selectedGroupId;
  final String selectedHistoryGroupId;
  final String rawShelfCategory;
  final String rawHistoryCategory;
  final ShelfSort sort;
  final ShelfReadingFilter readingFilter;
  final ShelfSourceFilter sourceFilter;

  /// Media kind filter for the shelf tab: `null` (all), `'book'`, or `'manga'`.
  final String? kindFilter;
  final ShelfLayoutMode layoutMode;
  final bool editMode;
  final Set<String> selectedIds;
  final int todayMinutes;
  final bool isRefreshing;
  final bool isImporting;
  final bool isAssigningCategory;
  final String? error;

  ShelfTabScope get activeScope => scopeForTab(activeTab);

  static ShelfTabScope scopeForTab(int tab) =>
      tab == historyTabIndex ? ShelfTabScope.history : ShelfTabScope.shelf;

  String categoryForTab(int tab) =>
      tab == historyTabIndex ? selectedHistoryGroupId : selectedGroupId;

  String rawCategoryForScope(ShelfTabScope scope) =>
      scope == ShelfTabScope.history ? rawHistoryCategory : rawShelfCategory;

  int activeFilterCountForTab(int tab) {
    if (tab == historyTabIndex) return 0;
    return (sort != ShelfSort.recentRead ? 1 : 0) +
        (readingFilter != ShelfReadingFilter.all ? 1 : 0) +
        (sourceFilter != ShelfSourceFilter.all ? 1 : 0);
  }

  bool hasFiltersForTab(int tab) =>
      activeFilterCountForTab(tab) > 0 ||
      categoryForTab(tab) != ShelfCategory.all ||
      (tab == shelfTabIndex && kindFilter != null);

  bool get hasActiveFilters => hasFiltersForTab(activeTab);

  List<ShelfEntry> entriesForScope(ShelfTabScope scope) =>
      scope == ShelfTabScope.history ? recentEntries : shelfEntries;

  ShelfState copyWith({
    int? activeTab,
    List<ShelfEntry>? shelfEntries,
    List<ShelfEntry>? recentEntries,
    List<CachedBookSummary>? cachedEntries,
    Set<String>? cachedContentKeys,
    bool? cacheScanComplete,
    bool? cacheScanFailed,
    Map<String, String>? groups,
    String? selectedGroupId,
    String? selectedHistoryGroupId,
    String? rawShelfCategory,
    String? rawHistoryCategory,
    ShelfSort? sort,
    ShelfReadingFilter? readingFilter,
    ShelfSourceFilter? sourceFilter,
    String? kindFilter,
    bool clearKindFilter = false,
    ShelfLayoutMode? layoutMode,
    bool? editMode,
    Set<String>? selectedIds,
    int? todayMinutes,
    bool? isRefreshing,
    bool? isImporting,
    bool? isAssigningCategory,
    String? error,
    bool clearError = false,
  }) => ShelfState(
    activeTab: activeTab ?? this.activeTab,
    shelfEntries: shelfEntries != null
        ? List<ShelfEntry>.unmodifiable(shelfEntries)
        : this.shelfEntries,
    recentEntries: recentEntries != null
        ? List<ShelfEntry>.unmodifiable(recentEntries)
        : this.recentEntries,
    cachedEntries: cachedEntries != null
        ? List<CachedBookSummary>.unmodifiable(cachedEntries)
        : this.cachedEntries,
    cachedContentKeys: cachedContentKeys != null
        ? Set<String>.unmodifiable(cachedContentKeys)
        : this.cachedContentKeys,
    cacheScanComplete: cacheScanComplete ?? this.cacheScanComplete,
    cacheScanFailed: cacheScanFailed ?? this.cacheScanFailed,
    groups: groups != null
        ? Map<String, String>.unmodifiable(groups)
        : this.groups,
    selectedGroupId: selectedGroupId ?? this.selectedGroupId,
    selectedHistoryGroupId:
        selectedHistoryGroupId ?? this.selectedHistoryGroupId,
    rawShelfCategory: rawShelfCategory ?? this.rawShelfCategory,
    rawHistoryCategory: rawHistoryCategory ?? this.rawHistoryCategory,
    sort: sort ?? this.sort,
    readingFilter: readingFilter ?? this.readingFilter,
    sourceFilter: sourceFilter ?? this.sourceFilter,
    kindFilter: clearKindFilter ? null : (kindFilter ?? this.kindFilter),
    layoutMode: layoutMode ?? this.layoutMode,
    editMode: editMode ?? this.editMode,
    selectedIds: selectedIds != null
        ? Set<String>.unmodifiable(selectedIds)
        : this.selectedIds,
    todayMinutes: todayMinutes ?? this.todayMinutes,
    isRefreshing: isRefreshing ?? this.isRefreshing,
    isImporting: isImporting ?? this.isImporting,
    isAssigningCategory: isAssigningCategory ?? this.isAssigningCategory,
    error: clearError ? null : (error ?? this.error),
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ShelfState &&
        other.activeTab == activeTab &&
        listEquals(other.shelfEntries, shelfEntries) &&
        listEquals(other.recentEntries, recentEntries) &&
        listEquals(other.cachedEntries, cachedEntries) &&
        setEquals(other.cachedContentKeys, cachedContentKeys) &&
        other.cacheScanComplete == cacheScanComplete &&
        other.cacheScanFailed == cacheScanFailed &&
        mapEquals(other.groups, groups) &&
        other.selectedGroupId == selectedGroupId &&
        other.selectedHistoryGroupId == selectedHistoryGroupId &&
        other.rawShelfCategory == rawShelfCategory &&
        other.rawHistoryCategory == rawHistoryCategory &&
        other.sort == sort &&
        other.readingFilter == readingFilter &&
        other.sourceFilter == sourceFilter &&
        other.kindFilter == kindFilter &&
        other.layoutMode == layoutMode &&
        other.editMode == editMode &&
        setEquals(other.selectedIds, selectedIds) &&
        other.todayMinutes == todayMinutes &&
        other.isRefreshing == isRefreshing &&
        other.isImporting == isImporting &&
        other.isAssigningCategory == isAssigningCategory &&
        other.error == error;
  }

  @override
  int get hashCode => Object.hashAll([
    activeTab,
    Object.hashAll(shelfEntries),
    Object.hashAll(recentEntries),
    Object.hashAll(cachedEntries),
    Object.hashAllUnordered(cachedContentKeys),
    cacheScanComplete,
    cacheScanFailed,
    Object.hashAllUnordered(
      groups.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
    selectedGroupId,
    selectedHistoryGroupId,
    rawShelfCategory,
    rawHistoryCategory,
    sort,
    readingFilter,
    sourceFilter,
    kindFilter,
    layoutMode,
    editMode,
    Object.hashAllUnordered(selectedIds),
    todayMinutes,
    isRefreshing,
    isImporting,
    isAssigningCategory,
    error,
  ]);
}

/// Repository-backed MVVM ViewModel for the Bookshelf / Library screen.
///
/// Aggregates shelf records, reading history, offline cache summaries, custom
/// groups, layout mode, batch selection/editing, and book update checks
/// without importing UI widgets.
class ShelfViewModel extends ChangeNotifier {
  ShelfViewModel({
    required ShelfRepository shelfRepository,
    required ReadingHistoryRepository readingHistoryRepository,
    required ChapterCacheRepository chapterCacheRepository,
    required CatalogRepository catalogRepository,
    AppPreferencesRepository? preferencesRepository,
    ShelfViewPreferencesAdapter? viewPreferences,
    ChapterCache? cacheStoreOverride,
    Future<ConnectivityView> Function()? connectivity,
    BookChapterCountLoader? chapterCountLoader,
    this.updateCheckInterval = const Duration(minutes: 10),
    void Function(MediaItem item, {required bool onShelf})? onShelfSyncChanged,
    DateTime Function()? clock,
    bool initiallyVisible = true,
  }) : _shelfRepository = shelfRepository,
       _historyRepository = readingHistoryRepository,
       _cacheRepository = chapterCacheRepository,
       _catalog = catalogRepository,
       _preferences = preferencesRepository,
       _viewPrefs = viewPreferences,
       _cacheOverride = cacheStoreOverride,
       _connectivityProbe = connectivity,
       _chapterCount = chapterCountLoader,
       _syncCallback = onShelfSyncChanged,
       _clock = clock ?? DateTime.now,
       _visible = initiallyVisible,
       _categoryMatcher = _RepositoryCategoryMatcher(shelfRepository) {
    _attachRepositoryListeners();
    _state = _buildInitialState();
  }

  static const int tabCount = 3;

  final ShelfRepository _shelfRepository;
  final ReadingHistoryRepository _historyRepository;
  final ChapterCacheRepository _cacheRepository;
  final CatalogRepository _catalog;
  final AppPreferencesRepository? _preferences;
  final ShelfViewPreferencesAdapter? _viewPrefs;
  final ChapterCache? _cacheOverride;
  final Future<ConnectivityView> Function()? _connectivityProbe;
  final BookChapterCountLoader? _chapterCount;
  final Duration updateCheckInterval;
  final void Function(MediaItem item, {required bool onShelf})? _syncCallback;
  final DateTime Function() _clock;
  final ShelfCategoryMatcher _categoryMatcher;

  final UpdateCheckGate _updateChecks = UpdateCheckGate();
  final Map<String, int> _latestChapterCounts = <String, int>{};

  late ShelfState _state;
  ShelfState get state => _state;

  bool _visible;
  bool _disposed = false;

  Listenable? _historyListenable;
  Listenable? _readTimeListenable;
  Listenable? _shelfListenable;
  Listenable? _groupsListenable;
  Listenable? _layoutListenable;
  Listenable? _viewPrefsListenable;
  Listenable? _directReaderListenable;

  ShelfState _buildInitialState() {
    final layoutMode = _shelfRepository.layoutMode;
    final viewPrefs = _viewPrefs;
    final rawShelf =
        viewPrefs?.categoryOf(ShelfTabScope.shelf) ?? ShelfCategory.all;
    final rawHistory =
        viewPrefs?.categoryOf(ShelfTabScope.history) ?? ShelfCategory.all;
    return ShelfState(
      layoutMode: layoutMode,
      groups: _shelfRepository.groups,
      rawShelfCategory: rawShelf,
      rawHistoryCategory: rawHistory,
      selectedGroupId:
          _shelfRepository.resolveCategory(rawShelf) ?? ShelfCategory.all,
      selectedHistoryGroupId:
          _shelfRepository.resolveCategory(rawHistory) ?? ShelfCategory.all,
      sort: viewPrefs?.sort ?? ShelfSort.recentRead,
      readingFilter: viewPrefs?.filter ?? ShelfReadingFilter.all,
      sourceFilter: viewPrefs?.source ?? ShelfSourceFilter.all,
    );
  }

  void _attachRepositoryListeners() {
    _historyListenable = _historyRepository.historyListenable
      ?..addListener(_onStoreChanged);
    _readTimeListenable = _historyRepository.readTimeListenable
      ?..addListener(_onReadTimeChanged);
    _shelfListenable = _shelfRepository.shelfListenable
      ..addListener(_onStoreChanged);
    _groupsListenable = _shelfRepository.groupsListenable
      ..addListener(_onStoreChanged);
    _layoutListenable = _shelfRepository.layoutListenable
      ..addListener(_onStoreChanged);
    _viewPrefsListenable = _viewPrefs?.listenable
      ?..addListener(_onStoreChanged);
    _directReaderListenable = _preferences?.shelfDirectReaderListenable
      ?..addListener(_onStoreChanged);
  }

  void _emit(ShelfState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  /// Bootstraps persisted layout/view/open preferences, initial snapshot, and
  /// offline cache scan.
  Future<void> initialize() async {
    unawaited(_shelfRepository.loadLayout());
    final prefs = _preferences;
    if (prefs != null) {
      unawaited(prefs.loadBookOpenPreferences());
    }
    if (_visible) {
      reload();
    }
    await _loadViewPreferences();
    await scanCache();
  }

  Future<void> _loadViewPreferences() async {
    final viewPrefs = _viewPrefs;
    if (viewPrefs == null) return;
    try {
      await viewPrefs.load();
    } catch (_) {
      // Keep defaults when view preferences fail to load.
    }
    if (!_disposed) reload();
  }

  void setVisible(bool visible) {
    if (_visible == visible) return;
    _visible = visible;
    if (visible) {
      reload();
      unawaited(refreshUpdates());
      if (!_state.cacheScanComplete) {
        unawaited(scanCache());
      }
    }
  }

  void _onStoreChanged() {
    if (_visible) reload();
  }

  void _onReadTimeChanged() {
    if (!_visible) return;
    final minutes = _computeTodayReadMinutes();
    if (minutes != _state.todayMinutes) {
      _emit(_state.copyWith(todayMinutes: minutes));
    }
  }

  /// Re-reads repositories and rebuilds the immutable [ShelfState] snapshot.
  void reload() {
    if (_disposed) return;
    final history = _historyRepository.historySnapshot();
    final byIdentity = <String, Map<String, dynamic>>{
      for (final entry in history)
        ShelfIdentity.contentKeyFor(
          entry['kind']?.toString() ?? 'book',
          historyContentId(entry),
          source: historySource(entry),
        ): entry,
    };

    final records = _shelfRepository.records();
    final shelfEntries = [
      for (final record in records)
        ShelfEntry.fromRecord(
          record,
          byIdentity[ShelfIdentity.contentKeyOf(record.item)],
          latestChapterCount:
              _latestChapterCounts[ShelfIdentity.contentKeyOf(record.item)],
          cached: _isCached(record.item),
        ),
    ];
    final recentEntries = [
      for (final entry in history) ShelfEntry.fromHistory(entry),
    ];

    final available = {
      for (final entry in switch (_state.activeTab) {
        ShelfState.historyTabIndex => recentEntries,
        _ => shelfEntries,
      })
        entry.selectionKey,
    };
    final prunedSelected = {
      for (final key in _state.selectedIds)
        if (available.contains(key)) key,
    };

    final viewPrefs = _viewPrefs;
    final rawShelf =
        viewPrefs?.categoryOf(ShelfTabScope.shelf) ?? _state.rawShelfCategory;
    final rawHistory =
        viewPrefs?.categoryOf(ShelfTabScope.history) ??
        _state.rawHistoryCategory;
    final resolvedShelf =
        _shelfRepository.resolveCategory(rawShelf) ?? ShelfCategory.all;
    final resolvedHistory =
        _shelfRepository.resolveCategory(rawHistory) ?? ShelfCategory.all;

    _emit(
      _state.copyWith(
        shelfEntries: shelfEntries,
        recentEntries: recentEntries,
        groups: _shelfRepository.groups,
        rawShelfCategory: rawShelf,
        rawHistoryCategory: rawHistory,
        selectedGroupId: resolvedShelf,
        selectedHistoryGroupId: resolvedHistory,
        sort: viewPrefs?.sort ?? _state.sort,
        readingFilter: viewPrefs?.filter ?? _state.readingFilter,
        sourceFilter: viewPrefs?.source ?? _state.sourceFilter,
        layoutMode: _shelfRepository.layoutMode,
        selectedIds: prunedSelected,
        todayMinutes: _computeTodayReadMinutes(),
      ),
    );
  }

  bool _isCached(MediaItem item) =>
      _state.cacheScanComplete &&
      item.kind == 'book' &&
      item.source == ShelfIdentity.fanqie &&
      _state.cachedContentKeys.contains(ShelfIdentity.contentKeyOf(item));

  int _computeTodayReadMinutes() {
    final now = _clock();
    final key = '${now.year}-${now.month}-${now.day}';
    var seconds = 0.0;
    for (final days in _historyRepository.readTimeSnapshot().values) {
      seconds += days[key] ?? 0;
    }
    return seconds ~/ 60;
  }

  // --- Projections & read-only helpers --------------------------------------

  List<ShelfEntry> get visibleEntries => visibleEntriesForTab(_state.activeTab);

  List<ShelfEntry> visibleEntriesForTab(int tab) {
    if (tab == ShelfState.cachedTabIndex) return const [];
    final category = _state.categoryForTab(tab);
    final facts = ShelfFilterFacts(
      cachedContentKeys: _state.cachedContentKeys,
      cacheScanComplete: _state.cacheScanComplete,
    );
    switch (tab) {
      case ShelfState.historyTabIndex:
        return [
          for (final entry in _state.recentEntries)
            if (_categoryMatcher.matchesKey(
              entry.contentKey,
              entry.author,
              category,
            ))
              entry,
        ];
      default:
        return ShelfProjection.apply(
          [
            for (final entry in _state.shelfEntries)
              if (_state.kindFilter == null ||
                  entry.item.kind == _state.kindFilter)
                entry,
          ],
          sort: _state.sort,
          reading: _state.readingFilter,
          source: _state.sourceFilter,
          category: category,
          facts: facts,
          categories: _categoryMatcher,
        );
    }
  }

  bool isGroupEmptyForTab(int tab) {
    if (tab != ShelfState.shelfTabIndex) return false;
    final category = _state.categoryForTab(tab);
    if (category == ShelfCategory.all) return false;
    return !_state.shelfEntries.any(
      (entry) =>
          _categoryMatcher.matchesKey(entry.contentKey, entry.author, category),
    );
  }

  bool get allVisibleSelected {
    final entries = visibleEntries;
    return entries.isNotEmpty &&
        entries.every(
          (entry) => _state.selectedIds.contains(entry.selectionKey),
        );
  }

  bool get isGroupsReady => _shelfRepository.isGroupsReady;

  String groupNameOf(String category) => _shelfRepository.groupNameOf(category);

  String groupOfKey(String contentKey) =>
      _shelfRepository.groupOfKey(contentKey);

  String categoryForSheet(ShelfTabScope scope) {
    final raw = _state.rawCategoryForScope(scope);
    return _shelfRepository.resolveCategory(raw) ?? raw;
  }

  bool get hapticsEnabled => _preferences?.hapticsEnabled ?? false;

  bool get shelfDirectReader =>
      _preferences?.shelfDirectReaderListenable.value ?? false;

  Future<void> loadBookOpenPreferences() async {
    await _preferences?.loadBookOpenPreferences();
  }

  Future<ImportedBook?> loadImportedBook(String id) =>
      _shelfRepository.importedBook(id);

  Future<String> loadImportedChapterText(String bookId, String chapterId) =>
      _shelfRepository.importedChapterText(bookId, chapterId);

  // --- Tabs, filters, groups & layout commands ------------------------------

  void selectTab(int tab) {
    if (tab == _state.activeTab || tab < 0 || tab >= tabCount) return;
    _emit(
      _state.copyWith(
        activeTab: tab,
        editMode: false,
        selectedIds: const <String>{},
      ),
    );
    if (tab == ShelfState.shelfTabIndex) {
      unawaited(refreshUpdates());
    }
  }

  void setKindFilter(String? kind) {
    if (kind == _state.kindFilter) return;
    _emit(_state.copyWith(kindFilter: kind, clearKindFilter: kind == null));
  }

  Future<void> selectGroup(String groupId) =>
      setCategory(_state.activeScope, groupId);

  Future<void> setCategory(ShelfTabScope scope, String category) async {
    final viewPrefs = _viewPrefs;
    if (viewPrefs != null) {
      await viewPrefs.setCategoryOf(scope, category);
      if (!_disposed) reload();
      return;
    }
    final resolved =
        _shelfRepository.resolveCategory(category) ?? ShelfCategory.all;
    if (scope == ShelfTabScope.history) {
      _emit(
        _state.copyWith(
          rawHistoryCategory: category,
          selectedHistoryGroupId: resolved,
        ),
      );
    } else {
      _emit(
        _state.copyWith(rawShelfCategory: category, selectedGroupId: resolved),
      );
    }
  }

  Future<void> setSort(ShelfSort value) async {
    final viewPrefs = _viewPrefs;
    if (viewPrefs != null) {
      await viewPrefs.setSort(value);
      if (!_disposed) reload();
      return;
    }
    _emit(_state.copyWith(sort: value));
  }

  Future<void> setReadingFilter(ShelfReadingFilter value) async {
    final viewPrefs = _viewPrefs;
    if (viewPrefs != null) {
      await viewPrefs.setFilter(value);
      if (!_disposed) reload();
      return;
    }
    _emit(_state.copyWith(readingFilter: value));
  }

  Future<void> setSourceFilter(ShelfSourceFilter value) async {
    final viewPrefs = _viewPrefs;
    if (viewPrefs != null) {
      await viewPrefs.setSource(value);
      if (!_disposed) reload();
      return;
    }
    _emit(_state.copyWith(sourceFilter: value));
  }

  Future<void> clearFilters() async {
    await setSort(ShelfSort.recentRead);
    await setReadingFilter(ShelfReadingFilter.all);
    await setSourceFilter(ShelfSourceFilter.all);
    await setCategory(_state.activeScope, ShelfCategory.all);
    if (_state.activeTab == ShelfState.shelfTabIndex &&
        _state.kindFilter != null) {
      setKindFilter(null);
    }
  }

  Future<void> setLayoutMode(ShelfLayoutMode mode) async {
    if (_state.layoutMode != mode) {
      _emit(_state.copyWith(layoutMode: mode));
    }
    await _shelfRepository.setLayoutMode(mode);
  }

  // --- Selection & edit mode commands ---------------------------------------

  void enterEdit([ShelfEntry? entry]) {
    final nextSelected = Set<String>.of(_state.selectedIds);
    if (entry != null) {
      nextSelected.add(entry.selectionKey);
    }
    _emit(_state.copyWith(editMode: true, selectedIds: nextSelected));
  }

  void exitEdit() {
    if (!_state.editMode && _state.selectedIds.isEmpty) return;
    _emit(_state.copyWith(editMode: false, selectedIds: const <String>{}));
  }

  void toggleSelected(String selectionKey) {
    final nextSelected = Set<String>.of(_state.selectedIds);
    if (!nextSelected.add(selectionKey)) {
      nextSelected.remove(selectionKey);
    }
    _emit(_state.copyWith(selectedIds: nextSelected));
  }

  void toggleSelectAll() {
    final entries = visibleEntries;
    final keys = [for (final entry in entries) entry.selectionKey];
    final nextSelected = Set<String>.of(_state.selectedIds);
    if (allVisibleSelected) {
      nextSelected.removeAll(keys);
    } else {
      nextSelected.addAll(keys);
    }
    _emit(_state.copyWith(selectedIds: nextSelected));
  }

  void setAssigningCategory(bool value) {
    if (_state.isAssigningCategory == value) return;
    _emit(_state.copyWith(isAssigningCategory: value));
  }

  Set<String> selectedContentKeysForScope(ShelfTabScope scope) => {
    for (final entry in _state.entriesForScope(scope))
      if (_state.selectedIds.contains(entry.selectionKey)) entry.contentKey,
  };

  Future<String> assignKeysToCategory(
    Set<String> keys,
    String category, {
    required ShelfTabScope scope,
  }) async {
    await _shelfRepository.assignKeys(keys, category);
    if (!_disposed &&
        _state.activeScope == scope &&
        _state.editMode &&
        setEquals(_state.selectedIds, keys)) {
      exitEdit();
    }
    if (!_disposed) reload();
    return _shelfRepository.groupNameOf(category);
  }

  // --- Batch removal, undo, history deletion & local import -----------------

  Future<ShelfRemoveResult> removeSelectedFromShelf() async {
    final selected = [
      for (final entry in _state.shelfEntries)
        if (_state.selectedIds.contains(entry.selectionKey)) entry,
    ];
    if (selected.isEmpty) {
      return const ShelfRemoveResult(removedCount: 0, undoRecords: []);
    }
    final records = [
      for (final entry in selected)
        ShelfRecord(
          item: entry.item,
          addedAt: DateTime.fromMillisecondsSinceEpoch(entry.addedAt),
        ),
    ];
    final keys = [for (final entry in selected) ShelfStore.keyOf(entry.item)];
    final localEntries = [
      for (final entry in selected)
        if (entry.isLocal) entry,
    ];
    final removedKeys = {for (final entry in selected) entry.selectionKey};

    _emit(
      _state.copyWith(
        editMode: false,
        selectedIds: const <String>{},
        shelfEntries: [
          for (final entry in _state.shelfEntries)
            if (!removedKeys.contains(entry.selectionKey)) entry,
        ],
        clearError: true,
      ),
    );

    try {
      await _shelfRepository.removeKeys(keys);
      for (final entry in selected) {
        if (!entry.isLocal) {
          _syncCallback?.call(entry.item, onShelf: false);
        }
      }
      if (localEntries.isNotEmpty) {
        try {
          await _shelfRepository.removeAssignments(
            localEntries.map((entry) => entry.contentKey),
          );
        } catch (error, stack) {
          AppLog.w('shelf', '清理本地书分组失败', error: error, stack: stack);
        }
      }
      for (final entry in localEntries) {
        try {
          await _shelfRepository.deleteImportedBook(entry.item.id);
        } catch (error, stack) {
          AppLog.w('shelf', '删除本地书文件失败', error: error, stack: stack);
        }
      }
      return ShelfRemoveResult(
        removedCount: selected.length,
        undoRecords: List<ShelfRecord>.unmodifiable(records),
      );
    } catch (error) {
      if (!_disposed) {
        _emit(_state.copyWith(error: '移出书架失败，请重试'));
        reload();
      }
      rethrow;
    }
  }

  Future<void> undoRemoveFromShelf(List<ShelfRecord> records) async {
    try {
      await _shelfRepository.restoreAll(records);
      for (final record in records) {
        _syncCallback?.call(record.item, onShelf: true);
      }
      if (!_disposed) reload();
    } catch (_) {
      if (!_disposed) {
        _emit(_state.copyWith(error: '撤销失败，请重新添加'));
        reload();
      }
      rethrow;
    }
  }

  Future<int> deleteSelectedHistory() async {
    final selected = [
      for (final entry in _state.recentEntries)
        if (_state.selectedIds.contains(entry.selectionKey)) entry,
    ];
    if (selected.isEmpty) return 0;
    final targets = [
      for (final entry in selected)
        (
          contentId: entry.contentId,
          kind: entry.item.kind,
          source: entry.item.source,
        ),
    ];
    final removedKeys = {for (final entry in selected) entry.selectionKey};

    _emit(
      _state.copyWith(
        editMode: false,
        selectedIds: const <String>{},
        recentEntries: [
          for (final entry in _state.recentEntries)
            if (!removedKeys.contains(entry.selectionKey)) entry,
        ],
        clearError: true,
      ),
    );

    try {
      await _historyRepository.removeHistoryEntries(targets);
      return selected.length;
    } catch (_) {
      if (!_disposed) {
        _emit(_state.copyWith(error: '删除失败，请重试'));
        reload();
      }
      rethrow;
    }
  }

  Future<void> clearHistory() async {
    try {
      await _historyRepository.clearHistory();
      if (!_disposed) reload();
    } catch (_) {
      if (!_disposed) {
        _emit(_state.copyWith(error: '清空失败，请重试'));
      }
      rethrow;
    }
  }

  Future<ImportedBook?> importLocalBook() async {
    if (_state.isImporting) return null;
    _emit(_state.copyWith(isImporting: true, clearError: true));
    try {
      final book = await _shelfRepository.pickAndImportBook();
      if (book == null || _disposed) return null;
      await _shelfRepository.add(book.toMediaItem());
      if (!_disposed) reload();
      return book;
    } finally {
      if (!_disposed) {
        _emit(_state.copyWith(isImporting: false));
      }
    }
  }

  // --- Offline cache scan & book update checks ------------------------------

  Future<void> scanCache() async {
    if (_state.cacheScanFailed) {
      _emit(_state.copyWith(cacheScanFailed: false, clearError: true));
    }
    final override = _cacheOverride;
    try {
      final List<CachedBookSummary> books;
      if (override is ChapterCacheStore) {
        books = await override.books();
      } else if (override == null) {
        books = await _cacheRepository.books();
      } else {
        if (!_disposed) {
          _emit(
            _state.copyWith(
              cachedEntries: const [],
              cachedContentKeys: const {},
              cacheScanComplete: true,
              cacheScanFailed: false,
            ),
          );
          reload();
        }
        return;
      }
      if (_disposed) return;
      final cachedKeys = {
        for (final summary in books)
          ShelfIdentity.contentKeyFor('book', summary.book.id),
      };
      _emit(
        _state.copyWith(
          cachedEntries: books,
          cachedContentKeys: cachedKeys,
          cacheScanComplete: true,
          cacheScanFailed: false,
          clearError: true,
        ),
      );
      reload();
    } catch (error, stack) {
      AppLog.w('shelf', '离线缓存扫描失败', error: error, stack: stack);
      if (!_disposed) {
        _emit(_state.copyWith(cacheScanFailed: true, error: '离线缓存暂不可用'));
      }
    }
  }

  Future<void> refreshUpdates({bool force = false}) => _updateChecks.run(
    _checkUpdates,
    interval: updateCheckInterval,
    force: force,
  );

  Future<int> _fetchChapterCount(String bookId) async {
    final loader = _chapterCount;
    if (loader != null) return loader(bookId);
    final payload = await _catalog.detailRaw(bookId);
    return BookDetail.fromPayload(payload).serialCount;
  }

  Future<void> _checkUpdates() async {
    if (_disposed) return;
    _emit(_state.copyWith(isRefreshing: true, clearError: true));
    try {
      final cache = _cacheOverride ?? _cacheRepository;
      final books = [
        for (final entry in _state.shelfEntries)
          if (entry.item.kind == 'book' &&
              entry.item.source == ShelfIdentity.fanqie &&
              !ImportedBookStore.isLocalBookId(entry.item.id))
            entry.item,
      ];
      var changed = false;
      for (final item in books) {
        final key = ShelfIdentity.contentKeyOf(item);
        try {
          final book = await cache.savedCatalogue(item.id);
          if (_disposed) return;
          if (book != null &&
              book.chapters.length > (_latestChapterCounts[key] ?? 0)) {
            _latestChapterCounts[key] = book.chapters.length;
            changed = true;
          }
        } catch (error) {
          AppLog.d('shelf', '读取离线目录失败：${item.id} ($error)');
        }
      }
      if (_disposed) return;
      if (changed && _visible) {
        reload();
        changed = false;
      }
      if (_cacheOverride == null || _chapterCount != null) {
        final network = await (_connectivityProbe ?? probeConnectivity)();
        if (network?.online == true) {
          for (var i = 0; i < books.length; i += 3) {
            if (_disposed || !_visible) break;
            await Future.wait(
              books.skip(i).take(3).map((item) async {
                final key = ShelfIdentity.contentKeyOf(item);
                try {
                  final count = await _fetchChapterCount(item.id);
                  if (_disposed || count <= 0) return;
                  if (_latestChapterCounts[key] != count) changed = true;
                  _latestChapterCounts[key] = count;
                } catch (_) {
                  // A single book failure never wipes progress or blocks others.
                }
              }),
            );
          }
        }
      }
      if (_disposed) return;
      if (changed && _visible) reload();
    } finally {
      if (!_disposed) {
        _emit(_state.copyWith(isRefreshing: false));
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _historyListenable?.removeListener(_onStoreChanged);
    _readTimeListenable?.removeListener(_onReadTimeChanged);
    _shelfListenable?.removeListener(_onStoreChanged);
    _groupsListenable?.removeListener(_onStoreChanged);
    _layoutListenable?.removeListener(_onStoreChanged);
    _viewPrefsListenable?.removeListener(_onStoreChanged);
    _directReaderListenable?.removeListener(_onStoreChanged);
    super.dispose();
  }
}

class _RepositoryCategoryMatcher implements ShelfCategoryMatcher {
  const _RepositoryCategoryMatcher(this._repository);

  final ShelfRepository _repository;

  @override
  bool matchesKey(String contentKey, String author, String category) {
    if (category.startsWith(ShelfCategory.authorPrefix)) {
      final name = shelfCategoryAuthor(category);
      return name != null && shelfAuthorName(author) == name;
    }
    return category == ShelfCategory.all ||
        _repository.groupOfKey(contentKey) == category;
  }
}
