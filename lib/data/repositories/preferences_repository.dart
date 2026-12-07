import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/media_item.dart';
import '../../services/book_open_preferences.dart';
import '../../services/catalogue_order_preferences.dart';
import '../../services/haptic_preferences.dart';
import '../../services/home_continue_preferences.dart';
import '../../services/reader_preferences.dart';
import '../../services/search_history_store.dart';
import '../../services/tablet_preferences.dart';

/// Central registry of persisted `SharedPreferences` keys used across the app.
///
/// Keeping key names in one place prevents key collisions and avoids direct
/// `shared_preferences` imports in UI layers.
abstract final class AppPreferenceKeys {
  static const tabletMode = 'appearance_tablet_mode';
  static const hapticsEnabled = 'haptics_enabled';
  static const searchHistory = 'search_history_v1';
  static const searchListView = 'search_list_view';
  static const searchMinimumScore = 'search_minimum_score';
  static const classicBookshelfLayout = 'classic_bookshelf_layout';
  static const legacyBookshelfLayout = 'bookshelf_layout';
  static const homeContinueDismissed = 'home_continue_dismissed';
  static const bookOpenDirectReaderLegacy = 'book_open_direct_reader';
  static const bookOpenDirectReaderShelf = 'book_open_direct_reader_shelf';
  static const bookOpenDirectReaderDiscover =
      'book_open_direct_reader_discover';
  static const detailCatalogueReversed = 'detail_catalogue_reversed';
  static const comicReaderPagedMode = 'comic_reader_paged_mode';
  static const apiLanShareEnabled = 'api_lan_share_enabled';
  static const coreNetworkProxy = 'core_network_proxy_v1';
}

/// Single source of truth for typed user preferences, search history, and
/// reader/display configuration so UI code never imports `shared_preferences`.
abstract interface class AppPreferencesRepository {
  // --- Reader typography & interaction preferences --------------------------

  Future<ReaderPreferences> loadReaderPreferences();

  Future<void> saveReaderPreferences(ReaderPreferences preferences);

  // --- Tablet layout mode ---------------------------------------------------

  ValueListenable<bool> get tabletModeListenable;

  bool get tabletModeEnabled;

  Future<void> loadTabletMode();

  Future<void> setTabletModeEnabled(bool value);

  // --- Haptic feedback ------------------------------------------------------

  ValueListenable<bool> get hapticsListenable;

  bool get hapticsEnabled;

  Future<void> loadHaptics();

  Future<bool> setHapticsEnabled(bool enabled);

  // --- Search history & search view preferences -----------------------------

  Future<List<String>> loadSearchHistory();

  Future<List<String>> addSearchHistory(String query);

  Future<List<String>> removeSearchHistory(String query);

  Future<void> clearSearchHistory();

  Future<bool?> loadSearchListView();

  Future<bool> saveSearchListView(bool listView);

  Future<double?> loadSearchMinimumScore();

  Future<bool> saveSearchMinimumScore(double score);

  // --- Home continue-reading banner -----------------------------------------

  ValueListenable<String?> get dismissedContinueIdListenable;

  bool isContinueDismissed(MediaItem item);

  Future<void> loadContinueDismissed();

  Future<void> dismissContinueItem(MediaItem item);

  // --- Book open behavior & catalogue order ---------------------------------

  ValueListenable<bool> get shelfDirectReaderListenable;

  ValueListenable<bool> get discoverDirectReaderListenable;

  Future<void> loadBookOpenPreferences();

  bool directReaderFor(BookOpenEntry entry);

  Future<void> setShelfDirectReader(bool value);

  Future<void> setDiscoverDirectReader(bool value);

  bool get catalogueReversed;

  Future<bool> loadCatalogueReversed();

  Future<bool> saveCatalogueReversed(bool value);
}

/// Default [AppPreferencesRepository] backed by `SharedPreferences` and the
/// existing typed preference stores.
class SharedPreferencesRepository implements AppPreferencesRepository {
  SharedPreferencesRepository({
    Future<SharedPreferences> Function()? sharedPreferencesProvider,
    TabletPreferences? tabletPreferences,
    HapticPreferences? hapticPreferences,
    SearchHistoryRepository? searchHistoryRepository,
    HomeContinuePreferences? homeContinuePreferences,
    BookOpenPreferences? bookOpenPreferences,
    CatalogueOrderPreferences? catalogueOrderPreferences,
  }) : _sharedPreferencesProvider =
           sharedPreferencesProvider ?? SharedPreferences.getInstance,
       _tabletPreferences = tabletPreferences ?? TabletPreferences.instance,
       _hapticPreferences = hapticPreferences ?? HapticPreferences.instance,
       _searchHistory = searchHistoryRepository ?? SearchHistoryStore.instance,
       _homeContinuePreferences =
           homeContinuePreferences ?? HomeContinuePreferences.instance,
       _bookOpenPreferences =
           bookOpenPreferences ?? BookOpenPreferences.instance,
       _catalogueOrderPreferences =
           catalogueOrderPreferences ?? CatalogueOrderPreferences.instance;

  final Future<SharedPreferences> Function() _sharedPreferencesProvider;
  final TabletPreferences _tabletPreferences;
  final HapticPreferences _hapticPreferences;
  final SearchHistoryRepository _searchHistory;
  final HomeContinuePreferences _homeContinuePreferences;
  final BookOpenPreferences _bookOpenPreferences;
  final CatalogueOrderPreferences _catalogueOrderPreferences;

  @override
  Future<ReaderPreferences> loadReaderPreferences() => ReaderPreferences.load();

  @override
  Future<void> saveReaderPreferences(ReaderPreferences preferences) =>
      preferences.save();

  @override
  ValueListenable<bool> get tabletModeListenable => _tabletPreferences.enabled;

  @override
  bool get tabletModeEnabled => _tabletPreferences.enabled.value;

  @override
  Future<void> loadTabletMode() async {
    final prefs = await _sharedPreferencesProvider();
    await _tabletPreferences.load(prefs);
  }

  @override
  Future<void> setTabletModeEnabled(bool value) =>
      _tabletPreferences.setEnabled(value);

  @override
  ValueListenable<bool> get hapticsListenable => _hapticPreferences;

  @override
  bool get hapticsEnabled => _hapticPreferences.value;

  @override
  Future<void> loadHaptics() => _hapticPreferences.load();

  @override
  Future<bool> setHapticsEnabled(bool enabled) =>
      _hapticPreferences.setEnabled(enabled);

  @override
  Future<List<String>> loadSearchHistory() => _searchHistory.load();

  @override
  Future<List<String>> addSearchHistory(String query) =>
      _searchHistory.add(query);

  @override
  Future<List<String>> removeSearchHistory(String query) =>
      _searchHistory.remove(query);

  @override
  Future<void> clearSearchHistory() => _searchHistory.clear();

  @override
  Future<bool?> loadSearchListView() async {
    final prefs = await _sharedPreferencesProvider();
    final raw = prefs.get(AppPreferenceKeys.searchListView);
    return raw is bool ? raw : null;
  }

  @override
  Future<bool> saveSearchListView(bool listView) async {
    final prefs = await _sharedPreferencesProvider();
    return prefs.setBool(AppPreferenceKeys.searchListView, listView);
  }

  @override
  Future<double?> loadSearchMinimumScore() async {
    final prefs = await _sharedPreferencesProvider();
    return prefs.getDouble(AppPreferenceKeys.searchMinimumScore);
  }

  @override
  Future<bool> saveSearchMinimumScore(double score) async {
    final prefs = await _sharedPreferencesProvider();
    return prefs.setDouble(AppPreferenceKeys.searchMinimumScore, score);
  }

  @override
  ValueListenable<String?> get dismissedContinueIdListenable =>
      _homeContinuePreferences.dismissedId;

  @override
  bool isContinueDismissed(MediaItem item) =>
      _homeContinuePreferences.isDismissed(item);

  @override
  Future<void> loadContinueDismissed() => _homeContinuePreferences.load();

  @override
  Future<void> dismissContinueItem(MediaItem item) =>
      _homeContinuePreferences.dismiss(item);

  @override
  ValueListenable<bool> get shelfDirectReaderListenable =>
      _bookOpenPreferences.shelfDirectReader;

  @override
  ValueListenable<bool> get discoverDirectReaderListenable =>
      _bookOpenPreferences.discoverDirectReader;

  @override
  Future<void> loadBookOpenPreferences() => _bookOpenPreferences.load();

  @override
  bool directReaderFor(BookOpenEntry entry) =>
      _bookOpenPreferences.directReaderFor(entry);

  @override
  Future<void> setShelfDirectReader(bool value) =>
      _bookOpenPreferences.setShelfDirectReader(value);

  @override
  Future<void> setDiscoverDirectReader(bool value) =>
      _bookOpenPreferences.setDiscoverDirectReader(value);

  @override
  bool get catalogueReversed => _catalogueOrderPreferences.reversed;

  @override
  Future<bool> loadCatalogueReversed() => _catalogueOrderPreferences.load();

  @override
  Future<bool> saveCatalogueReversed(bool value) =>
      _catalogueOrderPreferences.save(value);
}
