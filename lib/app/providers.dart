import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/repositories.dart';
import '../data/services/api/api_services.dart';
import '../services/ai_reading/ai_controller.dart';
import '../services/api_client.dart';
import '../services/backend_service.dart';
import '../services/book_open_preferences.dart';
import '../services/catalogue_order_preferences.dart';
import '../services/chapter_cache_store.dart';
import '../services/classic_shelf_layout.dart';
import '../services/connectivity_status.dart';
import '../services/eink_refresh.dart';
import '../services/fanqie_sync_service.dart';
import '../services/haptic_preferences.dart';
import '../services/home_continue_preferences.dart';
import '../services/home_feed_cache.dart';
import '../services/imported_book_store.dart';
import '../services/lan_share_preferences.dart';
import '../services/library_store.dart';
import '../services/rank_cache.dart';
import '../services/reader_bookmark_store.dart';
import '../services/reader_underline_store.dart';
import '../services/search_history_store.dart';
import '../services/shelf_group_store.dart';
import '../services/shelf_store.dart';
import '../services/shelf_view_store.dart';
import '../services/sync/multi_device_sync_service.dart';
import '../services/tablet_preferences.dart';
import '../services/volume_key.dart';

// ---------------------------------------------------------------------------
// Low-level service providers
//
// Default to the existing process singletons so incremental migration stays
// 100% backwards-compatible while tests and new features can override cleanly
// inside a ProviderContainer/ProviderScope without mutating global state.
// ---------------------------------------------------------------------------

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient.instance);

final apiTransportClientProvider = Provider<ApiTransportClient>(
  (ref) => ref.watch(apiClientProvider).transportClient,
);

final catalogApiServiceProvider = Provider<CatalogApiService>(
  (ref) => CatalogApiService(ref.watch(apiTransportClientProvider)),
);

final searchApiServiceProvider = Provider<SearchApiService>(
  (ref) => SearchApiService(ref.watch(apiTransportClientProvider)),
);

final readerApiServiceProvider = Provider<ReaderApiService>(
  (ref) => ReaderApiService(ref.watch(apiTransportClientProvider)),
);

final fanqieAccountApiServiceProvider = Provider<FanqieAccountApiService>(
  (ref) => FanqieAccountApiService(ref.watch(apiTransportClientProvider)),
);

final backendServiceProvider = Provider<BackendService>(
  (ref) => BackendService.instance,
);

final homeFeedCacheProvider = Provider<HomeFeedCache>(
  (ref) => HomeFeedCache.instance,
);

final rankCacheProvider = Provider<RankCache>((ref) => RankCache.instance);

final libraryStoreProvider = Provider<LibraryStore>(
  (ref) => LibraryStore.instance,
);

final shelfStoreProvider = Provider<ShelfStore>((ref) => ShelfStore.instance);

final shelfGroupStoreProvider = Provider<ShelfGroupStore>(
  (ref) => ShelfGroupStore.instance,
);

final shelfViewStoreProvider = Provider<ShelfViewStore>(
  (ref) => ShelfViewStore.instance,
);

final classicShelfLayoutProvider = Provider<ClassicShelfLayout>(
  (ref) => ClassicShelfLayout.instance,
);

final chapterCacheStoreProvider = Provider<ChapterCacheStore>(
  (ref) => ChapterCacheStore.instance,
);

final importedBookStoreProvider = Provider<ImportedBookStore>(
  (ref) => ImportedBookStore.instance,
);

final readerBookmarkStoreProvider = Provider<ReaderBookmarkStore>(
  (ref) => ReaderBookmarkStore.instance,
);

final readerUnderlineStoreProvider = Provider<ReaderUnderlineStore>(
  (ref) => ReaderUnderlineStore.instance,
);

final tabletPreferencesProvider = Provider<TabletPreferences>(
  (ref) => TabletPreferences.instance,
);

final hapticPreferencesProvider = Provider<HapticPreferences>(
  (ref) => HapticPreferences.instance,
);

final lanSharePreferencesProvider = Provider<LanSharePreferences>(
  (ref) => LanSharePreferences.instance,
);

final searchHistoryStoreProvider = Provider<SearchHistoryRepository>(
  (ref) => SearchHistoryStore.instance,
);

final homeContinuePreferencesProvider = Provider<HomeContinuePreferences>(
  (ref) => HomeContinuePreferences.instance,
);

final bookOpenPreferencesProvider = Provider<BookOpenPreferences>(
  (ref) => BookOpenPreferences.instance,
);

final catalogueOrderPreferencesProvider = Provider<CatalogueOrderPreferences>(
  (ref) => CatalogueOrderPreferences.instance,
);

final einkRefreshServiceProvider = Provider<EinkRefreshService>(
  (ref) => EinkRefreshService.instance,
);

final volumeKeyServiceProvider = Provider<VolumeKeyService>(
  (ref) => VolumeKeyService.instance,
);

final multiDeviceSyncServiceProvider = Provider<MultiDeviceSyncService>(
  (ref) => MultiDeviceSyncService.instance,
);

final fanqieSyncProvider = Provider<FanqieSync>((ref) => FanqieSync.instance);

/// Connectivity probe used by features (e.g. offline cache fallback).
/// Overridable in tests so offline flows run deterministically without
/// touching platform channels.
final connectivityCheckerProvider =
    Provider<Future<ConnectivityView> Function()>((ref) => currentConnectivity);

final aiReadingControllerProvider = Provider<AiReadingController>(
  (ref) => AiReadingController.instance,
);

// ---------------------------------------------------------------------------
// Data-layer Repository providers (composed via ref.watch)
// ---------------------------------------------------------------------------

final catalogRepositoryProvider = Provider<CatalogRepository>(
  (ref) => ApiCatalogRepository(
    transportClient: ref.watch(apiTransportClientProvider),
    catalogApi: ref.watch(catalogApiServiceProvider),
    searchApi: ref.watch(searchApiServiceProvider),
    readerApi: ref.watch(readerApiServiceProvider),
    homeFeedCache: ref.watch(homeFeedCacheProvider),
    rankCache: ref.watch(rankCacheProvider),
  ),
);

final shelfRepositoryProvider = Provider<ShelfRepository>(
  (ref) => HiveShelfRepository(
    shelfStore: ref.watch(shelfStoreProvider),
    shelfGroupStore: ref.watch(shelfGroupStoreProvider),
    classicShelfLayout: ref.watch(classicShelfLayoutProvider),
    importedBookStore: ref.watch(importedBookStoreProvider),
  ),
);

final readingHistoryRepositoryProvider = Provider<ReadingHistoryRepository>(
  (ref) => HiveReadingHistoryRepository(
    libraryStore: ref.watch(libraryStoreProvider),
    bookmarkStore: ref.watch(readerBookmarkStoreProvider),
    underlineStore: ref.watch(readerUnderlineStoreProvider),
  ),
);

final chapterCacheRepositoryProvider = Provider<ChapterCacheRepository>(
  (ref) =>
      HiveChapterCacheRepository(store: ref.watch(chapterCacheStoreProvider)),
);

final preferencesRepositoryProvider = Provider<AppPreferencesRepository>(
  (ref) => SharedPreferencesRepository(
    tabletPreferences: ref.watch(tabletPreferencesProvider),
    hapticPreferences: ref.watch(hapticPreferencesProvider),
    searchHistoryRepository: ref.watch(searchHistoryStoreProvider),
    homeContinuePreferences: ref.watch(homeContinuePreferencesProvider),
    bookOpenPreferences: ref.watch(bookOpenPreferencesProvider),
    catalogueOrderPreferences: ref.watch(catalogueOrderPreferencesProvider),
  ),
);

final einkHardwareRepositoryProvider = Provider<EinkHardwareRepository>((ref) {
  final repository = PlatformEinkHardwareRepository(
    refreshService: ref.watch(einkRefreshServiceProvider),
    volumeKeyService: ref.watch(volumeKeyServiceProvider),
  );
  ref.onDispose(repository.dispose);
  return repository;
});
