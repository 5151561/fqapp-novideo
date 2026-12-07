import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../home/home_design.dart';
import '../home/home_shelf.dart';
import 'classic_search_source_switch.dart';

/// 经典搜索页的范围条：分类页签 + 来源切换。
///
/// 这是固定顶栏的第二层（第一层是 AppBar 里的搜索框）。分类页签沿用原来的
/// [ChoiceChip] 样式，横向滚动；右侧接一根 1×20 的竖线，再往右是固定的
/// 「番茄 | 书旗」两段切换。选中书旗时分类页签直接通过边框/文字样式标示禁用并
/// 停止响应点击（不使用离屏 saveLayer 的 Opacity/ShaderMask），退出书旗只能点
/// 「番茄」。
class ClassicSearchScopeBar extends StatelessWidget {
  final List<String> categories;
  final int selectedIndex;
  final bool shuqi;
  final ValueChanged<int> onSelectCategory;
  final ValueChanged<bool> onSelectSource;

  const ClassicSearchScopeBar({
    super.key,
    required this.categories,
    required this.selectedIndex,
    required this.shuqi,
    required this.onSelectCategory,
    required this.onSelectSource,
  });

  /// 范围条高度：48dp 起，随字体缩放长大（与首页顶栏同一口径）。
  static double heightFor(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final scale = scaler.scale(13) / 13;
    return math.max(48, 48 + (scale - 1).clamp(0.0, 2.0) * 16);
  }

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final height = heightFor(context);
    return SizedBox(
      height: height,
      child: Row(
        children: [
          Expanded(child: _categories(palette)),
          Container(width: 1, height: 20, color: palette.line),
          Padding(
            padding: const EdgeInsets.only(left: 12, right: homeGutter),
            child: ClassicSearchSourceSwitch(
              shuqi: shuqi,
              tapHeight: height,
              onChanged: onSelectSource,
            ),
          ),
        ],
      ),
    );
  }

  Widget _categories(HomePalette palette) {
    final list = ListView(
      key: const Key('search-category-tabs'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(
        left: homeGutter - 4,
        right: homeGutter - 8,
      ),
      children: [
        for (var index = 0; index < categories.length; index++)
          // chip 画出来只有 31dp 高，范围条有 48dp：整格（含左右 4dp 间距）
          // 都算这一项的触控热区，读屏上与 chip 合并成一个节点。
          MergeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: shuqi ? null : () => onSelectCategory(index),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Center(child: _chip(palette, index)),
              ),
            ),
          ),
      ],
    );
    return IgnorePointer(ignoring: shuqi, child: list);
  }

  Widget _chip(HomePalette palette, int index) {
    final category = categories[index];
    final isSelected = !shuqi && index == selectedIndex;
    return ChoiceChip(
      label: Text(category),
      selected: isSelected,
      onSelected: shuqi ? null : (_) => onSelectCategory(index),
      showCheckmark: false,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      shape: const StadiumBorder(),
      side: shuqi
          ? BorderSide(color: palette.line.withValues(alpha: 0.35))
          : BorderSide.none,
      backgroundColor: palette.soft,
      disabledColor: palette.canvas,
      selectedColor: palette.ink,
      labelPadding: const EdgeInsets.symmetric(horizontal: 8),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
        color: shuqi
            ? palette.ink.withValues(alpha: 0.4)
            : isSelected
            ? palette.canvas
            : palette.ink,
      ),
    );
  }
}
