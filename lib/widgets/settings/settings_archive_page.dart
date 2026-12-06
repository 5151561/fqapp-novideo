import 'package:cupertino_ui/cupertino_ui.dart';

import '../wenku/wenku_ui.dart';

/// Feature shell for settings pages.
class SettingsArchivePage extends StatelessWidget {
  const SettingsArchivePage({
    super.key,
    required this.title,
    required this.code,
    required this.child,
    this.actions = const [],
    this.classicBottomBar,
  });

  final String title;
  final String code;
  final Widget child;
  final List<Widget> actions;
  final Widget? classicBottomBar;

  @override
  Widget build(BuildContext context) {
    return ClassicFeaturePage(
      title: title,
      actions: actions,
      bottomNavigationBar: classicBottomBar,
      child: child,
    );
  }
}
