import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// Declarative route paths for the application.
///
/// Kept free of page imports so any page can name a destination without
/// importing the route table (and, through it, every other page).
abstract final class AppRoutes {
  // Shell branches.
  static const String home = '/home';
  static const String library = '/library';
  static const String mine = '/mine';

  // Discovery.
  static const String search = '/search';
  static const String category = '/category';
  static const String rank = '/rank';

  // Book.
  static const String detail = '/book';
  static const String detailPattern = '/book/:bookId';
  static const String shuqiDetail = '/shuqi-book';

  /// Builds a declarative GoRouter location for [BookDetailPage].
  ///
  /// Carrying the book identity in the path and lightweight flags in query
  /// parameters lets deep links and Android process-death restoration rebuild
  /// the page even when `state.extra` is null.
  static String detailLocation(
    String bookId, {
    String kind = 'book',
    String source = 'fanqie',
    bool autoOpenReader = false,
  }) {
    final encodedId = Uri.encodeComponent(bookId);
    final query = <String, String>{
      if (kind != 'book') 'kind': kind,
      if (source != 'fanqie') 'source': source,
      if (autoOpenReader) 'autoOpen': '1',
    };
    if (query.isEmpty) return '$detail/$encodedId';
    return Uri(path: '$detail/$encodedId', queryParameters: query).toString();
  }

  static const String author = '/author';
  static const String reader = '/reader';
  static const String recentReader = '/reader/recent';
  static const String comicReader = '/comic-reader';
  static const String imageViewer = '/image-viewer';

  // Settings.
  static const String settings = '/settings';
  static const String settingsCategory = '/settings/category';
  static const String cachedBooks = '/cached-books';
  static const String apiService = '/api-service';
  static const String about = '/about';
  static const String libraryBackup = '/library-backup';
  static const String webdavSync = '/webdav-sync';
  static const String multiDeviceSync = '/multi-device-sync';
  static const String syncSetup = '/multi-device-sync/setup';
  static const String syncFolderPicker = '/multi-device-sync/folder';
  static const String fanqieSync = '/fanqie-sync';
  static const String fanqieHistoryImport = '/fanqie-history-import';
  static const String readerPreferences = '/reader-preferences';
  static const String textReplacement = '/text-replacement';
  static const String logs = '/logs';
  static const String coreLibrary = '/core-library';

  // AI 阅读优化.
  static const String aiSettings = '/ai';
  static const String aiProvider = '/ai/provider';
  static const String aiProviderEdit = '/ai/provider/edit';
  static const String aiRate = '/ai/rate';
  static const String aiUsage = '/ai/usage';
  static const String aiCacheManage = '/ai/cache';
  static const String aiCacheBook = '/ai/cache/book';
  static const String aiDeveloperTools = '/ai/developer-tools';
  static const String aiSandboxJson = '/ai/developer-tools/json';
  static const String aiSandboxRequest = '/ai/developer-tools/request';
  static const String aiPromptEditor = '/ai/prompt-editor';
  static const String aiBookSettings = '/ai/book';
  static const String aiFeedbackManage = '/ai/book/feedback';
  static const String aiPromptCandidate = '/ai/book/prompt-candidate';
  static const String aiTrial = '/ai/book/trial';
  static const String aiLocalRebind = '/ai/book/local-rebind';
}

/// Typed entry points for routes whose page needs runtime objects.
///
/// A book, a chapter list or an injected store cannot be spelled as a URL, so
/// those routes take the already-configured page as go_router's `extra`. The
/// route table checks the page type per path; see `_page` in `router.dart`.
extension AppNavigation on BuildContext {
  /// Pushes [page] on the root navigator as the declared [route].
  Future<T?> pushPage<T extends Object?>(String route, Widget page) =>
      push<T>(route, extra: page);

  /// Replaces the current route with [page] as the declared [route].
  Future<T?> replacePage<T extends Object?>(String route, Widget page) =>
      GoRouter.of(this).pushReplacement<T>(route, extra: page);
}
