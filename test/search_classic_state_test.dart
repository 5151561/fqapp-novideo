import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/pages/search_page.dart';
import 'package:fqapp/services/book_open_preferences.dart';
import 'package:fqapp/widgets/home/home_media_card.dart';
import 'package:fqapp/widgets/search/classic_search_result_row.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app_ui_host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    BookOpenPreferences.instance.resetForTest();
  });

  testWidgets('list/grid toggle keeps the work and its row position', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AppUiHost(
        home: ProviderScope(child: SearchPage(
          initialQuery: '视图锚点',
          searchLoader: (query, {required int tabType, required int offset}) {
            return Future.value([
              SearchTab(
                title: '综合',
                items: [for (var i = 0; i < 80; i++) _item(i)],
                hasMore: false,
              ),
            ]);
          },
        )),
      ),
    );
    await tester.pumpAndSettle();
    final scroll = _scroll(tester);
    scroll.jumpTo(120);
    await tester.pumpAndSettle();
    final anchor = _topVisibleClassicRow(tester);
    final before = scroll.offset;
    expect(anchor, isNotNull);
    final toggle = tester
        .widget<IconButton>(
          find.byKey(const Key('search-layout-toggle'), skipOffstage: false),
        )
        .onPressed!;

    toggle();
    await tester.pumpAndSettle();
    expect(find.byType(HomeMediaCard), findsWidgets);
    expect(find.text(anchor!), findsOneWidget);
    expect(_isOnScreen(tester, anchor), isTrue);
    expect(scroll.offset, greaterThan(0));

    toggle();
    await tester.pumpAndSettle();
    expect(find.byType(ClassicSearchResultRow), findsWidgets);
    expect(find.text(anchor), findsOneWidget);
    expect(_isOnScreen(tester, anchor), isTrue);
    expect(scroll.offset, greaterThan(80));
    expect((scroll.offset - before).abs(), lessThan(160));
  });

  testWidgets('a new empty search still focuses once', (tester) async {
    await tester.pumpWidget(
      AppUiHost(
        home: ProviderScope(child: SearchPage(
          searchLoader: (query, {required int tabType, required int offset}) {
            return Future.value([]);
          },
        )),
      ),
    );
    await tester.pumpAndSettle();
    final editable = tester.state<EditableTextState>(find.byType(EditableText));
    expect(editable.widget.focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.hasAnyClients, isTrue);
  });
}

ScrollController _scroll(WidgetTester tester) => tester
    .widget<CustomScrollView>(find.byType(CustomScrollView).first)
    .controller!;

String? _topVisibleClassicRow(WidgetTester tester) {
  final viewport = tester.getRect(find.byType(CustomScrollView).first);
  String? best;
  var bestTop = double.infinity;
  for (final element in find.byType(ClassicSearchResultRow).evaluate()) {
    final object = element.renderObject;
    if (object is! RenderBox || !object.hasSize) continue;
    final top = object.localToGlobal(Offset.zero).dy;
    final bottom = top + object.size.height;
    if (bottom <= viewport.top || top >= viewport.bottom) continue;
    if (top < bestTop) {
      bestTop = top;
      best = (element.widget as ClassicSearchResultRow).item.title;
    }
  }
  return best;
}

bool _isOnScreen(WidgetTester tester, String text) {
  final finder = find.text(text);
  if (finder.evaluate().isEmpty) return false;
  final rect = tester.getRect(finder.first);
  final size = tester.binding.renderViews.first.size;
  return rect.bottom > 0 && rect.top < size.height;
}

MediaItem _item(int index, {String? title, double? score}) => MediaItem(
  id: '$index',
  title: title ?? '作品 $index',
  cover: '',
  author: '作者$index',
  badge: '',
  ep: '',
  kind: 'book',
  score: score,
);
