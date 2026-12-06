// Ported from Wenku8_Flutter@ebcd7f1, lib/reader_chrome.dart.
// ReaderChromeLayer retains paint-only translation/scale (no opacity saveLayer).
// All blur/shader edge overlays are removed for zero-shader E-Ink rendering.
import 'package:material_ui/material_ui.dart';

class ReaderChromeLayer extends StatelessWidget {
  const ReaderChromeLayer({
    super.key,
    required this.animation,
    required this.child,
    this.slide = Offset.zero,
    this.paintPadding = EdgeInsets.zero,
    this.curve = Curves.easeOutCubic,
    this.scaleFrom = 1,
    this.clip = true,
    this.maintainSize = false,
    this.interactionThreshold = .95,
  }) : assert(interactionThreshold >= 0 && interactionThreshold <= 1);

  final Animation<double> animation;
  final Widget child;
  final Offset slide;
  final EdgeInsets paintPadding;
  final Curve curve;
  final double scaleFrom;
  final bool clip;
  final bool maintainSize;
  final double interactionThreshold;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final inactive =
          animation.value == 0 || animation.value < interactionThreshold;
      final progress = curve.transform(animation.value.clamp(0.0, 1.0));
      final layer = IgnorePointer(
        ignoring: inactive,
        child: ExcludeSemantics(
          excluding: inactive,
          child: ClipRect(
            clipBehavior: clip ? Clip.hardEdge : Clip.none,
            child: FractionalTranslation(
              translation: slide * (1 - progress),
              child: Transform.scale(
                scale: scaleFrom + (1 - scaleFrom) * progress,
                child: Padding(padding: paintPadding, child: child),
              ),
            ),
          ),
        ),
      );
      if (!maintainSize) {
        return Offstage(offstage: animation.value == 0, child: layer);
      }
      return Visibility(
        visible: animation.value != 0,
        maintainState: true,
        maintainAnimation: true,
        maintainSize: true,
        child: TickerMode(enabled: animation.value != 0, child: layer),
      );
    },
  );
}

/// Retained as a no-op placeholder so the reader's paper stays completely
/// untouched with zero blur or gradient edge shaders.
class ReaderEdgeBlur extends StatelessWidget {
  const ReaderEdgeBlur({
    super.key,
    required this.animation,
    this.headerExtent = 66,
    this.bottomExtent = 140,
  });

  final Animation<double> animation;
  final double headerExtent;
  final double bottomExtent;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
