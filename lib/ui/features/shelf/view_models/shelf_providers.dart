import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/providers.dart';
import '../../../../models/shelf_view_state.dart';
import '../../../../services/book_updates.dart';
import '../../../../services/cached_library.dart';
import '../../../../services/chapter_cache_store.dart';
import '../../../../services/connectivity_status.dart';
import '../../../../services/library_store.dart';
import '../../../../services/shelf_view_store.dart';
import 'shelf_view_model.dart';

/// Bridges [ShelfViewStore] to [ShelfViewModel]'s pure-data preferences port.
class ShelfViewStoreAdapter implements ShelfViewPreferencesAdapter {
  const ShelfViewStoreAdapter(this._store);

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

/// Persisted sort/filter/category adapter backing [ShelfViewModel].
final shelfViewPreferencesProvider = Provider<ShelfViewPreferencesAdapter>(
  (ref) => ShelfViewStoreAdapter(ref.watch(shelfViewStoreProvider)),
);

/// Optional custom [ChapterCache] override for offline shelf flows and tests.
///
/// When `null` (production default), shelf flows read from
/// [chapterCacheRepositoryProvider] / [chapterCacheStoreProvider].
final shelfChapterCacheProvider = Provider<ChapterCache?>((ref) => null);

/// Cached books library projection backing `LibraryCachedView`.
final cachedLibraryProvider = Provider<CachedLibrary>((ref) {
  final customCache = ref.watch(shelfChapterCacheProvider);
  final store = customCache is ChapterCacheStore
      ? customCache
      : ref.watch(chapterCacheStoreProvider);
  return CachedLibrary(novels: store);
}, dependencies: [shelfChapterCacheProvider, chapterCacheStoreProvider]);

/// Optional [ReaderStore] override for shelf-to-reader navigation in tests.
///
/// When `null` (production default), navigation uses [readingHistoryRepositoryProvider]
/// or the reader's default live store.
final shelfReaderStoreProvider = Provider<ReaderStore?>((ref) => null);

/// Optional connectivity probe override for shelf update checks and offline open.
///
/// When `null`, background update checks use `probeConnectivity` (skipping
/// network checks when the platform channel is unavailable) and offline open
/// falls back to [connectivityCheckerProvider].
final shelfConnectivityProvider =
    Provider<Future<ConnectivityView> Function()?>((ref) => null);

/// Optional directory loader override used when resuming a recent book.
final shelfDirectoryLoaderProvider = Provider<BookDirectoryLoader?>(
  (ref) => null,
);

/// Optional chapter-count loader override used by background update checks.
final shelfChapterCountLoaderProvider = Provider<BookChapterCountLoader?>(
  (ref) => null,
);

/// Minimum interval between automatic background update checks on the shelf.
final shelfUpdateCheckIntervalProvider = Provider<Duration>(
  (ref) => const Duration(minutes: 10),
);

/// Auto-disposed [ShelfViewModel] wired purely from Riverpod providers.
final shelfViewModelProvider = Provider.autoDispose<ShelfViewModel>(
  (ref) {
    final fanqieSync = ref.watch(fanqieSyncProvider);
    final viewModel = ShelfViewModel(
      shelfRepository: ref.watch(shelfRepositoryProvider),
      readingHistoryRepository: ref.watch(readingHistoryRepositoryProvider),
      chapterCacheRepository: ref.watch(chapterCacheRepositoryProvider),
      catalogRepository: ref.watch(catalogRepositoryProvider),
      preferencesRepository: ref.watch(preferencesRepositoryProvider),
      viewPreferences: ref.watch(shelfViewPreferencesProvider),
      cacheStoreOverride: ref.watch(shelfChapterCacheProvider),
      connectivity: ref.watch(shelfConnectivityProvider),
      chapterCountLoader: ref.watch(shelfChapterCountLoaderProvider),
      updateCheckInterval: ref.watch(shelfUpdateCheckIntervalProvider),
      onShelfSyncChanged: fanqieSync.shelfChanged,
      initiallyVisible: false,
    );
    ref.onDispose(viewModel.dispose);
    unawaited(viewModel.initialize());
    return viewModel;
  },
  dependencies: [
    fanqieSyncProvider,
    shelfRepositoryProvider,
    readingHistoryRepositoryProvider,
    chapterCacheRepositoryProvider,
    catalogRepositoryProvider,
    preferencesRepositoryProvider,
    shelfViewPreferencesProvider,
    shelfChapterCacheProvider,
    shelfConnectivityProvider,
    shelfChapterCountLoaderProvider,
    shelfUpdateCheckIntervalProvider,
  ],
);

/// Publishes immutable [ShelfState] snapshots from [shelfViewModelProvider] so
/// views can watch the whole state or use `.select(...)`.
class ShelfStateNotifier extends Notifier<ShelfState> {
  @override
  ShelfState build() {
    final viewModel = ref.watch(shelfViewModelProvider);
    void onChanged() {
      if (state != viewModel.state) {
        state = viewModel.state;
      }
    }

    viewModel.addListener(onChanged);
    ref.onDispose(() => viewModel.removeListener(onChanged));
    return viewModel.state;
  }
}

/// Reactive immutable state provider for the Bookshelf / Library feature.
final shelfStateProvider =
    NotifierProvider.autoDispose<ShelfStateNotifier, ShelfState>(
      ShelfStateNotifier.new,
      dependencies: [shelfViewModelProvider],
    );
