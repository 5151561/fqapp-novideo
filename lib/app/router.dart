import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../models/media_item.dart';
import '../models/search_discovery.dart';
import '../pages/about_page.dart';
import '../pages/ai_reading/feedback/ai_feedback_manage_page.dart';
import '../pages/ai_reading/settings/ai_book_settings_page.dart';
import '../pages/ai_reading/settings/ai_cache_manage_page.dart';
import '../pages/ai_reading/settings/ai_local_rebind_page.dart';
import '../pages/ai_reading/settings/ai_prompt_candidate_page.dart';
import '../pages/ai_reading/settings/ai_prompt_editor_page.dart';
import '../pages/ai_reading/settings/ai_provider_page.dart';
import '../pages/ai_reading/settings/ai_rate_page.dart';
import '../pages/ai_reading/settings/ai_sandbox_json_page.dart';
import '../pages/ai_reading/settings/ai_sandbox_request_page.dart';
import '../pages/ai_reading/settings/ai_settings_page.dart';
import '../pages/ai_reading/settings/ai_trial_page.dart';
import '../pages/ai_reading/settings/ai_usage_page.dart';
import '../pages/ai_reading/settings/developer_tools_page.dart';
import '../pages/api_service_page.dart';
import '../pages/author_page.dart';
import '../pages/cached_book_reader.dart';
import '../pages/cached_books_page.dart';
import '../pages/category_page.dart';
import '../pages/comic_reader_page.dart';
import '../pages/core_library_page.dart';
import '../pages/fanqie_history_import_page.dart';
import '../pages/fanqie_sync_page.dart';
import '../pages/home_page.dart';
import '../pages/library_backup_page.dart';
import '../pages/log_viewer_page.dart';
import '../pages/mine_page.dart';
import '../pages/multi_device_sync_page.dart';
import '../pages/rank_page.dart';
import '../pages/reader_page.dart';
import '../pages/reader_preferences_page.dart';
import '../pages/search_page.dart';
import '../pages/settings_category_page.dart';
import '../pages/settings_page.dart';
import '../pages/shuqi_detail_page.dart';
import '../pages/sync_folder_picker.dart';
import '../pages/sync_setup_page.dart';
import '../pages/text_replacement_page.dart';
import '../pages/webdav_sync_page.dart';
import '../ui/features/book_detail/views/book_detail_page.dart';
import '../ui/features/shelf/shelf.dart';
import '../ui/features/shell/app_shell_scaffold.dart';
import 'providers.dart';
import 'routes.dart';

export 'routes.dart';

NoTransitionPage<Object?> _einkPage(GoRouterState state, Widget child) =>
    NoTransitionPage<Object?>(key: state.pageKey, child: child);

/// One full-screen route on the root navigator.
///
/// [T] is the page the path stands for. A caller that needs runtime objects
/// hands the configured page over as `extra` (see `AppNavigation.pushPage`);
/// anything else falls back to [orElse], and a path that cannot be built
/// without its page (a deep link to `/reader`, say) lands on the error page
/// instead of a half-initialised screen.
GoRoute _page<T extends Widget>(String path, {T Function()? orElse}) => GoRoute(
  path: path,
  pageBuilder: (context, state) {
    final extra = state.extra;
    final page = extra is T ? extra : orElse?.call();
    return _einkPage(
      state,
      page ?? _RouteErrorPage(location: state.uri.toString()),
    );
  },
);

/// Every full-screen page outside the tab shell.
///
/// Shared by [createAppRouter] and the widget-test host so a page under test
/// navigates through the same table the app ships.
List<RouteBase> appPageRoutes() => [
  // Discovery.
  _page<SearchPage>(AppRoutes.search, orElse: () => const SearchPage()),
  _page<CategoryPage>(AppRoutes.category, orElse: () => const CategoryPage()),
  _page<RankPage>(AppRoutes.rank, orElse: () => const RankPage()),

  // Book.
  GoRoute(
    path: AppRoutes.detailPattern,
    pageBuilder: (context, state) {
      final bookId = state.pathParameters['bookId'] ?? '';
      final query = state.uri.queryParameters;
      final extra = state.extra;
      final initialItem = extra is MediaItem ? extra : null;
      return _einkPage(
        state,
        BookDetailPage(
          bookId: bookId,
          kind: query['kind'] ?? initialItem?.kind ?? 'book',
          source: query['source'] ?? initialItem?.source ?? 'fanqie',
          initialItem: initialItem,
          autoOpenReader:
              query['autoOpen'] == '1' || query['autoOpen'] == 'true',
        ),
      );
    },
  ),
  _page<ShuqiDetailPage>(AppRoutes.shuqiDetail),
  _page<AuthorPage>(AppRoutes.author),
  _page<ReaderPage>(AppRoutes.reader),
  _page<RecentBookReader>(AppRoutes.recentReader),
  _page<ComicReaderPage>(AppRoutes.comicReader),
  _page<Widget>(AppRoutes.imageViewer),

  // Settings.
  _page<SettingsPage>(AppRoutes.settings, orElse: () => const SettingsPage()),
  _page<SettingsCategoryPage>(AppRoutes.settingsCategory),
  _page<CachedBooksPage>(
    AppRoutes.cachedBooks,
    orElse: () => const CachedBooksPage(),
  ),
  _page<ApiServicePage>(
    AppRoutes.apiService,
    orElse: () => const ApiServicePage(),
  ),
  _page<AboutPage>(AppRoutes.about, orElse: () => const AboutPage()),
  _page<LibraryBackupPage>(
    AppRoutes.libraryBackup,
    orElse: () => const LibraryBackupPage(),
  ),
  _page<WebDavSyncPage>(
    AppRoutes.webdavSync,
    orElse: () => const WebDavSyncPage(),
  ),
  _page<MultiDeviceSyncPage>(
    AppRoutes.multiDeviceSync,
    orElse: () => const MultiDeviceSyncPage(),
  ),
  _page<SyncSetupPage>(AppRoutes.syncSetup),
  _page<SyncFolderPicker>(AppRoutes.syncFolderPicker),
  _page<FanqieSyncPage>(
    AppRoutes.fanqieSync,
    orElse: () => const FanqieSyncPage(),
  ),
  _page<FanqieHistoryImportPage>(
    AppRoutes.fanqieHistoryImport,
    orElse: () => const FanqieHistoryImportPage(),
  ),
  _page<ReaderPreferencesPage>(
    AppRoutes.readerPreferences,
    orElse: () => const ReaderPreferencesPage(),
  ),
  _page<TextReplacementPage>(
    AppRoutes.textReplacement,
    orElse: () => const TextReplacementPage(),
  ),
  _page<LogViewerPage>(AppRoutes.logs, orElse: () => const LogViewerPage()),
  _page<CoreLibraryPage>(
    AppRoutes.coreLibrary,
    orElse: () => const CoreLibraryPage(),
  ),

  // AI 阅读优化.
  _page<AiSettingsPage>(
    AppRoutes.aiSettings,
    orElse: () => const AiSettingsPage(),
  ),
  _page<AiProviderPage>(
    AppRoutes.aiProvider,
    orElse: () => const AiProviderPage(),
  ),
  _page<AiProviderEditPage>(AppRoutes.aiProviderEdit),
  _page<AiRatePage>(AppRoutes.aiRate, orElse: () => const AiRatePage()),
  _page<AiUsagePage>(AppRoutes.aiUsage),
  _page<AiCacheManagePage>(
    AppRoutes.aiCacheManage,
    orElse: () => const AiCacheManagePage(),
  ),
  _page<AiCacheBookPage>(AppRoutes.aiCacheBook),
  _page<DeveloperToolsPage>(
    AppRoutes.aiDeveloperTools,
    orElse: () => const DeveloperToolsPage(),
  ),
  _page<AiSandboxJsonPage>(AppRoutes.aiSandboxJson),
  _page<AiSandboxRequestPage>(AppRoutes.aiSandboxRequest),
  _page<AiPromptEditorPage>(AppRoutes.aiPromptEditor),
  _page<AiBookSettingsPage>(AppRoutes.aiBookSettings),
  _page<AiFeedbackManagePage>(AppRoutes.aiFeedbackManage),
  _page<AiPromptCandidatePage>(AppRoutes.aiPromptCandidate),
  _page<AiTrialPage>(AppRoutes.aiTrial),
  _page<AiLocalRebindPage>(AppRoutes.aiLocalRebind),
];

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
                  // 热搜词默认从 provider 里的 ApiClient 取，和页面其余请求走
                  // 同一个客户端；HomePage 自己的 null 仍表示「不接热搜词」。
                  Consumer(
                    builder: (context, ref, _) => HomePage(
                      scrollController: homeScrollController,
                      cueLoader:
                          cueLoader ?? ref.read(apiClientProvider).searchCue,
                    ),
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
      ...appPageRoutes(),
    ],
    errorPageBuilder: (context, state) => _einkPage(
      state,
      _RouteErrorPage(location: state.uri.toString(), error: state.error),
    ),
  );
}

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
