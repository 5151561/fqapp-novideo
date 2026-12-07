import 'package:fqapp/ui/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'routed_app.dart';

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
  Widget build(BuildContext context) => RoutedTestApp(
    navigatorKey: navigatorKey,
    theme: AppTheme.createTheme(Brightness.light),
    themeAnimationDuration: themeAnimationDuration,
    home: home,
  );
}
