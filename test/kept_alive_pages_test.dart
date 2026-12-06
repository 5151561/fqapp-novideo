import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/pages/library_page.dart';
import 'package:fqapp/pages/reading_statistics_page.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/shelf_view_store.dart';

void main() {
  late Directory directory;
  final store = LibraryStore.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ShelfViewStore.instance.resetForTest();
    directory = await Directory.systemTemp.createTemp('fqapp-visible-pages-');
    Hive.init(directory.path);
    await store.init();
  });

  tearDown(() async {
    debugOnRebuildDirtyWidget = null;
    await Hive.close();
    await directory.delete(recursive: true);
  });

  testWidgets('an opaque route defers a pending statistics refresh until pop', (
    tester,
  ) async {
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const ReadingStatisticsPage()),
    );
    await tester.pumpAndSettle();
    await _saveProgress(tester, 0);
    unawaited(
      navigator.currentState!.push<void>(
        PageRouteBuilder(
          pageBuilder: (context, animation, secondaryAnimation) =>
              const Scaffold(body: Text('播放页面')),
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final builds = _recordBuilds();
    await tester.pump(const Duration(milliseconds: 300));
    await _saveProgress(tester, 1);
    await tester.pump(const Duration(milliseconds: 300));
    debugOnRebuildDirtyWidget = null;
    expect(builds, isEmpty);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('2分钟'), findsWidgets);
    await _showRankedBook(tester, '最新记录 1');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Future<void> _showRankedBook(WidgetTester tester, String title) async {
  await tester.scrollUntilVisible(
    find.text(title),
    200,
    scrollable: find
        .descendant(
          of: find.byType(ReadingStatisticsPage),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  expect(find.text(title), findsWidgets);
}

Future<void> _saveProgress(WidgetTester tester, int update) async {
  await tester.runAsync(() async {
    await LibraryStore.instance.addHistory({
      'id': 'visible-book',
      'bookId': 'visible-book',
      'kind': 'book',
      'title': '最新记录 $update',
      'episode': update,
      'progress': (update + 1) / 100,
      'time': DateTime.now().millisecondsSinceEpoch,
    });
    await LibraryStore.instance.accumulateReadTime('visible-book', 'book', 60);
  });
}

Map<String, int> _recordBuilds() {
  final builds = <String, int>{};
  debugOnRebuildDirtyWidget = (element, builtOnce) {
    if (element.widget is LibraryPage ||
        element.widget is ReadingStatisticsPage) {
      final name = element.widget.runtimeType.toString();
      builds.update(name, (count) => count + 1, ifAbsent: () => 1);
    }
  };
  return builds;
}
