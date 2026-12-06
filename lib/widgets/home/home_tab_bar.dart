import 'package:material_ui/material_ui.dart';

import 'classic_home_tab_bar.dart';

class HomeCategory {
  final String label;

  const HomeCategory(this.label);
}

const homeCategories = [
  HomeCategory('推荐'),
  HomeCategory('小说'),
  HomeCategory('漫画'),
  HomeCategory('短篇'),
];

/// 四个分类固定在顶部。
class HomeTabBar extends StatelessWidget {
  static const double sidePadding = 16;
  static const double tabSpacing = 22;
  static const double selectedSize = 15;
  static const double unselectedSize = 15;

  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final List<HomeCategory> categories;

  /// The live horizontal swipe progress: -1 is the previous tab, 0 the current
  /// one, 1 the next one. See [ClassicHomeTabBar.progress].
  final double? progress;
  final bool showBottomBorder;

  const HomeTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
    this.categories = homeCategories,
    this.progress,
    this.showBottomBorder = true,
  });

  @override
  Widget build(BuildContext context) {
    return ClassicHomeTabBar(
      selectedIndex: selectedIndex,
      onSelect: onSelect,
      categories: categories,
      progress: progress,
    );
  }
}
