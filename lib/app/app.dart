import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../services/backend_service.dart';
import '../services/tablet_preferences.dart';
import '../ui/core/eink/eink_flash_overlay.dart';
import '../ui/core/theme/app_theme.dart';
import '../widgets/home/home_design.dart';
import '../widgets/tablet_layout.dart';
import 'bootstrap.dart';
import 'router.dart';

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
  static final ThemeData _lightTheme = AppTheme.createTheme(Brightness.light);

  late final ScrollController _homeScrollController;
  late final GoRouter _router;

  Future<void> _initializeData() =>
      (widget.initializer ?? initializeLocalData)();

  @override
  void initState() {
    super.initState();
    _homeScrollController = ScrollController();
    _router = createAppRouter(
      homeScrollController: _homeScrollController,
      backendStarter: widget.backendStarter,
    );
  }

  @override
  void dispose() {
    _router.dispose();
    _homeScrollController.dispose();
    BackendService.instance.cancelStartupTimeout();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      routerConfig: _router,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final palette = HomePalette.of(context);
        final gated = AppBootstrap(
          backendStarter:
              widget.backendStarter ?? BackendService.instance.start,
          initializer: _initializeData,
          child: child ?? const SizedBox.shrink(),
        );
        final content = EinkFlashOverlay(
          child: TabletLayout(
            preference: TabletPreferences.instance.enabled,
            child: gated,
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
      theme: _lightTheme,
      themeMode: ThemeMode.light,
      themeAnimationDuration: Duration.zero,
      // 全 App 文案是中文，系统文本菜单（复制/粘贴/全选）与 Material
      // 内置文案也必须跟着中文：缺 delegates 时一律回退英文（#79）。
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
    );
  }
}
