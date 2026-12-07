import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/app/routes.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/pages/mine_page.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/widgets/home/home_sheet.dart';
import 'package:fqapp/widgets/home/home_shelf.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/routed_app.dart';

void main() {
  late Directory directory;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('fqapp-mine-page-');
    Hive.init(directory.path);
    await LibraryStore.instance.init();
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<void> readFor(
    WidgetTester tester,
    String id,
    String kind, {
    double seconds = 60,
  }) => tester.runAsync(
    () => LibraryStore.instance.accumulateReadTime(id, kind, seconds),
  );

  testWidgets('the profile card and colored shortcut tiles are gone', (
    tester,
  ) async {
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpWidget(
      const MaterialApp(home: ProviderScope(child: MinePage())),
    );
    await tester.pumpAndSettle();
    expect(find.text('书友'), findsNothing);
    expect(find.text('沉浸阅读，记录每一个好故事'), findsNothing);
    expect(find.text('每日记录'), findsNothing);
    expect(find.text('最近封面'), findsNothing);
    await tester.scrollUntilVisible(find.text('关于'), 200);
    for (final label in ['离线缓存', '备份与导入', '关于']) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('offline cache opens the novel cache without a chooser', (
    tester,
  ) async {
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpWidget(const RoutedTestApp(home: MinePage()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('离线缓存'), 200);
    await tester.ensureVisible(find.text('离线缓存'));
    await tester.pumpAndSettle();
    final router = GoRouter.of(tester.element(find.byType(MinePage)));
    await tester.tap(find.text('离线缓存'));
    await tester.idle();
    // 短剧缓存已移除：入口不再弹二选一，直接进小说缓存页。
    expect(find.text('短剧离线缓存'), findsNothing);
    final top = router.routerDelegate.currentConfiguration.matches.last;
    expect(
      (top as ImperativeRouteMatch).matches.uri.path,
      AppRoutes.cachedBooks,
    );
  });

  testWidgets('mine list leaves room for the floating navigation bar', (
    tester,
  ) async {
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpWidget(
      const MaterialApp(home: ProviderScope(child: MinePage())),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(MinePage));
    final list = tester.widget<ListView>(find.byType(ListView).first);
    expect(
      (list.padding! as EdgeInsets).bottom,
      homeBottomClearance(context),
      reason: '底部留白跟随悬浮导航栏高度与系统手势条，而不是写死 88',
    );
  });

  testWidgets('tapping a heatmap day shows its minutes', (tester) async {
    await readFor(tester, 'today-book', 'book');
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpWidget(
      const MaterialApp(home: ProviderScope(child: MinePage())),
    );
    await tester.pumpAndSettle();
    await _scrollToCalendar(tester);
    final readout = find.byKey(const ValueKey('reading-heatmap-day'));
    expect(tester.widget<Text>(readout).data, '今天 · 1分钟');
    // Column 0 is fifteen weeks back, so its Monday is never today.
    await tester.tap(find.byKey(const ValueKey('reading-heatmap-cell-0')));
    await tester.pump();
    expect(tester.widget<Text>(readout).data, endsWith(' · 未阅读'));
    expect(find.text('今天 · 1分钟'), findsNothing);
  });

  testWidgets('e-ink empty days stay lighter than days with reading', (
    tester,
  ) async {
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpWidget(
      const MaterialApp(home: ProviderScope(child: MinePage())),
    );
    await tester.pumpAndSettle();
    await _scrollToCalendar(tester);
    final empty = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byKey(const ValueKey('reading-heatmap-cell-0')),
        matching: find.byType(DecoratedBox),
      ),
    );
    final decoration = empty.decoration as BoxDecoration;
    expect(decoration.color, Colors.transparent);
    expect(decoration.border, isNotNull, reason: 'empty days are outlined');
  });

  for (final media in const {'manga': '漫画'}.entries) {
    testWidgets('retained ${media.key} time reopens the original content ID', (
      tester,
    ) async {
      await readFor(tester, '${media.key}:shared', media.key);
      final target = await _openRankedTitle(tester, '${media.value} shared');
      expect(target.id, 'shared');
      expect(target.kind, media.key);
    });
  }

  testWidgets('read-time-only entries reopen with the recorded kind', (
    tester,
  ) async {
    await readFor(tester, 'orphan-manga', 'manga');
    final target = await _openRankedTitle(tester, 'orphan-manga');
    expect(target.id, 'orphan-manga');
    expect(target.kind, 'manga');
  });

  testWidgets('全部 lists every ranked book and opens the tapped one', (
    tester,
  ) async {
    // Distinct durations keep the order deterministic: book6 ranks last.
    for (var i = 0; i < 7; i++) {
      await readFor(tester, 'manga:book$i', 'manga', seconds: (7 - i) * 60.0);
    }
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpWidget(const RoutedTestApp(home: MinePage()));
    await tester.pumpAndSettle();
    final showAll = find.text('全部');
    await tester.scrollUntilVisible(showAll, 200, scrollable: _mineScrollable);
    expect(find.text('漫画 book6'), findsNothing, reason: 'preview stops at 5');
    await tester.ensureVisible(showAll);
    await tester.pumpAndSettle();
    await tester.tap(showAll);
    await tester.pumpAndSettle();
    expect(find.text('全部 7 本'), findsOneWidget);
    expect(find.byType(HomeSheetFrame), findsOneWidget);
    expect(find.byTooltip('关闭'), findsOneWidget);
    final sheet = find.byType(BottomSheet);
    final last = find.descendant(of: sheet, matching: find.text('漫画 book6'));
    await tester.scrollUntilVisible(
      last,
      200,
      scrollable: find
          .descendant(of: sheet, matching: find.byType(Scrollable))
          .first,
    );
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    await tester.tap(last);
    final target = await _pushedDetail(tester);
    expect(target.id, 'book6');
    expect(target.kind, 'manga');
  });
}

/// The page's own list (statistics sit inline on the classic 我的 page).
Finder get _mineScrollable => find.byType(Scrollable).first;

/// 阅读热力图 sits below 今日阅读, so a phone viewport may need a scroll first.
Future<void> _scrollToCalendar(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('reading-heatmap-cell-0')),
    220,
    scrollable: _mineScrollable,
  );
}

/// The book identity the last tap asked go_router to push to `/book/:bookId`.
///
/// `openBookDetail` waits for the detail preferences before pushing, so the
/// request lands a few microtask turns after the tap; the page itself is not
/// built (it would start real network loads).
Future<MediaItem> _pushedDetail(WidgetTester tester) async {
  for (
    var i = 0;
    i < 20 && !topRoutedUri(tester).path.startsWith('${AppRoutes.detail}/');
    i++
  ) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.idle();
  }
  final uri = topRoutedUri(tester);
  expect(uri.path, startsWith('${AppRoutes.detail}/'));
  return topRoutedExtra(tester)! as MediaItem;
}

/// Taps a 读得最多 row and returns the book item pushed to the detail route.
Future<MediaItem> _openRankedTitle(WidgetTester tester, String title) async {
  addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
  await tester.pumpWidget(const RoutedTestApp(home: MinePage()));
  await tester.pumpAndSettle();
  final row = find.text(title);
  await tester.scrollUntilVisible(row, 200, scrollable: _mineScrollable);
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  return _pushedDetail(tester);
}
