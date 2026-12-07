import 'dart:async';

import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/ai_reading/ai_controller.dart';
import '../services/app_log.dart';
import '../services/backend_service.dart';
import '../services/fair_memory.dart';
import '../services/fanqie_sync_service.dart';
import '../services/haptic_preferences.dart';
import '../services/home_feed_cache.dart';
import '../services/legacy_encrypted_hive_migration.dart';
import '../services/library_store.dart';
import '../services/platform_channel.dart';
import '../services/poster_cache.dart';
import '../services/rank_cache.dart';
import '../services/secure_key_provider.dart';
import '../services/shelf_group_store.dart';
import '../services/shelf_store.dart';
import '../services/shelf_view_store.dart';
import '../services/startup_failure.dart';
import '../services/sync/multi_device_sync_service.dart';
import '../services/system_share.dart';
import '../services/tablet_preferences.dart';
import '../services/third_party_licenses.dart';
import '../ui/core/diagnostics/frame_stats.dart';
import '../widgets/home/classic_home_skeleton.dart';

/// `runApp` 之前的运行时装配：许可证、应用内日志、帧耗时采样、系统分享与 Rust 日志桥。
/// 这些都不决定界面能不能起来，所以失败只记日志（见 `main()`）。
Future<void> prepareAppRuntime() async {
  // E-Ink 设备内存普遍偏紧，除澎湃 OS 公平内存回调外，在启动时统一收紧图片缓存上限。
  final imageCache = PaintingBinding.instance.imageCache;
  imageCache.maximumSizeBytes = 48 << 20;
  imageCache.maximumSize = 150;
  registerPortedUiLicenses();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'sync_storage',
    ], await rootBundle.loadString('assets/licenses/sync_storage.txt'));
  });
  // 应用内日志：接管 debugPrint 与 FlutterError.onError，未处理异步异常由
  // `main()` 的 runZonedGuarded 捕获；文件持久化异步开启，失败只退回内存模式。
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

/// Initializes Hive, SharedPreferences, required stores, and optional caches
/// before business pages mount.
Future<void> initializeLocalData() => _loadLocalData();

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

  final spFuture = StartupFailure.run(
    StartupStage.sharedPreferences,
    SharedPreferences.getInstance,
  );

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
    spFuture,
    optional(() async => TabletPreferences.instance.load(await spFuture)),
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
  // 海报缓存的字节预算清扫：超额时删最旧的图。失败不影响任何页面。
  unawaited(PosterCache.instance.enforceBudget());
  // 小米澎湃 OS 公平运行内存：注册 TRIM/KILL 通道回调。必须在启动时构造，
  // 否则广播到达时 Dart 侧还没有处理函数，原生侧只能按“未处理”回。
  FairMemoryService.instance.init();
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
      await (widget.initializer ?? initializeLocalData)();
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
          child: const ExcludeSemantics(
            child: CustomScrollView(
              // 滚动物理跟真实首页一致，否则骨架 → 首页时手感会变一次。
              physics: ClampingScrollPhysics(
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
                  child: ClassicHomeSkeleton(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
