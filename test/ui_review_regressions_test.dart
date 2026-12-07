import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/book_comment.dart';
import 'package:fqapp/models/book_detail.dart';
import 'package:fqapp/models/chapter_ideas.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/pages/reader_page.dart';
import 'package:fqapp/widgets/detail/detail_reviews.dart';
import 'package:fqapp/widgets/reader/reader_paged_view.dart';
import 'package:fqapp/widgets/reader/reader_status_bar.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';
import 'support/reader_settings_nav.dart';

void main() {
  setUp(() {
    setSingleChapterPrefs({});
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
  });

  testWidgets(
    'the final chapter end page stays reachable and opens its comments',
    (tester) async {
      final comments = <String>[];
      await _mountReader(tester, comments: comments);
      final state = tester.state<ReaderPagedViewState>(
        find.byType(ReaderPagedView),
      );
      unawaited(state.turnPage(1));
      await tester.pumpAndSettle();
      expect(find.text('本章完').hitTestable(), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('本章完').hitTestable(), findsOneWidget);
      unawaited(state.turnPage(1));
      await tester.pumpAndSettle();
      expect(find.text('本章完').hitTestable(), findsOneWidget);
      expect(find.text('已是最后一章'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('reader-chapter-comments')));
      await tester.pumpAndSettle();
      expect(comments, ['c1:10000']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'scroll auto turn moves the viewport then advances to the next chapter',
    (tester) async {
      await _mountReader(
        tester,
        scroll: true,
        chapterCount: 2,
        longFirstChapter: true,
      );
      await _startAutoTurn(tester);
      final controller = tester
          .widget<ListView>(find.byKey(const ValueKey('reader-paragraph-list')))
          .controller!;
      expect(controller.offset, 0);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(controller.offset, greaterThan(0));
      expect(
        tester
            .widget<ReaderStatusBar>(find.byType(ReaderStatusBar))
            .chapterIndex,
        0,
      );
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ReaderStatusBar>(find.byType(ReaderStatusBar))
            .chapterIndex,
        1,
      );
    },
  );

  for (final scroll in [false, true]) {
    testWidgets(
      '${scroll ? 'scroll' : 'paged'} auto turn stops at the end of the book',
      (tester) async {
        await _mountReader(tester, scroll: scroll);
        await _startAutoTurn(tester);
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 8));
        await tester.pumpAndSettle();
        expect(find.text('已是最后一章'), findsNothing);
        if (!scroll) expect(find.text('本章完').hitTestable(), findsOneWidget);
        // A stopped timer lets this one tap open the controls. A running timer
        // consumes it merely to stop automatic reading.
        await _tapReaderCenter(tester);
        await tester.pumpAndSettle();
        await _openSettings(tester);
        await openReaderSettingsCategory(tester, 'turn');
        expect(find.byKey(const ValueKey('reader-auto-turn')), findsOneWidget);
        // 行为区块里还有一行「自动翻页」秒数，所以这里允许出现多次。
        expect(find.text('自动翻页'), findsWidgets);
      },
    );
  }

  testWidgets('书评区不再重复汇总评分', (tester) async {
    // 改版后评分只在 hero 出现一次；书评区不再放「轻点评分」卡。
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DetailReviews(
            page: BookCommentPage(totalCount: 1),
            detail: BookDetail(score: '6'),
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('detail_score_card')), findsNothing);
    expect(find.text('6.0'), findsNothing);
  });
}

Future<void> _flush(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 16));
}

Future<void> _mount(
  WidgetTester tester,
  Widget app, {
  bool settle = true,
}) async {
  await tester.binding.setSurfaceSize(const Size(430, 932));
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await _flush(tester);
    await tester.binding.setSurfaceSize(null);
  });
  await tester.pumpWidget(app);
  await _flush(tester);
  if (settle) await tester.pumpAndSettle();
}

Future<void> _mountReader(
  WidgetTester tester, {
  bool scroll = false,
  int chapterCount = 1,
  bool longFirstChapter = false,
  List<String>? comments,
}) async {
  setSingleChapterPrefs({
    'reader_page_mode': scroll ? 'scroll' : 'paged',
    'reader_auto_turn_seconds': 3,
  });
  await _mount(
    tester,
    MaterialApp(
      home: ProviderScope(
        child: ReaderPage(
          bookId: 'review-reader',
          title: '交叉审查回归',
          chapters: [
            Chapter(itemId: 'c1', title: '第一章', volumeName: '正文'),
            if (chapterCount > 1)
              Chapter(itemId: 'c2', title: '第二章', volumeName: '正文'),
          ],
          startIndex: 0,
          readerStore: MemoryReaderStore(),
          chapterCache: MemoryChapterCache(),
          chapterLoader: (chapter) async =>
              longFirstChapter && chapter.itemId == 'c1'
              ? List.generate(
                  60,
                  (i) => '第 $i 段。自动阅读应先移动正文，再切换到下一章节。',
                ).join('\n\n')
              : '这是一章只有一页的短正文。',
          ideasLoader: (_) async => const ChapterIdeas(
            paragraphs: [ParagraphIdeas(paraIndex: 10000, count: 3)],
          ),
          commentResolver: (id, paragraph, cursor) async {
            comments?.add('$id:${paragraph.paraIndex}');
            return const BookCommentPage();
          },
        ),
      ),
    ),
  );
}

Future<void> _tapReaderCenter(WidgetTester tester) async {
  final surface = tester.getRect(
    find.byKey(const ValueKey('reader-page-surface')),
  );
  await tester.tapAt(Offset(surface.center.dx, surface.bottom - 4));
}

Future<void> _startAutoTurn(WidgetTester tester) async {
  await _tapReaderCenter(tester);
  await tester.pumpAndSettle();
  await _openSettings(tester);
  // 自动翻页在「翻页」分类里。
  await openReaderSettingsCategory(tester, 'turn');
  await tester.tap(find.byKey(const ValueKey('reader-auto-turn')));
  await tester.pumpAndSettle();
}

/// 从阅读菜单的「外观」直接打开阅读设置面板。
Future<void> _openSettings(WidgetTester tester) async {
  if (find
      .byKey(const ValueKey('reader-settings-close'))
      .evaluate()
      .isNotEmpty) {
    return;
  }
  await tester.tap(find.byKey(const ValueKey('reader-settings')));
  await tester.pumpAndSettle();
}
