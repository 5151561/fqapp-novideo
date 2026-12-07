import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/ui/core/eink/eink_loading.dart';
import 'package:fqapp/widgets/home/home_media_card.dart';
import 'package:fqapp/widgets/search/classic_search_discovery.dart';
import 'package:fqapp/widgets/search/classic_search_result_row.dart';
import 'package:material_ui/material_ui.dart';

/// Finders for the search page.

/// One category segment ('综合' / '小说' / '漫画').
Finder searchSegment(String label) => find.descendant(
  of: find.byKey(const Key('search-category-tabs')),
  matching: find.text(label),
);

/// The 书旗 half of the source switch (番茄 / 书旗), next to the categories.
Finder get searchShuqiSource => find.byKey(const Key('search-shuqi-source'));

/// The rating filter dropdown on the results toolbar.
Finder get searchScoreFilter => find.byKey(const Key('search-minimum-score'));

/// Picks [label] ('评分不限', '8 分及以上', '9 分及以上') in the rating dropdown.
Future<void> selectSearchScore(WidgetTester tester, String label) async {
  await tester.tap(searchScoreFilter);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

/// The rating threshold the filter currently shows, as a number.
double searchScoreValue(WidgetTester tester) =>
    tester.widget<DropdownButton<double>>(searchScoreFilter).value!;

bool _isGridTile(Widget widget) {
  if (widget is! HomeMediaCard) return false;
  final key = widget.key;
  return key is ValueKey &&
      key.value is (String, String, String) &&
      (key.value as (String, String, String)).$1 == 'search-grid';
}

/// A rendered result, in either list or grid layout.
Finder get searchResultTiles => find.byWidgetPredicate(
  (widget) => widget is ClassicSearchResultRow || _isGridTile(widget),
);

/// Grid tiles only (the cover layout).
Finder get searchGridTiles => find.byWidgetPredicate(_isGridTile);

/// Content kinds of the rendered results, top to bottom.
List<String> searchVisibleKinds(WidgetTester tester) => [
  for (final element in searchResultTiles.evaluate())
    switch (element.widget) {
      final ClassicSearchResultRow row => row.item.kind,
      final HomeMediaCard tile => tile.item.kind,
      _ => throw StateError('unexpected tile'),
    },
];

/// Total results in the collection, including rows not yet built.
int searchResultCount(WidgetTester tester) {
  final grid = find.byType(SliverGrid);
  final delegate = grid.evaluate().isNotEmpty
      ? tester.widget<SliverGrid>(grid).delegate
      : tester.widget<SliverList>(find.byType(SliverList)).delegate;
  return (delegate as SliverChildBuilderDelegate).childCount!;
}

/// End marker of the pagination footer.
const searchEndOfResults = '没有更多了';

/// Continuation button of the pagination footer.
const searchLoadMore = '加载更多';

/// Retry line of the pagination footer for a failed page.
const searchRetry = '加载失败，点击重试';

/// Search-history heading on the discovery screen.
const searchRecentHeading = '搜索历史';

/// The vertical results list (not the segmented tab row).
Finder get searchResultsScrollable => find
    .descendant(
      of: find.byType(CustomScrollView),
      matching: find.byType(Scrollable),
    )
    .first;

/// The empty-query discovery screen (recent searches and hot list).
Finder get searchDiscoveryScreen => find.byType(ClassicSearchDiscoveryView);

/// The first-page loading indicator shown while a category loads.
Finder get searchFirstPageSkeleton => find.byType(EinkLoadingIndicator);
