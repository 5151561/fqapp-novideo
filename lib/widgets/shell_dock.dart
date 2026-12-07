import 'package:cupertino_ui/cupertino_ui.dart';

import '../ui/core/diagnostics/frame_stats.dart';
import 'classic_shell_dock.dart';

/// 主壳层底部导航：首页 / 书架 / 我的。
///
/// 壳层下标：0 首页 / 1 书架 / 2 我的，与 dock 的下标一致。
class ShellDock extends StatelessWidget {
  const ShellDock({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    this.staticMaterial = false,
    this.animating = false,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool staticMaterial;
  final bool animating;

  @override
  Widget build(BuildContext context) {
    if (!FrameStats.enabled) return _buildShell(context);
    final watch = Stopwatch()..start();
    final result = _buildShell(context);
    FrameStats.mark(
      'dock build ${watch.elapsedMicroseconds ~/ 1000}ms '
      'anim=$animating static=$staticMaterial',
    );
    return result;
  }

  Widget _buildShell(BuildContext context) {
    return ClassicShellDock(
      selectedIndex: selectedIndex,
      onSelected: onSelected,
    );
  }
}
