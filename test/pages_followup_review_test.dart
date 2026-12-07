import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/models/search_discovery.dart';
import 'package:fqapp/pages/reader_page.dart';
import 'package:fqapp/pages/search_page.dart';
import 'package:fqapp/services/search_history_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
  });

  testWidgets('new draft rejects a response before the next debounce fires', (
    tester,
  ) async {
    final first = Completer<List<SearchSuggestion>>();
    final calls = <String>[];
    await _mountSearch(tester, (query) {
      calls.add(query);
      return query == '修仙'
          ? first.future
          : Future.value(const [SearchSuggestion(text: '都市新建议')]);
    });
    await tester.enterText(find.byType(TextField), '修仙');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.enterText(find.byType(TextField), '都市');
    first.complete(const [SearchSuggestion(text: '修仙旧建议')]);
    await tester.pump();
    expect(calls, ['修仙']);
    expect(find.text('修仙旧建议'), findsNothing);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    expect(find.text('都市新建议'), findsOneWidget);
  });

  testWidgets(
    'editing the draft immediately clears already displayed suggestions',
    (tester) async {
      await _mountSearch(
        tester,
        (_) async => const [SearchSuggestion(text: '修仙旧建议')],
      );
      await tester.enterText(find.byType(TextField), '修仙');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(find.text('修仙旧建议'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '都市');
      await tester.pump();
      expect(find.text('修仙旧建议'), findsNothing);
    },
  );

  testWidgets('executing a query cancels its pending suggestion request', (
    tester,
  ) async {
    final calls = <String>[];
    await _mountSearch(tester, (query) async {
      calls.add(query);
      return const [];
    });
    await tester.enterText(find.byType(TextField), '修仙');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, isEmpty);
  });

  testWidgets('reader directory stays above the keyboard while searching', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpWidget(
      MaterialApp(
        home: ProviderScope(child: ReaderPage(
          bookId: 'directory',
          title: '目录测试',
          chapters: [
            for (var i = 0; i < 30; i++)
              Chapter(itemId: '$i', title: '第 $i 章', volumeName: ''),
          ],
          startIndex: 0,
          readerStore: MemoryReaderStore(),
          chapterCache: MemoryChapterCache(),
          chapterLoader: (_) async => '用于核查软键盘遮挡的正文。',
        )),
      ),
    );
    await _flush(tester);
    await tester.tap(find.byKey(const ValueKey('reader-page-surface')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('目录'));
    await tester.pumpAndSettle();
    // 目录搜索默认收起（与上游一致），展开后才挂载输入框。
    expect(find.byType(TextField), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey('reader-catalogue-search-toggle')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-chapter-search')), findsOneWidget);
    await tester.tap(find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    final list = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byKey(const ValueKey('reader-directory-scroll')),
    );
    expect(list, findsOneWidget);
    expect(tester.getRect(list).bottom, lessThanOrEqualTo(500));
    expect(tester.takeException(), isNull);
  });
}

Future<void> _mountSearch(
  WidgetTester tester,
  SearchSuggestLoader suggest,
) async {
  addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
  await tester.pumpWidget(
    MaterialApp(
      home: ProviderScope(child: SearchPage(
        historyStore: _MemorySearchHistory(),
        searchLoader: (_, {required tabType, required offset}) async => [],
        suggestLoader: suggest,
      )),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _flush(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

class _MemorySearchHistory implements SearchHistoryRepository {
  @override
  Future<List<String>> load() async => [];

  @override
  Future<List<String>> add(String query) async => [query];

  @override
  Future<List<String>> remove(String query) async => [];

  @override
  Future<void> clear() async {}
}
