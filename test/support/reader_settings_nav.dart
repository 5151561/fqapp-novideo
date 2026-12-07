import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/widgets/wenku/glass_controls.dart';
import 'package:material_ui/material_ui.dart';

/// 关掉阅读设置面板（标题栏右侧的关闭钮）。
Future<void> closeReaderSettingsSheet(WidgetTester tester) async {
  await tester.tap(find.byTooltip('关闭排版设置'));
  await tester.pumpAndSettle();
}

/// 直接驱动滑条的回调拿到确定量值，效果等同于用户拖到该值后松手。亮度是
/// Material [Slider]，排版参数是 [AppGlassSlider]。
Future<void> setReaderSliderValue(
  WidgetTester tester,
  String sliderKey,
  double value,
) async {
  final finder = find.byKey(ValueKey(sliderKey));
  expect(finder, findsOneWidget, reason: '滑条 $sliderKey 应存在');
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  final widget = tester.widget(finder);
  if (widget is Slider) {
    widget.onChanged!(value);
    widget.onChangeEnd?.call(value);
  } else {
    final slider = widget as AppGlassSlider;
    slider.onChanged!(value);
    slider.onChangeEnd!(value);
  }
  await tester.pumpAndSettle();
}
