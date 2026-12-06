import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/bootstrap.dart';
import 'pages/api_service_page.dart';
import 'pages/cached_books_page.dart';
import 'pages/home_page.dart';
import 'pages/library_page.dart';
import 'pages/mine_page.dart';
import 'services/api_client.dart';
import 'services/app_log.dart';
import 'services/app_theme.dart';
import 'services/backend_service.dart';
import 'services/frame_stats.dart';
import 'services/shell_visibility.dart';
import 'services/tablet_preferences.dart';
import 'ui/core/eink/eink_flash_overlay.dart';
import 'widgets/home/home_design.dart';
import 'widgets/shell_dock.dart';
import 'widgets/tablet_layout.dart';

export 'app/bootstrap.dart' show AppBootstrap;

Future<void> main() async {
  // 绑定初始化与 runApp 必须处在同一个 Zone：此前 `ensureInitialized` 在
  // Zone 外、`runApp` 在 `runZonedGuarded` 里，Flutter 每次冷启动都会断言
  // 「Zone mismatch」并把它当成框架异常抛出来（真机 app.log 每次启动一条
  // `[E] framework: Zone mismatch`，2026-10-25），把真正的异常淹没在启动
  // 噪声里。因此整条启动流程收进同一个受保护的 Zone。
  await runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    // 装配失败不许挡住界面：记一条错误后照常 runApp，各页面自行退化。
    try {
      await prepareAppRuntime();
    } catch (error, stack) {
      AppLog.e('main', '启动装配失败，继续挂载界面', error: error, stack: stack);
    }
    runApp(const ProviderScope(child: FqApp()));
  }, (error, stack) => AppLog.e('zone', '未捕获异步异常', error: error, stack: stack));
}

class FqApp extends StatefulWidget {
  const FqApp({super.key, this.initializer, this.backendStarter});

  /// Test seams for the real production tree. Production leaves them null:
  /// startup uses [initializeLocalData] and the real backend.
  @visibleForTesting
  final Future<void> Function()? initializer;
  @visibleForTesting
  final Future<void> Function()? backendStarter;

  @override
  State<FqApp> createState() => _FqAppState();
}

class _FqAppState extends State<FqApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  Future<void> _initializeData() =>
      (widget.initializer ?? initializeLocalData)();

  @override
  void dispose() {
    BackendService.instance.cancelStartupTimeout();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      navigatorObservers: [],
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final palette = HomePalette.of(context);
        final content = EinkFlashOverlay(
          child: TabletLayout(
            preference: TabletPreferences.instance.enabled,
            child: child ?? const SizedBox.shrink(),
          ),
        );
        // Global disableAnimations: true guarantees zero transition /
        // ripple / shimmer ghosting across every route, sheet, dialog,
        // and widget on dedicated E-Ink hardware.
        return MediaQuery(
          data: media.copyWith(disableAnimations: true),
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            // Routes without an AppBar need a live fallback above the
            // Navigator; the covered root route cannot paint its style.
            value: SystemUiOverlayStyle.dark.copyWith(
              statusBarColor: palette.canvas,
              systemNavigationBarColor: palette.canvas,
              systemNavigationBarDividerColor: palette.canvas,
              systemNavigationBarIconBrightness: Brightness.dark,
            ),
            child: content,
          ),
        );
      },
      title: '什锦铺',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.createTheme(Brightness.light),
      themeMode: ThemeMode.light,
      themeAnimationDuration: Duration.zero,
      // 全 App 文案是中文，系统文本菜单（复制/粘贴/全选）与 Material
      // 内置文案也必须跟着中文：缺 delegates 时一律回退英文（#79）。
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: AppBootstrap(
        backendStarter:
            widget.backendStarter ?? BackendService.instance.start,
        initializer: _initializeData,
        child: RootShell(backendStarter: widget.backendStarter),
      ),
    );
  }
}

class RootShell extends StatefulWidget {
  final Future<void> Function()? backendStarter;

  const RootShell({super.key, this.backendStarter});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  int _index = 0;

  /// 已挂载过的 tab。未访问的页不进 Stack，避免提前挂载。
  final Set<int> _visitedTabs = {0};

  /// 页面 widget 缓存：State 由框架保活，缓存的 widget 只是配置描述，
  /// 不影响主题等 inherited 依赖的正常更新。
  final Map<int, Widget> _tabCache = {};

  /// 首页 feed 的滚动控制器，由壳层持有以便底部栏触发回顶部。
  final ScrollController _homeScroll = ScrollController();

  /// 上一次「重复点击底部首页 tab」的时间，用于 800ms 防抖。
  ///
  /// 官方对重复点击用 `throttleFirst(800L, MILLISECONDS)`
  /// （BookshelfVideoMultiTabFragment.java:101）。
  DateTime? _lastHomeTabRepeatAt;

  /// 底部 tab 被选中。重复点当前 tab 时回到首页顶部。
  void _selectTab(int index) {
    if (index != _index) {
      FrameStats.mark('shell tab $index');
      shellVisibleTab.value = index;
      setState(() {
        _index = index;
        _visitedTabs.add(index);
      });
      return;
    }
    if (index != 0) return; // 只有首页有 feed 需要回顶
    final now = DateTime.now();
    final last = _lastHomeTabRepeatAt;
    if (last != null && now.difference(last).inMilliseconds < 800) return;
    _lastHomeTabRepeatAt = now;
    if (!_homeScroll.hasClients) return;
    // 官方是瞬间跳转（scrollToPosition(0)），没有动画。
    _homeScroll.jumpTo(_homeScroll.position.minScrollExtent);
  }

  Widget _tabChild(int index) =>
      _tabCache.putIfAbsent(index, () => _buildTabChild(index));

  Widget _buildTabChild(int index) {
    switch (index) {
      case 0:
        return HomePage(
          scrollController: _homeScroll,
          cueLoader: ApiClient.instance.searchCue,
        );
      case 1:
        // 空书架上的「去书城找书」切回首页 tab。
        return LibraryPage(onBrowse: () => _selectTab(0));
      default:
        return const MinePage();
    }
  }

  String? _backendError;

  @override
  void initState() {
    super.initState();
    // 初始可见页：页面据此决定是否暂停定时器。
    shellVisibleTab.value = _index;
    _startBackend();
  }

  Future<void> _startBackend() async {
    setState(() {
      _backendError = null;
    });
    try {
      await (widget.backendStarter ?? BackendService.instance.start)();
      // 成功路径不再有整屏闸门，界面不需要为此重建；只有失败才要换屏。
    } catch (e) {
      if (mounted) {
        setState(() {
          _backendError = '$e';
        });
      }
    }
  }

  @override
  void dispose() {
    _homeScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 后端起不来时保留整屏错误页：原因、重试与服务面板入口都必须在。
    // 本地服务没起来时用户仍要能进离线阅读、查服务面板、或重置代理再试
    // （#318 只动成功路径的等待提示）。
    if (_backendError != null) return _backendFailureView(context);
    // 成功路径不再整屏遮罩：壳层与首页立刻出现，本地服务在后台静默启动，
    // 等待反馈交给首页自己的骨架。核心就绪后数据直接落位，用户无需重试
    // （传输层会把启动期间的请求排队到核心就绪为止）。
    final tablet = TabletLayout.activeOf(context);
    final palette = HomePalette.of(context);
    return Scaffold(
      extendBody: true,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: palette.canvas,
          systemNavigationBarColor: palette.canvas,
          systemNavigationBarDividerColor: palette.canvas,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        child: Row(
          children: [
            if (tablet)
              TabletNavigation(selected: _index, onSelected: _selectTab),
            Expanded(
              key: const ValueKey('root-tab-content'),
              child: Stack(
                key: const ValueKey('root-page-stack'),
                fit: StackFit.expand,
                children: [
                  for (var i = 0; i < 3; i++)
                    if (_visitedTabs.contains(i))
                      KeyedSubtree(
                        key: ValueKey('root-tab-$i'),
                        child: Offstage(
                          key: ValueKey('root-tab-offstage-$i'),
                          offstage: i != _index,
                          child: RepaintBoundary(
                            child: TickerMode(
                              enabled: i == _index,
                              child: _tabChild(i),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: tablet
          ? null
          : ShellDock(
              selectedIndex: _index,
              onSelected: _selectTab,
              staticMaterial: false,
            ),
    );
  }

  /// 后端启动失败时的整屏错误页。
  ///
  /// 失败路径必须说清原因并留下重试与服务面板入口：本地服务没起来时，用户
  /// 仍要能进离线阅读、查服务面板、或重置代理后再试。成功路径不再显示这层
  /// 整屏提示（#318），所以这里是唯一还会整屏接管的地方。
  Widget _backendFailureView(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.triangle_alert,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 16),
                const Text('启动失败'),
                TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const CachedBooksPage()),
                  ),
                  icon: const Icon(LucideIcons.download),
                  label: const Text('离线阅读'),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    _backendError ?? '',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Colors.red),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _startBackend,
                  child: const Text('重试'),
                ),
                TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ApiServicePage()),
                  ),
                  icon: const Icon(LucideIcons.settings),
                  label: const Text('服务面板'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
