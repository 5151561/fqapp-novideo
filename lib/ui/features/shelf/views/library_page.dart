import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/providers.dart';
import '../../../../widgets/home/home_design.dart';
import '../../../../widgets/shelf/shelf_design.dart';
import '../../../../widgets/tab_swipe_area.dart';
import '../../shell/shell_visibility.dart';
import '../view_models/shelf_providers.dart';
import '../view_models/shelf_view_model.dart';
import 'library_actions.dart';
import 'library_classic_chrome.dart';
import 'library_classic_views.dart';

const List<String> _shelfTabTitles = ['书架', '浏览历史', '已缓存'];

/// 书架页（统一经典 E-Ink 布局），完全由 Riverpod 驱动，无构造器测试注入接缝。
///
/// 状态与业务逻辑由 [shelfViewModelProvider] / [shelfStateProvider] 管理；
/// 测试通过 `ProviderScope(overrides: [...])` 替换仓储或加载器依赖。
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key, this.onBrowse, this.shellIndex = 1});

  /// 空书架上的「去书城找书」要切到首页 tab；由壳层注入，测试里可以为空。
  final VoidCallback? onBrowse;

  /// 本页在壳层里的下标，用来判断 [shellVisibleTabProvider] 是否指向自己。
  final int shellIndex;

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage>
    with WidgetsBindingObserver {
  ShelfViewModel? _boundViewModel;
  late LibraryActions _actions;
  final ValueNotifier<double> _tabProgress = ValueNotifier<double>(0);
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final initialViewModel = ref.read(shelfViewModelProvider);
    _bindViewModel(initialViewModel);

    // listenManual 而不是 watch：切 tab 只通知 ViewModel，不重建整页。订阅
    // 随 State 一起释放。
    ref.listenManual<int?>(
      shellVisibleTabProvider,
      (_, next) => _onShellVisibility(next),
    );

    final initialVisible = isShellTabVisible(
      ref.read(shellVisibleTabProvider),
      widget.shellIndex,
    );
    _visible = initialVisible;
    initialViewModel.setVisible(initialVisible);
  }

  void _bindViewModel(ShelfViewModel viewModel) {
    if (identical(_boundViewModel, viewModel)) return;
    _boundViewModel = viewModel;
    _actions = LibraryActions(
      viewModel: viewModel,
      readingHistoryRepository: ref.read(readingHistoryRepositoryProvider),
      chapterCacheRepository: ref.read(chapterCacheRepositoryProvider),
      shelfGroupStore: ref.read(shelfGroupStoreProvider),
      connectivityChecker: ref.read(connectivityCheckerProvider),
      cacheStoreOverride: ref.read(shelfChapterCacheProvider),
      readerStoreOverride: ref.read(shelfReaderStoreProvider),
      connectivityOverride: ref.read(shelfConnectivityProvider),
      directoryLoaderOverride: ref.read(shelfDirectoryLoaderProvider),
    );
  }

  void _syncVisibilityTo(ShelfViewModel viewModel, bool visible) {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      unawaited(
        Future<void>.microtask(() {
          if (mounted &&
              identical(_boundViewModel, viewModel) &&
              _visible == visible) {
            viewModel.setVisible(visible);
          }
        }),
      );
      return;
    }
    viewModel.setVisible(visible);
  }

  void _onShellVisibility(int? visibleTab) {
    if (!mounted) return;
    final visible = isShellTabVisible(visibleTab, widget.shellIndex);
    if (_visible == visible) return;
    _visible = visible;
    final viewModel = _boundViewModel;
    if (viewModel != null) {
      _syncVisibilityTo(viewModel, visible);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final viewModel = _boundViewModel;
    if (_visible && viewModel != null && state == AppLifecycleState.resumed) {
      unawaited(viewModel.refreshUpdates());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabProgress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = ref.watch(shelfViewModelProvider);
    if (!identical(_boundViewModel, viewModel)) {
      _bindViewModel(viewModel);
      _syncVisibilityTo(viewModel, _visible);
    }
    final state = ref.watch(shelfStateProvider);
    final palette = HomePalette.of(context);
    final bookshelfLayout = BookshelfLayout.values[state.layoutMode.index];
    final hasVisibleEntries = viewModel.visibleEntries.isNotEmpty;

    return PopScope<Object?>(
      canPop: !state.editMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && state.editMode) viewModel.exitEdit();
      },
      child: Scaffold(
        backgroundColor: palette.canvas,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              if (state.editMode)
                LibraryClassicEditBar(
                  palette: palette,
                  selectedCount: state.selectedIds.length,
                  onToggleSelectAll: viewModel.toggleSelectAll,
                  onExitEdit: viewModel.exitEdit,
                )
              else
                LibraryClassicTabRow(
                  tabTitles: _shelfTabTitles,
                  activeTab: state.activeTab,
                  tabProgress: _tabProgress,
                  bookshelfLayout: bookshelfLayout,
                  hasActiveFilters: state.hasActiveFilters,
                  hasRecentEntries: state.recentEntries.isNotEmpty,
                  hasVisibleEntries: hasVisibleEntries,
                  palette: palette,
                  onSelectTab: viewModel.selectTab,
                  onRefresh: () =>
                      unawaited(viewModel.refreshUpdates(force: true)),
                  onSearch: () => _actions.openSearch(context),
                  onMenuAction: (action) =>
                      _actions.handleClassicMenu(context, action),
                ),
              Expanded(
                child: TabSwipeArea.pages(
                  index: state.activeTab,
                  count: _shelfTabTitles.length,
                  onSelect: viewModel.selectTab,
                  onProgress: (value) {
                    if (_tabProgress.value != value) {
                      _tabProgress.value = value;
                    }
                  },
                  enabled: !state.editMode,
                  pageBuilder: (context, target) => LibraryClassicTabBody(
                    tab: target,
                    state: state,
                    viewModel: viewModel,
                    actions: _actions,
                    onBrowse: widget.onBrowse,
                  ),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: state.editMode
            ? LibraryClassicEditBottomBar(
                palette: palette,
                isHistoryTab: state.activeTab == ShelfState.historyTabIndex,
                enabled:
                    state.selectedIds.isNotEmpty && !state.isAssigningCategory,
                onMoveToCategory: () =>
                    unawaited(_actions.moveToCategory(context)),
                onRemoveFromShelf: () =>
                    unawaited(_actions.removeFromShelf(context)),
                onDeleteHistory: () =>
                    unawaited(_actions.deleteHistory(context)),
              )
            : null,
      ),
    );
  }
}
