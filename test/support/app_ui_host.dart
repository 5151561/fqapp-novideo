import 'package:material_ui/material_ui.dart';

import 'package:fqapp/services/app_theme.dart';

/// Mounts [home] with the unified app theme used by `main.dart`.
class AppUiHost extends StatelessWidget {
  const AppUiHost({
    super.key,
    required this.home,
    this.navigatorKey,
    this.themeAnimationDuration = const Duration(milliseconds: 200),
  });

  final Widget home;
  final GlobalKey<NavigatorState>? navigatorKey;
  final Duration themeAnimationDuration;

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: navigatorKey,
    theme: AppTheme.createTheme(Brightness.light),
    themeAnimationDuration: themeAnimationDuration,
    home: home,
  );
}
