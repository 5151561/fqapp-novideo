import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/routes.dart';
import '../../../services/backend_service.dart';
import '../../../widgets/home/home_design.dart';
import '../../../widgets/shell_dock.dart';
import '../../../widgets/tablet_layout.dart';
import '../../core/diagnostics/frame_stats.dart';
import 'shell_visibility.dart';

/// Persistent top-level shell wrapping [StatefulNavigationShell] from `go_router`.
///
/// Owns backend startup error handling, permanent bottom [ShellDock] (or
/// [TabletNavigation] rail in tablet mode), publishing the visible branch via
/// [shellVisibleTabProvider],
/// and 800ms-debounced repeat-tap scroll-to-top on the Home tab.
class AppShellScaffold extends StatefulWidget {
  const AppShellScaffold({
    super.key,
    required this.navigationShell,
    required this.homeScrollController,
    this.backendStarter,
  });

  final StatefulNavigationShell navigationShell;
  final ScrollController homeScrollController;
  final Future<void> Function()? backendStarter;

  @override
  State<AppShellScaffold> createState() => _AppShellScaffoldState();
}

class _AppShellScaffoldState extends State<AppShellScaffold> {
  String? _backendError;
  DateTime? _lastHomeTabRepeatAt;

  @override
  void initState() {
    super.initState();
    _startBackend();
  }

  Future<void> _startBackend() async {
    setState(() {
      _backendError = null;
    });
    try {
      await (widget.backendStarter ?? BackendService.instance.start)();
    } catch (e) {
      if (mounted) {
        setState(() {
          _backendError = '$e';
        });
      }
    }
  }

  void _selectTab(int index) {
    if (index != widget.navigationShell.currentIndex) {
      FrameStats.mark('shell tab $index');
      widget.navigationShell.goBranch(index);
      return;
    }
    if (index != 0) return;
    final now = DateTime.now();
    final last = _lastHomeTabRepeatAt;
    if (last != null && now.difference(last).inMilliseconds < 800) return;
    _lastHomeTabRepeatAt = now;
    if (!widget.homeScrollController.hasClients) return;
    widget.homeScrollController.jumpTo(
      widget.homeScrollController.position.minScrollExtent,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_backendError != null) {
      return _BackendFailureView(
        error: _backendError!,
        onRetry: _startBackend,
      );
    }
    return _ShellFrame(
      selectedIndex: widget.navigationShell.currentIndex,
      onSelected: _selectTab,
      body: _ShellVisibilityScope(
        visibleTab: widget.navigationShell.currentIndex,
        child: widget.navigationShell,
      ),
    );
  }
}

/// Hands the visible branch index to the pages below as derived state.
///
/// Pages read it through [shellVisibleTabProvider]; nothing writes to it, so
/// the value can never drift from what the shell is actually showing.
class _ShellVisibilityScope extends StatelessWidget {
  const _ShellVisibilityScope({required this.visibleTab, required this.child});

  final int visibleTab;
  final Widget child;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [shellVisibleTabProvider.overrideWithValue(visibleTab)],
    child: child,
  );
}

class _ShellFrame extends StatelessWidget {
  const _ShellFrame({
    required this.selectedIndex,
    required this.onSelected,
    required this.body,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget body;

  @override
  Widget build(BuildContext context) {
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
              TabletNavigation(selected: selectedIndex, onSelected: onSelected),
            Expanded(key: const ValueKey('root-tab-content'), child: body),
          ],
        ),
      ),
      bottomNavigationBar: tablet
          ? null
          : ShellDock(
              selectedIndex: selectedIndex,
              onSelected: onSelected,
              staticMaterial: false,
            ),
    );
  }
}

/// Full-screen fallback rendered when the local backend fails to start,
/// preserving offline reading, retry, and API service panel entries.
class _BackendFailureView extends StatelessWidget {
  const _BackendFailureView({required this.error, required this.onRetry});

  final String error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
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
                  onPressed: () => context.push(AppRoutes.cachedBooks),
                  icon: const Icon(LucideIcons.download),
                  label: const Text('离线阅读'),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    error,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Colors.red),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: onRetry, child: const Text('重试')),
                TextButton.icon(
                  onPressed: () => context.push(AppRoutes.apiService),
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
