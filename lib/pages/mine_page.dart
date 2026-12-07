import 'dart:async';

import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app/providers.dart';
import '../app/router.dart';
import '../models/media_item.dart';
import '../models/reading_stats.dart';
import '../services/book_open_preferences.dart';
import '../services/library_store.dart';
import '../services/media_history_store.dart';
import '../ui/features/book_detail/book_detail_navigation.dart';
import '../widgets/home/home_design.dart';
import '../widgets/home/home_shelf.dart';
import '../widgets/mine/classic_mine_entries.dart';
import '../widgets/mine/classic_mine_heatmap.dart';
import '../widgets/mine/classic_mine_summary.dart';
import '../widgets/mine/classic_mine_top_books.dart';
import '../widgets/mine/fanqie_account_card.dart';
import '../widgets/tablet_layout.dart';

class MinePage extends ConsumerStatefulWidget {
  const MinePage({super.key});

  @override
  ConsumerState<MinePage> createState() => _MinePageState();
}

class _MinePageState extends ConsumerState<MinePage> {
  // Dependencies are resolved once, while the element is mounted: `ref` must
  // not be touched from dispose() or after an await that outlives the page.
  late final LibraryStore _libraryStore;

  @override
  void initState() {
    super.initState();
    _libraryStore = ref.read(libraryStoreProvider);
  }

  ReadingStats _stats = ReadingStats.empty;
  Listenable? _historyChanges;
  Listenable? _readTimeChanges;
  Timer? _reloadTimer;
  bool _visible = false;
  bool _storeDirty = true;

  void _bindStore() {
    final store = _libraryStore;
    if (_historyChanges != null || !store.isInitialized) return;
    _historyChanges = store.historyListenable..addListener(_scheduleReload);
    _readTimeChanges = store.readTimeListenable..addListener(_scheduleReload);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindStore();
    final visible = TickerMode.valuesOf(context).enabled;
    final becameVisible = visible && !_visible;
    _visible = visible;
    if (!visible) {
      _reloadTimer?.cancel();
    } else if (becameVisible || _storeDirty) {
      _reload();
    }
  }

  void _scheduleReload() {
    _storeDirty = true;
    _reloadTimer?.cancel();
    if (_visible) {
      _reloadTimer = Timer(const Duration(milliseconds: 250), _reload);
    }
  }

  void _reload() {
    if (!mounted || !_visible) return;
    _reloadTimer?.cancel();
    final store = _libraryStore;
    if (!store.isInitialized) return;
    _storeDirty = false;
    setState(
      () => _stats = ReadingStats.from(
        history: store.historySnapshot(),
        readTime: store.readTimeSnapshot(),
        readTimeKinds: store.readTimeKindSnapshot(),
      ),
    );
  }

  @override
  void dispose() {
    _reloadTimer?.cancel();
    _historyChanges?.removeListener(_scheduleReload);
    _readTimeChanges?.removeListener(_scheduleReload);
    super.dispose();
  }

  void _openSettings(BuildContext context) {
    context.push<void>(AppRoutes.settings);
  }

  void _openEntry(Map<String, dynamic> entry) => openBookDetail(
    context,
    MediaItem(
      id: historyContentId(entry),
      title: '${entry['title'] ?? ''}',
      cover: '${entry['cover'] ?? ''}',
      author: '${entry['author'] ?? ''}',
      badge: '',
      ep: '',
      kind: '${entry['kind'] ?? 'book'}',
      source: historySource(entry),
    ),
    entry: BookOpenEntry.shelf,
  );

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final today = DateUtils.dateOnly(DateTime.now());
    final rank = _stats.rank;
    if (TabletLayout.activeOf(context)) {
      return Scaffold(
        backgroundColor: palette.canvas,
        appBar: AppBar(
          title: const Text('我的'),
          centerTitle: false,
          backgroundColor: palette.canvas,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
          actions: [
            IconButton(
              key: const ValueKey('classic-mine-settings'),
              tooltip: '应用设置',
              icon: const Icon(LucideIcons.settings, size: 21),
              onPressed: () => _openSettings(context),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 960;
            if (wide) {
              return ListView(
                key: const PageStorageKey('my-page-classic'),
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1180),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            key: const Key('windows-mine-two-column'),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 6,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (FanqieAccountCard.supported)
                                      const FanqieAccountCard(classic: true),
                                    ClassicMineSummary(
                                      stats: _stats,
                                      today: today,
                                    ),
                                    ClassicMineHeatmap(
                                      stats: _stats,
                                      today: today,
                                    ),
                                    ClassicMineTopBooks(
                                      rank: rank,
                                      onOpen: _openEntry,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 24),
                              const Expanded(
                                flex: 4,
                                child: ClassicMineEntries(),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }
            return ListView(
              key: const PageStorageKey('my-page-classic'),
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                homeBottomClearance(context),
              ),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (FanqieAccountCard.supported)
                          const FanqieAccountCard(classic: true),
                        ClassicMineSummary(stats: _stats, today: today),
                        ClassicMineHeatmap(stats: _stats, today: today),
                        ClassicMineTopBooks(rank: rank, onOpen: _openEntry),
                        const ClassicMineEntries(),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      );
    }
    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(
        title: const Text('我的'),
        centerTitle: false,
        backgroundColor: palette.canvas,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        actions: [
          IconButton(
            key: const ValueKey('classic-mine-settings'),
            tooltip: '应用设置',
            icon: const Icon(LucideIcons.settings, size: 21),
            onPressed: () => _openSettings(context),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          // 600dp 起按平板处理,更窄才启用手机顺序。
          final phone = constraints.maxWidth < 600;
          return ListView(
            key: const PageStorageKey('my-page-classic'),
            padding: EdgeInsets.only(bottom: homeBottomClearance(context)),
            children: [
              if (FanqieAccountCard.supported)
                const FanqieAccountCard(classic: true),
              ClassicMineSummary(stats: _stats, today: today),
              if (phone) const ClassicMinePrimaryTools(),
              ClassicMineHeatmap(stats: _stats, today: today),
              ClassicMineTopBooks(
                rank: rank,
                onOpen: _openEntry,
                previewCount: phone
                    ? 3
                    : ClassicMineTopBooks.defaultPreviewCount,
              ),
              ClassicMineEntries(showTools: !phone),
            ],
          );
        },
      ),
    );
  }
}
