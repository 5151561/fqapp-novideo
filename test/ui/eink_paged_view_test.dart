import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/services/ai_reading/ai_controller.dart';
import 'package:fqapp/services/book_open_preferences.dart';
import 'package:fqapp/services/cached_library.dart';
import 'package:fqapp/services/classic_shelf_layout.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/reader_preferences.dart';
import 'package:fqapp/services/shelf_group_store.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:fqapp/services/shelf_view_store.dart';
import 'package:fqapp/ui/core/eink/eink_ui.dart';
import 'package:fqapp/ui/core/theme/app_style_tokens.dart';
import 'package:fqapp/ui/features/shelf/shelf.dart';
import 'package:fqapp/widgets/reader/reader_directory_sheet.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fakes.dart';
import '../support/shelf_test_overrides.dart';

BoxDecoration _buttonDecoration(WidgetTester tester, Finder buttonFinder) {
  final container = tester.widget<Container>(
    find.descendant(of: buttonFinder, matching: find.byType(Container)).first,
  );
  return container.decoration! as BoxDecoration;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EinkPagerBar', () {
    testWidgets(
      'renders pure B&W bar with 1.0dp black top border, 48dp+ targets, hollow disabled buttons, and trailing action',
      (tester) async {
        var nextTaps = 0;
        var extraTaps = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: EinkPagerBar(
                  currentPage: 1,
                  totalPages: 4,
                  onPrevious: () {},
                  onNext: () => nextTaps++,
                  trailing: TextButton(
                    key: const ValueKey('pager-extra-refresh'),
                    onPressed: () => extraTaps++,
                    child: const Text('全刷'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final barContainer = tester.widget<Container>(
          find
              .descendant(
                of: find.byType(EinkPagerBar),
                matching: find.byType(Container),
              )
              .first,
        );
        final barDeco = barContainer.decoration! as BoxDecoration;
        expect(barDeco.color, Colors.white);
        expect(
          barDeco.border,
          const Border(top: BorderSide(color: Colors.black, width: 1.0)),
        );

        final prevFinder = find.byKey(const ValueKey('eink-pager-prev'));
        final nextFinder = find.byKey(const ValueKey('eink-pager-next'));
        expect(find.text('第 1 / 4 页'), findsOneWidget);
        expect(find.text('上一页'), findsOneWidget);
        expect(find.text('下一页'), findsOneWidget);
        expect(find.text('全刷'), findsOneWidget);

        // 48dp+ tap targets for both buttons.
        expect(tester.getSize(prevFinder).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(nextFinder).height, greaterThanOrEqualTo(48));

        // Page 1: previous is disabled hollow white w/ 1.0dp black border;
        // next is enabled solid black w/ 1.0dp black border.
        final prevDeco = _buttonDecoration(tester, prevFinder);
        expect(prevDeco.color, Colors.white);
        expect(prevDeco.border, Border.all(color: Colors.black, width: 1.0));

        final nextDeco = _buttonDecoration(tester, nextFinder);
        expect(nextDeco.color, Colors.black);
        expect(nextDeco.border, Border.all(color: Colors.black, width: 1.0));

        await tester.tap(nextFinder);
        await tester.tap(find.byKey(const ValueKey('pager-extra-refresh')));
        await tester.pump();

        expect(nextTaps, 1);
        expect(extraTaps, 1);
      },
    );
  });

  group('EinkPagedListView', () {
    testWidgets(
      'slices items by pageSize, enforces boundaries, and swaps instantaneously',
      (tester) async {
        final items = List<String>.generate(7, (i) => '条目 ${i + 1}');
        final visited = <int>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: 400,
                child: EinkPagedListView<String>(
                  items: items,
                  pageSize: 3,
                  onPageChanged: visited.add,
                  itemBuilder: (context, item, index) =>
                      ListTile(key: ValueKey('item-$index'), title: Text(item)),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Page 1 of 3: items 1..3.
        expect(find.text('条目 1'), findsOneWidget);
        expect(find.text('条目 3'), findsOneWidget);
        expect(find.text('条目 4'), findsNothing);
        expect(find.text('第 1 / 3 页'), findsOneWidget);

        final prevFinder = find.byKey(const ValueKey('eink-pager-prev'));
        final nextFinder = find.byKey(const ValueKey('eink-pager-next'));

        // At page 1: prev is hollow disabled, tapping it does nothing.
        expect(_buttonDecoration(tester, prevFinder).color, Colors.white);
        expect(_buttonDecoration(tester, nextFinder).color, Colors.black);
        await tester.tap(prevFinder);
        await tester.pump();
        expect(find.text('第 1 / 3 页'), findsOneWidget);
        expect(visited, isEmpty);

        // Tap next -> single pump swaps immediately to page 2 (items 4..6).
        await tester.tap(nextFinder);
        await tester.pump();
        expect(find.text('条目 3'), findsNothing);
        expect(find.text('条目 4'), findsOneWidget);
        expect(find.text('条目 6'), findsOneWidget);
        expect(find.text('第 2 / 3 页'), findsOneWidget);
        expect(_buttonDecoration(tester, prevFinder).color, Colors.black);
        expect(_buttonDecoration(tester, nextFinder).color, Colors.black);

        // Tap next -> page 3 (item 7 only), next becomes hollow disabled.
        await tester.tap(nextFinder);
        await tester.pump();
        expect(find.text('条目 7'), findsOneWidget);
        expect(find.text('条目 6'), findsNothing);
        expect(find.text('第 3 / 3 页'), findsOneWidget);
        expect(_buttonDecoration(tester, nextFinder).color, Colors.white);

        // Tapping next at last page is a no-op.
        await tester.tap(nextFinder);
        await tester.pump();
        expect(find.text('第 3 / 3 页'), findsOneWidget);

        // Tap prev -> back to page 2.
        await tester.tap(prevFinder);
        await tester.pump();
        expect(find.text('第 2 / 3 页'), findsOneWidget);
        expect(find.text('条目 4'), findsOneWidget);
        expect(visited, [1, 2, 1]);
      },
    );

    testWidgets(
      'computes pageSize from LayoutBuilder height / itemExtent and hides bar for single page',
      (tester) async {
        // 5 items * 60dp = 300dp <= 400dp -> 1 page -> bar hidden.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: 400,
                child: EinkPagedListView<int>(
                  items: List<int>.generate(5, (i) => i),
                  itemExtent: 60,
                  itemBuilder: (_, item, _) => Text('行 $item'),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(EinkPagerBar), findsNothing);
        expect(find.text('行 0'), findsOneWidget);
        expect(find.text('行 4'), findsOneWidget);

        // 10 items * 60dp = 600dp > 400dp -> bar shown.
        // Available with ~57dp bar = 343dp -> floor(343 / 60) = 5 items/page -> 2 pages.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: 400,
                child: EinkPagedListView<int>(
                  items: List<int>.generate(10, (i) => i),
                  itemExtent: 60,
                  itemBuilder: (_, item, _) => Text('行 $item'),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(EinkPagerBar), findsOneWidget);
        expect(find.text('第 1 / 2 页'), findsOneWidget);
        expect(find.text('行 0'), findsOneWidget);
        expect(find.text('行 4'), findsOneWidget);
        expect(find.text('行 5'), findsNothing);

        await tester.tap(find.byKey(const ValueKey('eink-pager-next')));
        await tester.pump();
        expect(find.text('第 2 / 2 页'), findsOneWidget);
        expect(find.text('行 5'), findsOneWidget);
        expect(find.text('行 9'), findsOneWidget);
      },
    );
  });

  group('EinkPagedGridView', () {
    testWidgets(
      'slices grid pages, hides bar on single page, and computes rows from LayoutBuilder',
      (tester) async {
        // 6 items, 3 columns, pageSize 6 -> 1 page -> bar hidden.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 360,
                height: 400,
                child: EinkPagedGridView<int>(
                  items: List<int>.generate(6, (i) => i),
                  crossAxisCount: 3,
                  pageSize: 6,
                  itemBuilder: (_, item, _) => Text('格 $item'),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(EinkPagerBar), findsNothing);
        expect(find.text('格 0'), findsOneWidget);
        expect(find.text('格 5'), findsOneWidget);

        // 14 items with mainAxisExtent 120 in 360x400:
        // With bar (~57dp), height ~343dp -> 2 rows * 3 cols = 6 items/page -> 3 pages.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 360,
                height: 400,
                child: EinkPagedGridView<int>(
                  items: List<int>.generate(14, (i) => i),
                  crossAxisCount: 3,
                  mainAxisExtent: 120,
                  mainAxisSpacing: 12,
                  itemBuilder: (_, item, _) => Text('格 $item'),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(EinkPagerBar), findsOneWidget);
        expect(find.text('第 1 / 3 页'), findsOneWidget);
        expect(find.text('格 0'), findsOneWidget);
        expect(find.text('格 5'), findsOneWidget);
        expect(find.text('格 6'), findsNothing);

        await tester.tap(find.byKey(const ValueKey('eink-pager-next')));
        await tester.pump();
        expect(find.text('第 2 / 3 页'), findsOneWidget);
        expect(find.text('格 6'), findsOneWidget);
        expect(find.text('格 11'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('eink-pager-next')));
        await tester.pump();
        expect(find.text('第 3 / 3 页'), findsOneWidget);
        expect(find.text('格 12'), findsOneWidget);
        expect(find.text('格 13'), findsOneWidget);
        expect(
          _buttonDecoration(
            tester,
            find.byKey(const ValueKey('eink-pager-next')),
          ).color,
          Colors.white,
        );
      },
    );
  });

  group('EinkStepScrollPager', () {
    testWidgets('hides bar when content fits without overflow', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 400,
              child: EinkStepScrollPager(
                controller: controller,
                child: ListView.builder(
                  controller: controller,
                  itemExtent: 50,
                  itemCount: 4,
                  itemBuilder: (_, i) => Text('短列表 $i'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(controller.position.maxScrollExtent, 0);
      expect(find.byType(EinkPagerBar), findsNothing);
    });

    testWidgets(
      'jumps discretely by viewportDimension * stepFraction with zero animation and clamps boundaries',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);

        // 30 items * 60dp = 1800dp inside 500dp viewport.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: 500,
                child: EinkStepScrollPager(
                  controller: controller,
                  stepFraction: 0.85,
                  child: ListView.builder(
                    controller: controller,
                    itemExtent: 60,
                    itemCount: 30,
                    itemBuilder: (_, i) => Text('长列表 $i'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byType(EinkPagerBar), findsOneWidget);
        final viewport = controller.position.viewportDimension;
        final maxExtent = controller.position.maxScrollExtent;
        final expectedStep = viewport * 0.85;
        final expectedTotal = (maxExtent / expectedStep).ceil() + 1;

        expect(find.text('第 1 / $expectedTotal 页'), findsOneWidget);
        expect(controller.offset, 0.0);

        final prevFinder = find.byKey(const ValueKey('eink-pager-prev'));
        final nextFinder = find.byKey(const ValueKey('eink-pager-next'));

        // Page 1: prev disabled hollow, next enabled solid black.
        expect(_buttonDecoration(tester, prevFinder).color, Colors.white);
        expect(_buttonDecoration(tester, nextFinder).color, Colors.black);

        // Tap next: jumps in a single frame with zero animation frames!
        await tester.tap(nextFinder);
        await tester.pump();
        expect(controller.offset, closeTo(expectedStep, 0.5));
        expect(find.text('第 2 / $expectedTotal 页'), findsOneWidget);
        // Zero animation frames: scroll position settles immediately and
        // pumpAndSettle completes in a single idle frame.
        expect(controller.position.isScrollingNotifier.value, isFalse);
        expect(await tester.pumpAndSettle(), 1);

        // Step all the way to the end; clamps cleanly to maxScrollExtent.
        for (var i = 2; i < expectedTotal; i++) {
          await tester.tap(nextFinder);
          await tester.pump();
        }
        expect(controller.offset, closeTo(maxExtent, 0.5));
        expect(
          find.text('第 $expectedTotal / $expectedTotal 页'),
          findsOneWidget,
        );
        expect(_buttonDecoration(tester, nextFinder).color, Colors.white);

        // Step back once from bottom.
        await tester.tap(prevFinder);
        await tester.pump();
        expect(controller.offset, closeTo(maxExtent - expectedStep, 0.5));
        expect(
          find.text('第 ${expectedTotal - 1} / $expectedTotal 页'),
          findsOneWidget,
        );

        // Programmatic jumpTo(0) syncs back to page 1.
        controller.jumpTo(0);
        await tester.pump();
        expect(find.text('第 1 / $expectedTotal 页'), findsOneWidget);
        expect(_buttonDecoration(tester, prevFinder).color, Colors.white);
      },
    );
  });

  group('ReaderDirectorySheet discrete paging', () {
    testWidgets(
      'hides pager for short directory and renders crisp prev/next jumps for overflowing chapters',
      (tester) async {
        // Short directory (3 chapters) -> no pager bar.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: 600,
                child: ReaderDirectorySheet(
                  embedded: true,
                  preset: ReaderThemePreset.eink,
                  chapters: [
                    for (var i = 0; i < 3; i++)
                      Chapter(
                        itemId: 's$i',
                        title: '短章 ${i + 1}',
                        volumeName: '',
                      ),
                  ],
                  currentIndex: 0,
                  cachedIds: const {},
                  bookId: 'short-book',
                  aiStatuses: const [],
                  aiController: AiReadingController.instance,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(EinkPagerBar), findsNothing);

        // Long directory (80 chapters) -> pager bar appears and jumps cleanly.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: 600,
                child: ReaderDirectorySheet(
                  embedded: true,
                  preset: ReaderThemePreset.eink,
                  chapters: [
                    for (var i = 0; i < 80; i++)
                      Chapter(
                        itemId: 'c$i',
                        title: '第 ${i + 1} 章',
                        volumeName: '',
                      ),
                  ],
                  currentIndex: 0,
                  cachedIds: const {},
                  bookId: 'long-book',
                  aiStatuses: const [],
                  aiController: AiReadingController.instance,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byType(EinkPagerBar), findsOneWidget);
        expect(find.text('上一页'), findsOneWidget);
        expect(find.text('下一页'), findsOneWidget);

        ScrollPosition dirPosition() => tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byKey(const ValueKey('reader-directory-scroll')),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position;

        expect(dirPosition().pixels, closeTo(0, 1.0));
        final viewport = dirPosition().viewportDimension;

        await tester.tap(find.byKey(const ValueKey('eink-pager-next')));
        await tester.pump();
        expect(dirPosition().pixels, closeTo(viewport * 0.85, 1.0));

        await tester.tap(find.byKey(const ValueKey('eink-pager-prev')));
        await tester.pump();
        expect(dirPosition().pixels, closeTo(0, 1.0));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Bookshelf E-Ink pager & explicit refresh button', () {
    late Directory directory;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      ShelfViewStore.instance.resetForTest();
      ClassicShelfLayout.instance.resetForTest();
      BookOpenPreferences.instance.resetForTest();
      directory = await Directory.systemTemp.createTemp('fqapp-eink-shelf-');
      Hive.init(directory.path);
      await LibraryStore.instance.init();
      await ShelfStore.instance.init();
      await ShelfGroupStore.instance.init();
    });

    tearDown(() async {
      await ClassicShelfLayout.instance.whenIdle();
      await ShelfViewStore.instance.whenIdle();
      await ShelfGroupStore.instance.whenIdle();
      await Hive.close();
      await directory.delete(recursive: true);
      ClassicShelfLayout.instance.resetForTest();
      ShelfViewStore.instance.resetForTest();
    });

    testWidgets(
      'shows discrete EinkPagerBar when shelf overflows and exposes explicit refresh button',
      (tester) async {
        const size = Size(400, 700);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));

        await tester.runAsync(() async {
          for (var i = 0; i < 15; i++) {
            await ShelfStore.instance.add(
              MediaItem(
                id: 'book-$i',
                title: '墨水书 $i',
                cover: '',
                author: '作者 $i',
                badge: '',
                ep: '20',
                kind: 'book',
              ),
            );
          }
        });

        var refreshProbes = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(extensions: const [AppStyleTokens()]),
            home: ProviderScope(
              overrides: shelfTestOverrides(
                cacheStore: MemoryChapterCache(),
                cachedLibrary: _EmptyCachedLibrary(),
                updateCheckInterval: const Duration(hours: 1),
                chapterCountLoader: (_) async => 20,
                connectivity: () async {
                  refreshProbes++;
                  return (online: false, metered: false);
                },
              ),
              child: const LibraryPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Explicit refresh button in LibraryClassicChrome triggers forced check.
        final refreshButton = find.byKey(const Key('library-refresh-button'));
        expect(refreshButton, findsOneWidget);
        expect(find.byTooltip('刷新书架'), findsOneWidget);
        final beforeRefresh = refreshProbes;
        await tester.tap(refreshButton);
        await tester.pumpAndSettle();
        expect(refreshProbes, greaterThan(beforeRefresh));

        // Shelf overflows 700dp height -> EinkPagerBar is shown and jumps cleanly.
        expect(find.byType(EinkPagerBar), findsOneWidget);
        final scrollable = tester.state<ScrollableState>(
          find
              .descendant(
                of: find.byType(GridView).first,
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(scrollable.position.pixels, 0);

        await tester.tap(find.byKey(const ValueKey('eink-pager-next')));
        await tester.pump();
        expect(scrollable.position.pixels, greaterThan(0));

        await tester.tap(find.byKey(const ValueKey('eink-pager-prev')));
        await tester.pump();
        expect(scrollable.position.pixels, 0);
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _EmptyCachedLibrary extends CachedLibrary {
  final _changes = ValueNotifier<int>(0);

  @override
  Listenable get changes => _changes;

  @override
  Future<CachedLibrarySnapshot> load() async => const CachedLibrarySnapshot([]);
}
