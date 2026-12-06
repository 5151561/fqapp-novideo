import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fqapp/models/shelf_view_state.dart';
import 'package:fqapp/widgets/wenku/shelf_options_sheet.dart';
import 'package:fqapp/widgets/wenku/wenku_glass.dart';
import 'package:fqapp/widgets/wenku/wenku_theme.dart';

Widget _host(Widget child) => MaterialApp(
  theme: WenkuTheme.create(Brightness.light),
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: SizedBox(width: 360, child: child),
    ),
  ),
);

void main() {
  testWidgets('筛选面板包含阅读状态、来源与排序', (tester) async {
    final sorts = <ShelfSort>[];
    await tester.pumpWidget(
      _host(
        ShelfFilterOptions(
          sort: ShelfSort.recentRead,
          reading: ShelfReadingFilter.all,
          source: ShelfSourceFilter.all,
          onSort: sorts.add,
          onReading: (_) {},
          onSource: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('阅读状态'), findsOneWidget);
    expect(find.text('书籍来源'), findsOneWidget);
    expect(find.text('排列顺序'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('shelf-filter-sort-title')));
    expect(sorts.single, ShelfSort.title);
  });

  testWidgets('缓存扫描未完成时来源里的已缓存不可选', (tester) async {
    await tester.pumpWidget(
      _host(
        ShelfFilterOptions(
          sort: ShelfSort.recentRead,
          reading: ShelfReadingFilter.all,
          source: ShelfSourceFilter.all,
          onSort: (_) {},
          onReading: (_) {},
          onSource: (_) {},
          cachedAvailable: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final cached = tester.widget<GlassTextButton>(
      find.byKey(const ValueKey('shelf-filter-source-cached')),
    );
    expect(cached.onPressed, isNull);
  });
}
