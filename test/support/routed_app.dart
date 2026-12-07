import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/app/router.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// `MaterialApp(home: ...)` for pages that navigate through go_router.
///
/// Hosts [home] at `/` in front of the production page routes
/// ([appPageRoutes]), so `context.push(AppRoutes.x)` from the page under test
/// resolves exactly as it does in the app. The router is created once: pumping
/// this widget again with a different [home] updates the page in place, the
/// way `MaterialApp(home:)` does, instead of resetting the navigation stack.
class RoutedTestApp extends StatefulWidget {
  const RoutedTestApp({
    super.key,
    required this.home,
    this.theme,
    this.darkTheme,
    this.themeMode,
    this.themeAnimationDuration = Duration.zero,
    this.builder,
    this.locale,
    this.supportedLocales = const [Locale('en', 'US')],
    this.localizationsDelegates,
    this.navigatorKey,
    this.navigatorObservers = const [],
    this.scaffoldMessengerKey,
    this.extraRoutes = const [],
    this.overrides = const [],
  });

  final Widget home;
  final ThemeData? theme;
  final ThemeData? darkTheme;
  final ThemeMode? themeMode;
  final Duration themeAnimationDuration;
  final TransitionBuilder? builder;
  final Locale? locale;
  final Iterable<Locale> supportedLocales;
  final Iterable<LocalizationsDelegate<dynamic>>? localizationsDelegates;
  final GlobalKey<NavigatorState>? navigatorKey;
  final List<NavigatorObserver> navigatorObservers;
  final GlobalKey<ScaffoldMessengerState>? scaffoldMessengerKey;

  /// Routes a test adds on top of the production table.
  final List<RouteBase> extraRoutes;

  /// Riverpod provider overrides applied inside the routed app's [ProviderScope].
  final List<Override> overrides;

  @override
  State<RoutedTestApp> createState() => _RoutedTestAppState();
}

class _RoutedTestAppState extends State<RoutedTestApp> {
  late final GoRouter _router = GoRouter(
    navigatorKey: widget.navigatorKey,
    observers: widget.navigatorObservers,
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: const _HomeSlot(),
        ),
      ),
      ...widget.extraRoutes,
      ...appPageRoutes(),
    ],
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  // 路由表里的页面多是 Consumer 组件。测试自己包了 ProviderScope 时这一层
  // 只是透传；没包时让被跳转到的页面也能取到默认依赖。
  Widget build(BuildContext context) => ProviderScope(
    overrides: widget.overrides,
    child: _HomeScope(
      home: widget.home,
      child: MaterialApp.router(
        routerConfig: _router,
        theme: widget.theme,
        darkTheme: widget.darkTheme,
        themeMode: widget.themeMode,
        themeAnimationDuration: widget.themeAnimationDuration,
        builder: widget.builder,
        locale: widget.locale,
        supportedLocales: widget.supportedLocales,
        localizationsDelegates: widget.localizationsDelegates,
        scaffoldMessengerKey: widget.scaffoldMessengerKey,
      ),
    ),
  );
}

class _HomeScope extends InheritedWidget {
  const _HomeScope({required this.home, required super.child});

  final Widget home;

  @override
  bool updateShouldNotify(_HomeScope oldWidget) => home != oldWidget.home;
}

class _HomeSlot extends StatelessWidget {
  const _HomeSlot();

  @override
  Widget build(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_HomeScope>()!.home;
}

RouteMatchList _topRouteMatches(WidgetTester tester) {
  final state = tester.state<_RoutedTestAppState>(find.byType(RoutedTestApp));
  final configuration = state._router.routerDelegate.currentConfiguration;
  final last = configuration.matches.last;
  return last is ImperativeRouteMatch ? last.matches : configuration;
}

/// The page on top of the go_router stack, whether or not it was built yet.
///
/// A push lands in the router's configuration as soon as pending microtasks
/// run (`tester.idle()`), one frame before the Navigator builds the page. Tests
/// that only care which page was requested read it here, so they need not
/// build a whole reader just to check its arguments.
Widget? topRoutedPage(WidgetTester tester) {
  final extra = _topRouteMatches(tester).extra;
  return extra is Widget ? extra : null;
}

/// The declarative URI on top of the go_router stack, whether or not the
/// target page has been built yet.
Uri topRoutedUri(WidgetTester tester) => _topRouteMatches(tester).uri;

/// The `extra` payload attached to the top route on the go_router stack.
Object? topRoutedExtra(WidgetTester tester) => _topRouteMatches(tester).extra;

/// The real shell: [createAppRouter] + `AppShellScaffold`, as `FqApp` mounts it.
///
/// For tests of the backend start gate and the tab shell. Wrap it in a
/// `ProviderScope`, the same as `main()` does.
class AppShellTestApp extends StatefulWidget {
  const AppShellTestApp({super.key, this.backendStarter, this.theme});

  final Future<void> Function()? backendStarter;
  final ThemeData? theme;

  @override
  State<AppShellTestApp> createState() => _AppShellTestAppState();
}

class _AppShellTestAppState extends State<AppShellTestApp> {
  final ScrollController _homeScroll = ScrollController();
  late final GoRouter _router = createAppRouter(
    homeScrollController: _homeScroll,
    backendStarter: widget.backendStarter,
  );

  @override
  void dispose() {
    _router.dispose();
    _homeScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    routerConfig: _router,
    theme: widget.theme,
    themeAnimationDuration: Duration.zero,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
  );
}
