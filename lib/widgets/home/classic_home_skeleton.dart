import 'package:material_ui/material_ui.dart';

import '../../ui/core/eink/eink_loading.dart';
import 'home_shelf.dart';

/// First-load skeleton, shaped like the shelf it is standing in for.
///
/// Static E-Ink skeleton: zero pulsing [AnimationController] or [Ticker],
/// rendering crisp `1.0dp` black-bordered white placeholder boxes.
class ClassicHomeSkeleton extends StatelessWidget {
  const ClassicHomeSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ContinueSkeleton(),
          Padding(
            padding: EdgeInsets.fromLTRB(
              homeGutter,
              homeSectionGap,
              homeGutter,
              homeHeaderGap,
            ),
            child: _Bar(width: 96, height: 18, radius: 4),
          ),
          _GridSkeleton(),
        ],
      ),
    );
  }
}

/// 「继续阅读」那一行字：左侧动作 + 一条书名。
class _ContinueSkeleton extends StatelessWidget {
  const _ContinueSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(homeGutter, 10, homeGutter, 10),
      child: Row(
        children: [
          _Bar(width: 52, height: 11, radius: 4),
          SizedBox(width: 8),
          Expanded(child: _Bar(height: 12, radius: 4)),
        ],
      ),
    );
  }
}

/// 两行三列的书封，与真网格的 5:7 比例、12dp 列距一致。
class _GridSkeleton extends StatelessWidget {
  const _GridSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: homeGutter),
      child: Column(
        children: [
          for (var row = 0; row < 2; row++) ...[
            if (row > 0) const SizedBox(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var column = 0; column < 3; column++) ...[
                  if (column > 0) const SizedBox(width: homeGridGap),
                  const Expanded(child: _CardSkeleton()),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CardSkeleton extends StatelessWidget {
  const _CardSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(aspectRatio: 5 / 7, child: _Bar(radius: 12)),
        SizedBox(height: 8),
        _Bar(height: 14, radius: 4),
        SizedBox(height: 6),
        FractionallySizedBox(
          widthFactor: 0.55,
          alignment: Alignment.centerLeft,
          child: _Bar(height: 14, radius: 4),
        ),
        SizedBox(height: 6),
        FractionallySizedBox(
          widthFactor: 0.4,
          alignment: Alignment.centerLeft,
          child: _Bar(height: 10, radius: 4),
        ),
      ],
    );
  }
}

/// One static black-bordered placeholder bar for E-Ink.
class _Bar extends StatelessWidget {
  const _Bar({this.height, this.width, this.radius = 3});

  final double? height;
  final double? width;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return EinkSkeletonBox(
      width: width,
      height: height,
      borderRadius: BorderRadius.circular(radius),
    );
  }
}
