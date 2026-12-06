import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../models/search_discovery.dart';
import '../pages/about_page.dart';
import '../pages/api_service_page.dart';
import '../pages/cached_books_page.dart';
import '../pages/core_library_page.dart';
import '../pages/fanqie_sync_page.dart';
import '../pages/home_page.dart';
import '../pages/library_backup_page.dart';
import '../pages/library_page.dart';
import '../pages/log_viewer_page.dart';
import '../pages/mine_page.dart';
import '../pages/reader_preferences_page.dart';
import '../pages/search_page.dart';
import '../pages/settings_page.dart';
import '../pages/text_replacement_page.dart';
import '../pages/webdav_sync_page.dart';
import '../services/api_client.dart';
import '../services/shell_visibility.dart';
import '../ui/features/shell/app_shell_scaffold.dart';

/// Declarative route paths for the application.
abstract final class AppRoutes {
  static const String home = '/home';
  static const String library = '/library';
  static const String mine = '/mine';
  static const String search = '/search';
  static const String settings = '/settings';
  static const String cachedBooks = '/cached-books';
  static const String apiService = '/api-service';
  static const String about = '/about';
  static const String libraryBackup = '/library-backup';
  static const String webdavSync = '/webdav-sync';
  static const String fanqieSync = '/fanqie-sync';
  static const String readerPreferences = '/reader-preferences';
  static const String textReplacement = '/text-replacement';
  static const String logs = '/logs';
  static const String coreLibrary = '/core-library';
}

NoTransitionPage<void> _einkPage(GoRouterState state, Widget child) =>
    NoTransitionPage<void>(key: state.pageKey, child: child);

/// Builds an isolated [GoRouter] configured with zero-transition E-Ink pages
/// and a 3-branch [StatefulShellRoute.indexedStack] shell.
GoRouter createAppRouter({
  required ScrollController homeScrollController,
  Future<void> Function()? backendStarter,
  String initialLocation = AppRoutes.home,
  Future<SearchCue> Function()? cueLoader,
}) {
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'app-root');
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: initialLocation,
    routes: [
      StatefulShellRoute.indexedStack(
        pageBuilder: (context, state, navigationShell) => _einkPage(
          state,
          AppShellScaffold(
            navigationShell: navigationShell,
            homeScrollController: homeScrollController,
            backendStarter: backendStarter,
          ),
        ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                pageBuilder: (context, state) => _einkPage(
                  state,
                  HomePage(
                    scrollController: homeScrollController,
                    cueLoader: cueLoader ?? ApiClient.instance.searchCue,
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.library,
                pageBuilder: (context, state) => _einkPage(
                  state,
                  LibraryPage(
                    onBrowse: () {
                      shellVisibleTab.value = 0;
                      final shell = StatefulNavigationShell.maybeOf(context);
                      if (shell != null) {
                        shell.goBranch(0);
                      } else {
                        GoRouter.of(context).go(AppRoutes.home);
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.mine,
                pageBuilder: (context, state) =>
                    _einkPage(state, const MinePage()),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.search,
        pageBuilder: (context, state) => _einkPage(state, const SearchPage()),
      ),
      GoRoute(
        path: AppRoutes.settings,
        pageBuilder: (context, state) => _einkPage(state, const SettingsPage()),
      ),
      GoRoute(
        path: AppRoutes.cachedBooks,
        pageBuilder: (context, state) =>
            _einkPage(state, const CachedBooksPage()),
      ),
      GoRoute(
        path: AppRoutes.apiService,
        pageBuilder: (context, state) =>
            _einkPage(state, const ApiServicePage()),
      ),
      GoRoute(
        path: AppRoutes.about,
        pageBuilder: (context, state) => _einkPage(state, const AboutPage()),
      ),
      GoRoute(
        path: AppRoutes.libraryBackup,
        pageBuilder: (context, state) =>
            _einkPage(state, const LibraryBackupPage()),
      ),
      GoRoute(
        path: AppRoutes.webdavSync,
        pageBuilder: (context, state) =>
            _einkPage(state, const WebDavSyncPage()),
      ),
      GoRoute(
        path: AppRoutes.fanqieSync,
        pageBuilder: (context, state) =>
            _einkPage(state, const FanqieSyncPage()),
      ),
      GoRoute(
        path: AppRoutes.readerPreferences,
        pageBuilder: (context, state) =>
            _einkPage(state, const ReaderPreferencesPage()),
      ),
      GoRoute(
        path: AppRoutes.textReplacement,
        pageBuilder: (context, state) =>
            _einkPage(state, const TextReplacementPage()),
      ),
      GoRoute(
        path: AppRoutes.logs,
        pageBuilder: (context, state) =>
            _einkPage(state, const LogViewerPage()),
      ),
      GoRoute(
        path: AppRoutes.coreLibrary,
        pageBuilder: (context, state) =>
            _einkPage(state, const CoreLibraryPage()),
      ),
    ],
    errorPageBuilder: (context, state) => _einkPage(
      state,
      _RouteErrorPage(location: state.uri.toString(), error: state.error),
    ),
  );
}

/// Riverpod provider exposing an auto-disposed [GoRouter] instance.
final appRouterProvider = Provider.autoDispose<GoRouter>((ref) {
  final homeScrollController = ScrollController();
  final router = createAppRouter(homeScrollController: homeScrollController);
  ref.onDispose(() {
    router.dispose();
    homeScrollController.dispose();
  });
  return router;
});

class _RouteErrorPage extends StatelessWidget {
  const _RouteErrorPage({required this.location, this.error});

  final String location;
  final Exception? error;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.compass,
                  size: 36,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 16),
                const Text('页面不存在'),
                if (location.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    location,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () => context.go(AppRoutes.home),
                  child: const Text('返回首页'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
