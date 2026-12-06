import 'services/tablet_preferences.dart';
import 'services/fanqie_sync_service.dart';
import 'widgets/tablet_layout.dart';
import 'services/platform_channel.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart'
    show LicenseRegistry, LicenseEntryWithLineBreaks;
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

import 'dart:async';

import 'pages/home_page.dart';
import 'pages/api_service_page.dart';
import 'pages/cached_books_page.dart';
import 'pages/library_page.dart';
import 'pages/mine_page.dart';
import 'pages/theme_page.dart';
import 'services/app_log.dart';
import 'services/frame_stats.dart';
import 'services/shell_visibility.dart';
import 'services/app_theme.dart';
import 'services/app_theme_style.dart';
import 'services/appearance_prewarm.dart';
import 'services/app_style_tokens.dart';
import 'services/api_client.dart';
import 'services/ai_reading/ai_controller.dart';
import 'services/sync/multi_device_sync_service.dart';
import 'services/backend_service.dart';
import 'services/legacy_encrypted_hive_migration.dart';
import 'services/fair_memory.dart';
import 'services/home_feed_cache.dart';
import 'services/haptic_preferences.dart';
import 'services/library_store.dart';
import 'services/legacy_ui_notice.dart';
import 'services/rank_cache.dart';
import 'services/system_share.dart';
import 'services/poster_cache.dart';
import 'services/shelf_group_store.dart';
import 'services/shelf_store.dart';
import 'services/shelf_view_store.dart';
import 'services/secure_key_provider.dart';
import 'services/startup_failure.dart';
import 'services/third_party_licenses.dart';
import 'widgets/app_ui/app_ui_scope.dart';
import 'widgets/shell_dock.dart';
import 'widgets/home/home_design.dart';
import 'widgets/home/home_skeleton.dart';
import 'widgets/home/classic_home_skeleton.dart';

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
      await _prepareRuntime();
    } catch (error, stack) {
      AppLog.e('main', '启动装配失败，继续挂载界面', error: error, stack: stack);
    }
    // 首帧主题：本地数据还没读完就画骨架，会让「系统浅色 + 应用内强制深色 /
    // 墨水屏」的用户先闪一整屏浅色。外观偏好只有几个键，读它比整包本地数据
    // 快得多，所以先单独预热一次，再进 runApp。
    //
    // 但这条 I/O 走平台通道，不能无上限地挡住 runApp：超时就用默认值启动，
    // `_loadLocalData` 后面还会再读一次并纠正。
    await primeWithBudget(const Duration(milliseconds: 300));
    runApp(const ProviderScope(child: FqApp()));
  }, (error, stack) => AppLog.e('zone', '未捕获异步异常', error: error, stack: stack));
}

/// `runApp` 之前的运行时装配：桌面窗口回调、应用内日志、分享与 Rust 日志的桥。
/// 这些都不决定界面能不能起来，所以失败只记日志（见 [main]）。
Future<void> _prepareRuntime() async {
  registerPortedUiLicenses();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'sync_storage',
    ], await rootBundle.loadString('assets/licenses/sync_storage.txt'));
  });
  // iOS 没有窗口管理器:文件通路接到 Dart 侧实现(见 ios_platform.dart)。
  // 应用内日志：接管 debugPrint 与 FlutterError.onError，未处理异步异常由
  // [main] 的 runZonedGuarded 捕获；文件持久化异步开启，失败只退回内存模式。
  AppLog.instance.install();
  unawaited(AppLog.instance.startPersistence());
  // 帧耗时采样（debug/profile）：真机上唯一能拿到 UI/raster 拆分的手段。
  // release 里 install() 直接返回，不产生任何开销。
  FrameStats.install();
  // 「系统分享」走 Android 的 Intent.ACTION_SEND（官方同一条路径）。
  // 插件回 false 表示没能调起选择器（没有可分享的应用），必须原样返回：
  // 「调不起来」与「已分享」是两件事。
  SharePlusLite.handler = ({required title, required text}) async {
    final launched = await const AppMethodChannel(
      'fqapp/share',
    ).invokeMethod<bool>('shareText', {'title': title, 'text': text});
    return launched ?? false;
  };
  // Rust 核心日志的读取入口：日志页「Rust」视图读 runtime_dir/rust.log。
  // 核心只在 Android 落盘（桌面/测试构建不装 logger），读不到时页面给空态。
  RustLogSource.reader = BackendService.instance.readRustLog;
}

Future<void> _initializeLocalData() {
  final initialization = _loadLocalData();
  return initialization;
}

Future<void> _loadLocalData() async {
  await StartupFailure.run(StartupStage.hive, () => Hive.initFlutter());
  await StartupFailure.run(StartupStage.hive, LegacyEncryptedHiveMigration.run);
  // 以下初始化互相独立（各开各的 box / 各读各的配置），串行等只会把
  // 磁盘 I/O 叠加到冷启动里；并行发起，失败语义与串行时一致：必需项
  // （书架/历史）失败仍使启动失败，可选项各自吞错退化。
  Future<void> optional(Future<void> Function() run) async {
    try {
      await run();
    } catch (error, stack) {
      // 可选项失败时启动照常继续，但必须留下可检索的记录，否则一个永远
      // 打不开的可选 box 会以「某功能默默不生效」的形式表现出来。
      AppLog.w('startup', '可选本地数据初始化失败，已跳过', error: error, stack: stack);
    }
  }

  // SharedPreferences 与主题样式原本串在并行段之后：闸门要等它们依次返回，
  // 冷启动因此多出两轮顺序 I/O。并入并行段后，闸门时长从「两段串行」变成
  // 「取最慢的一段」——等待感来自最慢的那项，不是项数之和（#318）。
  final spFuture = StartupFailure.run(
    StartupStage.sharedPreferences,
    SharedPreferences.getInstance,
  );
  final themeStyleFuture = AppThemeStyleStore.instance.load();

  await Future.wait<void>([
    // Load before interactive pages mount, so a saved opt-out applies at launch.
    optional(HapticPreferences.instance.load),
    StartupFailure.run(StartupStage.history, LibraryStore.instance.init),
    StartupFailure.run(StartupStage.shelf, ShelfStore.instance.init),
    // 番茄账号同步：只读偏好与待传队列，失败只让同步退化，不拖启动。
    optional(FanqieSync.instance.init),
    // 书架分组与视图偏好都在书架数据之后装配：页面首帧就能读到版式，
    // 分组只在就绪后参与筛选（未就绪时读 API 安全降级）。两者都是可选数据，
    // 打不开时页面退化为「全部 / 默认版式」而不是拖住启动。
    optional(ShelfGroupStore.instance.init),
    optional(ShelfViewStore.instance.load),
    // 首页 feed 的冷启动缓存也是可选数据：打不开就当没有缓存，
    // 首页退化为先加载再显示，其余行为不变。
    optional(() async {
      HomeFeedCache.hiveReady = true;
      await HomeFeedCache.instance.warmUp();
      // HomeFeedCache 自己把「不可用」当成「没有缓存」处理。
    }),
    // 榜单缓存同理：开箱失败只是退化为每次现拉。
    optional(() async {
      RankCache.hiveReady = true;
      await RankCache.instance.warmUp();
      // RankCache 自己把「不可用」当成「没有缓存」处理。
    }),
    // AI 设置/缓存/反馈箱：失败只让 AI 功能退化，不能拖住阅读。
    optional(AiReadingController.instance.init),
    // 主题样式与 SharedPreferences 一并并行：两者都是启动链上的必要项，
    // 不该排在并行段之后串行等。prefs 读失败即启动失败(失败页 + 重试);
    // 样式 store 是可选外观偏好,内部吞错,读失败只回落默认外观(#421)。
    spFuture,
    optional(() async => TabletPreferences.instance.load(await spFuture)),
    themeStyleFuture,
  ]);
  // Until the saved profile loads, retain history so a startup write cannot
  // turn old cloud records into deletions.
  LibraryStore.instance.keepHistoryForSync = true;
  // 多端同步的网络或安全存储故障不阻塞本机阅读。旧 WebDAV 配置由统一服务只读接管，绝不在这里启动云端覆盖流程。
  unawaited(
    optional(() async {
      final sync = MultiDeviceSyncService.instance;
      await sync.initialize();
    }),
  );
  // 桌面端老板键偏好与全局热键监听：可选能力，失败只退化为未启用。
  // 海报缓存的字节预算清扫：超额时删最旧的图。失败不影响任何页面。
  unawaited(PosterCache.instance.enforceBudget());
  // 小米澎湃 OS 公平运行内存：注册 TRIM/KILL 通道回调。必须在启动时构造，
  // 否则广播到达时 Dart 侧还没有处理函数，原生侧只能按“未处理”回。
  FairMemoryService.instance.init();
}

class FqApp extends StatefulWidget {
  const FqApp({
    super.key,
    this.initializer,
    this.backendStarter,
    this.styleStore,
  });

  /// Test seams for the real production tree. Production leaves them null:
  /// startup uses [_initializeLocalData] and the real backend, and appearance
  /// reads the device-wide [AppThemeStyleStore.instance].
  @visibleForTesting
  final Future<void> Function()? initializer;
  @visibleForTesting
  final Future<void> Function()? backendStarter;
  @visibleForTesting
  final AppThemeStyleStore? styleStore;

  @override
  State<FqApp> createState() => _FqAppState();
}

class _FqAppState extends State<FqApp> {
  AppThemeStyleStore get _styleStore =>
      widget.styleStore ?? AppThemeStyleStore.instance;
  final _navigatorKey = GlobalKey<NavigatorState>();

  Future<void> _initializeData() =>
      (widget.initializer ?? _initializeLocalData)();

  @override
  void dispose() {
    BackendService.instance.cancelStartupTimeout();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _styleStore,
      builder: (context, _) {
        return MaterialApp(
          navigatorKey: _navigatorKey,
          navigatorObservers: [],
          builder: (context, child) {
            final media = MediaQuery.of(context);
            final palette = HomePalette.of(context);
            final content = TabletLayout(
              preference: TabletPreferences.instance.enabled,
              child: child ?? const SizedBox.shrink(),
            );
            // Global disableAnimations: true guarantees zero transition /
            // ripple / shimmer ghosting across every route, sheet, dialog,
            // and widget on dedicated E-Ink hardware.
            return MediaQuery(
              data: media.copyWith(disableAnimations: true),
              child: AppUiScope(
                store: _styleStore,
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
              ),
            );
          },
          title: '什锦铺',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.createTheme(
            Brightness.light,
            style: _styleStore.value,
          ),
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
      },
    );
  }
}

/// Opens local data before any page can access LibraryStore's boxes. Failed
/// initialization is retryable without clearing or replacing the user's data.
/// See .agents/notes/implemented/bug-fix/2026-09-17-reviewed-runtime-boundaries.md.
///
/// When [backendStarter] is provided, the backend starts concurrently with
/// local-data init instead of waiting for it (the two chains are independent:
/// the backend only needs the asset bundle + app dir, never Hive/SharedPrefs
/// stores). The backend future is deliberately NOT awaited here: RootShell
/// awaits the same shared future (BackendService.start is idempotent) and
/// owns backend-error UI. When null (widget tests), no backend starts here.
class AppBootstrap extends StatefulWidget {
  final Widget child;
  final Future<void> Function()? initializer;
  final Future<void> Function()? backendStarter;

  const AppBootstrap({
    super.key,
    required this.child,
    this.initializer,
    this.backendStarter,
  });

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap> {
  bool _initializing = false;
  bool _ready = false;
  bool _failed = false;
  StartupStage? _failedStage;
  String _failureDiagnostics = '';
  Future<void>? _backendFuture;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    if (_initializing || _ready) return;
    setState(() {
      _initializing = true;
      _failed = false;
    });
    // Start the backend before awaiting local data (see class doc): the
    // two chains run concurrently; a retry must not start it twice.
    _backendFuture ??= widget.backendStarter?.call();
    // Attach a no-op error handler so a backend failure is never reported
    // as an unhandled async error if RootShell never mounts to await the
    // same future (e.g. local-data init keeps failing). RootShell awaiting
    // the original future still observes the error.
    unawaited(_backendFuture?.then<void>((_) {}, onError: (_) {}));
    try {
      await (widget.initializer ?? _initializeLocalData)();
      if (mounted) setState(() => _ready = true);
    } catch (error, stack) {
      final failure = error is StartupFailure ? error : null;
      AppLog.e(
        'startup',
        '本地数据初始化失败，阶段：${failure?.stage.label ?? '未知'}',
        error: failure?.cause ?? error,
        stack: stack,
      );
      if (mounted) {
        setState(() {
          _failed = true;
          _failedStage = failure?.stage;
          _failureDiagnostics = formatLogLines(
            AppLog.instance.entries
                .where((entry) => entry.tag == 'startup' || entry.tag == 'keys')
                .toList()
                .reversed
                .take(20)
                .toList(),
          );
        });
      }
    } finally {
      _initializing = false;
    }
  }

  void _retry() {
    if (_initializing || _ready) return;
    SecureKeyProvider.instance.retryFailedLoads();
    _initialize();
  }

  Future<void> _copyDiagnostics() async {
    try {
      await Clipboard.setData(ClipboardData(text: _failureDiagnostics));
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已复制诊断，请粘贴到问题反馈中')));
    } on PlatformException {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('复制失败，请重试或长按下方日志复制')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return widget.child;
    if (_failed) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.triangle_alert,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(height: 16),
                    const Text('无法读取本地数据'),
                    const SizedBox(height: 8),
                    Text(
                      _failedStage?.hint ?? '本地数据初始化失败，请重试；若仍失败，请提供应用日志。',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      alignment: WrapAlignment.center,
                      children: [
                        OutlinedButton(
                          onPressed: _retry,
                          child: const Text('重试'),
                        ),
                        TextButton(
                          onPressed: _copyDiagnostics,
                          child: const Text('复制诊断'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text('诊断日志（可长按复制）'),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      height: 240,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: SingleChildScrollView(
                        primary: false,
                        child: SelectableText(
                          _failureDiagnostics,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    // 成功路径不再整屏「转圈 + 文案」：本地数据就绪前用首页骨架占住版式。
    // 骨架屏的价值正是让真卡片落位时不跳，而一句「正在读取本地数据…」配
    // 转圈只会让人读成应用卡住。提示语留给失败路径——那一屏必须说清
    // 「没读到」并给出重试（#318）。
    return Scaffold(
      body: SafeArea(
        child: Semantics(
          // 骨架是纯形状，读屏用户拿不到任何加载提示：旧实现有一句
          // 「正在读取本地数据…」，这里把它降级成无障碍标签——文案不再占屏，
          // 但状态仍然说得出。
          label: '正在读取本地数据…',
          liveRegion: true,
          child: ExcludeSemantics(
            child: CustomScrollView(
              // 滚动物理跟真实首页一致，否则骨架 → 首页时手感会变一次。
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverToBoxAdapter(
                  // 骨架自带的脉动保留：它在说「还在加载」，而不是界面卡住。
                  //
                  // 代价是「本地数据未就绪」态没有静止的一帧——测试里不能靠
                  // `pumpAndSettle()` 等它停下来（会卡到超时），要用有界推进
                  // 推到目标出现为止（见 test/support/pump_until.dart 的
                  // pumpUntilFound）。
                  child: AppStyleTokens.of(context).isClassic
                      ? const ClassicHomeSkeleton()
                      : const HomeSkeleton(),
                ),
              ],
            ),
          ),
        ),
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
  bool _legacyNoticeScheduled = false;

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
      if (mounted) _scheduleLegacyUiNotice();
    } catch (e) {
      if (mounted) {
        setState(() {
          _backendError = '$e';
        });
      }
    }
  }

  void _scheduleLegacyUiNotice() {
    if (_legacyNoticeScheduled) return;
    _legacyNoticeScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_maybeShowLegacyUiNotice());
    });
  }

  Future<void> _maybeShowLegacyUiNotice() async {
    if (!mounted || !await LegacyUiNotice.shouldShow()) return;
    if (!mounted) return;
    // Mark before showing: if the process is killed while the dialog is on
    // screen, the next launch must not show it again.
    await LegacyUiNotice.markSeen();
    if (!mounted) return;
    final goToTheme = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('界面UI已升级'),
        content: const Text('新版默认使用档案界面。想继续使用经典界面，可以到「设置 → 主题」切换。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('知道了'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('去设置'),
          ),
        ],
      ),
    );
    if (!mounted || goToTheme != true) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const ThemePage()));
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
