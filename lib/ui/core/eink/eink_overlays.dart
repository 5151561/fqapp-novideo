import 'package:material_ui/material_ui.dart';

/// Instant-swap route with zero forward and reverse transition durations for
/// E-Ink panels.
class EinkPageRoute<T> extends PageRouteBuilder<T> {
  EinkPageRoute({
    required WidgetBuilder builder,
    super.settings,
    super.maintainState = true,
    super.fullscreenDialog = false,
    super.allowSnapshotting = false,
  }) : super(
         transitionDuration: Duration.zero,
         reverseTransitionDuration: Duration.zero,
         pageBuilder: (context, _, _) => builder(context),
         transitionsBuilder: (_, _, _, child) => child,
       );
}

/// Modal bottom sheet wrapper tuned for E-Ink: forces
/// [AnimationStyle.noAnimation], pure white background, and a crisp `1.5dp`
/// black border with zero elevation.
Future<T?> showEinkModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useSafeArea = true,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
  BoxConstraints? constraints,
  Color? barrierColor,
  double topRadius = 16,
  RouteSettings? routeSettings,
}) {
  return showModalBottomSheet<T>(
    context: context,
    builder: builder,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    useRootNavigator: useRootNavigator,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    constraints: constraints,
    backgroundColor: Colors.white,
    elevation: 0,
    barrierColor: barrierColor ?? Colors.black.withValues(alpha: 0.16),
    clipBehavior: Clip.antiAlias,
    sheetAnimationStyle: AnimationStyle.noAnimation,
    routeSettings: routeSettings,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(topRadius)),
      side: const BorderSide(color: Colors.black, width: 1.5),
    ),
  );
}

/// Zero-animation dialog wrapper for E-Ink with a light non-smearing barrier
/// and crisp `1.5dp` black-bordered white dialog styling.
Future<T?> showEinkDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  String? barrierLabel,
  Color? barrierColor,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel:
        barrierLabel ??
        MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: barrierColor ?? Colors.black.withValues(alpha: 0.14),
    transitionDuration: Duration.zero,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    transitionBuilder: (_, _, _, child) => child,
    pageBuilder: (dialogContext, _, _) => SafeArea(
      child: Theme(
        data: Theme.of(dialogContext).copyWith(
          dialogTheme: const DialogThemeData(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(12)),
              side: BorderSide(color: Colors.black, width: 1.5),
            ),
          ),
        ),
        child: Builder(builder: builder),
      ),
    ),
  );
}
