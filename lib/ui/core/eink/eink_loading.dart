import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:material_ui/material_ui.dart';

/// Zero-animation, zero-Ticker static loading indicator tailored for E-Ink.
///
/// Renders a crisp pure-white pill with a `1.0dp` solid black border and
/// high-contrast static icon + text so EPD panels never ghost on spinning
/// progress arcs.
class EinkLoadingIndicator extends StatelessWidget {
  const EinkLoadingIndicator({
    super.key,
    this.label,
    this.compact = false,
  });

  final String? label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final text = label ?? '加载中…';
    final semantic = text.isEmpty ? '加载中…' : text;
    return Semantics(
      label: semantic,
      liveRegion: true,
      child: ExcludeSemantics(
        child: Container(
          padding: compact
              ? const EdgeInsets.symmetric(horizontal: 10, vertical: 5)
              : const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(compact ? 6 : 8),
            border: Border.all(color: Colors.black, width: 1.0),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.hourglass,
                size: compact ? 13 : 16,
                color: Colors.black,
              ),
              if (text.isNotEmpty) ...[
                SizedBox(width: compact ? 6 : 8),
                Text(
                  text,
                  style: TextStyle(
                    color: Colors.black,
                    fontSize: compact ? 12 : 13,
                    fontWeight: FontWeight.w500,
                    height: 1.2,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Static E-Ink skeleton block: pure white fill with a crisp `1.0dp` solid
/// black border and zero pulsing animation.
class EinkSkeletonBox extends StatelessWidget {
  const EinkSkeletonBox({
    super.key,
    this.width,
    this.height,
    this.borderRadius,
  });

  final double? width;
  final double? height;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: borderRadius ?? BorderRadius.circular(4),
        border: Border.all(color: Colors.black, width: 1.0),
      ),
    );
  }
}
