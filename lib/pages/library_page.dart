import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/providers.dart';
import '../data/repositories/repositories.dart';
import '../models/media_item.dart';
import '../models/shelf_categories.dart';
import '../models/shelf_identity.dart';
import '../models/shelf_view_state.dart';
import '../models/shuqi_book.dart';
import '../services/app_log.dart';
import '../services/app_theme.dart';
import '../services/book_open_preferences.dart';
import '../services/book_updates.dart';
import '../services/cached_library.dart';
import '../services/chapter_cache_store.dart';
import '../services/connectivity_status.dart';
import '../services/fanqie_sync_service.dart';
import '../services/imported_book_store.dart';
import '../services/library_store.dart';
import '../services/reader_history.dart';
import '../services/shelf_group_store.dart';
import '../services/shelf_store.dart';
import '../services/shelf_view_store.dart';
import '../services/shell_visibility.dart';
import '../ui/core/eink/eink_ui.dart';
import '../ui/features/shelf/view_models/shelf_view_model.dart';
import '../widgets/bookshelf_card.dart';
import '../widgets/home/home_design.dart';
import '../widgets/shelf/shelf_design.dart';
import '../widgets/shelf/shelf_groups_sheet.dart';
import '../widgets/shelf/shelf_kind_filter.dart';
import '../widgets/sliding_tab_indicator.dart';
import '../widgets/tab_swipe_area.dart';
import '../widgets/tablet_layout.dart';
import '../widgets/wenku/shelf_options_sheet.dart';
import '../widgets/wenku/src/app_text.dart';
import '../widgets/wenku/wenku_overlay.dart';
import 'cached_book_reader.dart';
import 'detail_page.dart';
import 'library_cached_view.dart';
import 'reader_page.dart';
import 'search_page.dart';

part 'library_classic_chrome.dart';
part 'library_classic_views.dart';
part 'library_classic_widgets.dart';
part 'library_page_actions.dart';

/// 经典主题 tab 下划线在两个标签之间滑动所需的时间。
const _classicUnderlineDuration = Duration(milliseconds: 300);

/// 书架页（统一经典 E-Ink 布局），通过 [ShelfViewModel] 与仓储层解耦。
class LibraryPage extends StatefulWidget {
  /// 空书架上的「去书城找书」要切到首页 tab；由 RootShell 注入，测试里可以为
  /// 空，此时按钮不响应。
  final VoidCallback? onBrowse;

  /// 离线直读与更新检测的可选测试接缝；缺省走 Riverpod 仓储实现。
  final ChapterCache? cacheStore;
  final CachedLibrary? cachedLibrary;
  final ReaderStore? readerStore;
  final Future<ConnectivityView> Function()? connectivity;
  final BookDirectoryLoader? directoryLoader;
  final BookChapterCountLoader? chapterCountLoader;

  /// 后台检查目录更新的最短间隔；下拉刷新总是强制检查。
  final Duration updateCheckInterval;

  /// 本页在壳层里的下标，用来判断 [shellVisibleTab] 是否指向自己。
  final int shellIndex;

  /// 可选预构建 ViewModel（供单测或自定义 DI 作用域使用）。
  final ShelfViewModel? viewModel;

  const LibraryPage({
    super.key,
    this.onBrowse,
    this.cacheStore,
    this.cachedLibrary,
    this.readerStore,
    this.connectivity,
    this.directoryLoader,
    this.chapterCountLoader,
    this.updateCheckInterval = const Duration(minutes: 10),
    this.shellIndex = 1,
    this.viewModel,
  });

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

/// Bridges [ShelfViewStore] to [ShelfViewModel]'s pure-data preferences port.
class _ShelfViewStoreAdapter implements ShelfViewPreferencesAdapter {
  const _ShelfViewStoreAdapter(this._store);

  final ShelfViewStore _store;

  @override
  Listenable get listenable => _store;

  @override
  ShelfSort get sort => _store.state.sort;

  @override
  ShelfReadingFilter get filter => _store.state.filter;

  @override
  ShelfSourceFilter get source => _store.state.source;

  @override
  String categoryOf(ShelfTabScope scope) => _store.categoryOf(scope);

  @override
  Future<void> load() => _store.load();

  @override
  Future<void> setSort(ShelfSort value) => _store.setSort(value);

  @override
  Future<void> setFilter(ShelfReadingFilter value) => _store.setFilter(value);

  @override
  Future<void> setSource(ShelfSourceFilter value) => _store.setSource(value);

  @override
  Future<void> setCategoryOf(ShelfTabScope scope, String value) =>
      _store.setCategoryOf(scope, value);
}

/// 书架页状态的共享 UI 字段与生命周期。业务聚合、分组筛选、批量选择与更新
/// 刷新均由 [_viewModel] 负责。
mixin _LibraryPageStateBase on State<LibraryPage>, WidgetsBindingObserver {
  List<String> get _tabTitles => const ['书架', '浏览历史', '已缓存'];

  int get _cachedTabIndex => ShelfState.cachedTabIndex;

  late final ShelfViewModel _viewModel;
  late final bool _ownsViewModel;
  late final ReadingHistoryRepository _readingHistoryRepository;
  late final ChapterCacheRepository _chapterCacheRepository;
  late final ShelfGroupStore _shelfGroupStore;

  ShelfState get _shelfState => _viewModel.state;
  int get _tab => _shelfState.activeTab;
  bool get _editing => _shelfState.editMode;
  Set<String> get _selected => _shelfState.selectedIds;
  BookshelfLayout get _bookshelfLayout =>
      BookshelfLayout.values[_shelfState.layoutMode.index];

  late final CachedLibrary _cachedLibrary =
      widget.cachedLibrary ??
      CachedLibrary(
        novels: widget.cacheStore is ChapterCacheStore
            ? widget.cacheStore as ChapterCacheStore
            : null,
      );

  Widget _cachedView() => LibraryCachedView(
    key: const ValueKey('library-cached-view'),
    library: _cachedLibrary,
    active: _tab == _cachedTabIndex,
    readerStore: widget.readerStore,
    onBrowse: widget.onBrowse,
    emptyBuilder: (_) => _ClassicEmptyNotice(
      icon: LucideIcons.book_open,
      title: '暂无已缓存内容',
      message: '去书城发现故事，缓存后可离线阅读',
      actionLabel: '去书城找书',
      actionKey: const Key('cached-browse-button'),
      onAction: widget.onBrowse,
    ),
  );

  /// The anchors of the classic tab buttons, used to place the underline.
  List<GlobalKey> _classicTabKeys = const [];
  List<double> _classicTabCentres = const [];
  List<double> _classicTabWidths = const [];

  double get _classicTabGap => _tabTitles.length > 3 ? 10 : 20;

  double _classicTabWidth(int index) {
    if (index < 0 || index >= _tabTitles.length) return 0;
    final painter = TextPainter(
      text: TextSpan(
        text: _tabTitles[index],
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -.3,
        ),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width + 8;
    painter.dispose();
    return width;
  }

  void _syncClassicTabKeys() {
    if (_classicTabKeys.length == _tabTitles.length) return;
    _classicTabKeys = [
      for (var index = 0; index < _tabTitles.length; index++) GlobalKey(),
    ];
  }

  void _scheduleClassicMeasure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _measureClassicTabs();
    });
  }

  void _measureClassicTabs() {
    final widths = <double>[
      for (var index = 0; index < _tabTitles.length; index++)
        _classicTabWidth(index),
    ];
    if (widths.length != _tabTitles.length) return;
    final changed = !listEquals(widths, _classicTabWidths);
    _classicTabWidths = widths;
    _classicTabCentres = SlidingTabStrip.centres(widths, gap: _classicTabGap);
    if (changed && mounted) setState(() {});
  }

  static const double _classicIndicatorMinWidth = 26;
  static const double _classicIndicatorMaxWidth = 40;

  double _classicIndicatorWidth(double position) {
    if (_tabTitles.isEmpty) return _classicIndicatorMinWidth;
    final widths = _classicTabWidths.length == _tabTitles.length
        ? _classicTabWidths
        : <double>[
            for (var index = 0; index < _tabTitles.length; index++)
              _classicTabWidth(index),
          ];
    return SlidingTabStrip.indicatorWidth(
      widths: widths,
      position: position,
      ratio: 0.5,
      min: _classicIndicatorMinWidth,
      max: _classicIndicatorMaxWidth,
    );
  }

  double _classicFloatingPosition(double progress) => SlidingTabStrip.position(
    index: _tab,
    progress: progress,
    count: _tabTitles.length,
  );

  double? _classicUnderlineLeftForPosition(
    double position,
    double indicatorWidth,
  ) {
    if (_classicTabCentres.isEmpty || _tabTitles.length <= 1) return null;
    return SlidingTabStrip.indicatorLeft(
      centres: _classicTabCentres,
      position: position,
      indicatorWidth: indicatorWidth,
    );
  }

  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);

  final ValueNotifier<double> _tabProgress = ValueNotifier<double>(0);
  bool _visible = false;

  ProviderContainer? _maybeContainer() {
    try {
      return ProviderScope.containerOf(context, listen: false);
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    shellVisibleTab.addListener(_onShellVisibility);
    _syncClassicTabKeys();
    _scheduleClassicMeasure();

    final container = _maybeContainer();
    _readingHistoryRepository =
        container?.read(readingHistoryRepositoryProvider) ??
        HiveReadingHistoryRepository();
    _chapterCacheRepository =
        container?.read(chapterCacheRepositoryProvider) ??
        HiveChapterCacheRepository();
    _shelfGroupStore =
        container?.read(shelfGroupStoreProvider) ?? ShelfGroupStore.instance;

    final provided = widget.viewModel;
    if (provided != null) {
      _viewModel = provided;
      _ownsViewModel = false;
    } else {
      final shelfRepository =
          container?.read(shelfRepositoryProvider) ?? HiveShelfRepository();
      final catalogRepository =
          container?.read(catalogRepositoryProvider) ?? ApiCatalogRepository();
      final preferencesRepository =
          container?.read(preferencesRepositoryProvider) ??
          SharedPreferencesRepository();
      final fanqieSync = container?.read(fanqieSyncProvider) ?? FanqieSync.instance;
      _viewModel = ShelfViewModel(
        shelfRepository: shelfRepository,
        readingHistoryRepository: _readingHistoryRepository,
        chapterCacheRepository: _chapterCacheRepository,
        catalogRepository: catalogRepository,
        preferencesRepository: preferencesRepository,
        viewPreferences: _ShelfViewStoreAdapter(ShelfViewStore.instance),
        cacheStoreOverride: widget.cacheStore,
        connectivity: widget.connectivity,
        chapterCountLoader: widget.chapterCountLoader,
        updateCheckInterval: widget.updateCheckInterval,
        onShelfSyncChanged: fanqieSync.shelfChanged,
        initiallyVisible: false,
      );
      _ownsViewModel = true;
      unawaited(_viewModel.initialize());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = shellVisibleTab.value;
    _applyVisibility(shown == null || shown == widget.shellIndex);
    _scheduleClassicMeasure();
  }

  void _onShellVisibility() {
    if (!mounted) return;
    final shown = shellVisibleTab.value;
    _applyVisibility(shown == null || shown == widget.shellIndex);
  }

  void _applyVisibility(bool visible) {
    if (_visible == visible) return;
    _visible = visible;
    _viewModel.setVisible(visible);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_visible && state == AppLifecycleState.resumed) {
      unawaited(_viewModel.refreshUpdates());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    shellVisibleTab.removeListener(_onShellVisibility);
    _tabProgress.dispose();
    if (_ownsViewModel) {
      _viewModel.dispose();
    }
    super.dispose();
  }
}

/// 书架页状态：通过 [ListenableBuilder] 订阅 [ShelfViewModel] 状态快照。
class _LibraryPageState extends State<LibraryPage>
    with
        WidgetsBindingObserver,
        _LibraryPageStateBase,
        _LibraryPageActions,
        _LibraryClassicChrome,
        _LibraryClassicViews {
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) => PopScope<Object?>(
        canPop: !_editing,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _editing) _exitEdit();
        },
        child: _classicPage(context),
      ),
    );
  }
}
