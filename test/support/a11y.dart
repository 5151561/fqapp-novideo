import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

/// 断言当前画面满足三条无障碍准则：可点击节点有读屏标签、触控热区不小于
/// 48×48dp、文字对比度达标。
///
/// 三条一次跑完再统一报告：`meetsGuideline` 遇到第一条不过就抛，改一处跑一次
/// 太慢。调用前要先 `tester.ensureSemantics()`。
///
/// [tapTargets] 为 false 时不查热区——留给版式还没长到 48dp 的页面，它们的热区
/// 检查单独写成一条 `skip` 的用例并列出欠账，不在这里悄悄放过。
///
/// [contrast] 为 false 时不查对比度。这条准则是按节点矩形内的颜色分布估算的：
/// 节点里有大块封面时估的是封面而不是文字，调用方要改用 [contrastRatio] 直接
/// 断言文字颜色。
Future<void> expectAccessible(
  WidgetTester tester, {
  bool tapTargets = true,
  bool contrast = true,
}) async {
  final problems = <String>[];
  for (final guideline in <AccessibilityGuideline>[
    labeledTapTargetGuideline,
    if (tapTargets) androidTapTargetGuideline,
    if (contrast) textContrastGuideline,
  ]) {
    final result = await guideline.evaluate(tester);
    if (!result.passed) {
      problems.add('${guideline.description}\n${result.reason}');
    }
  }
  expect(problems, isEmpty, reason: problems.join('\n\n'));
}

/// WCAG 对比度：两种颜色相对亮度之比，范围 1~21，正文要求不低于 4.5。
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}
