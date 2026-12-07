import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/pages/reader_page.dart';
import 'package:fqapp/services/chapter_cache_store.dart';
import 'package:fqapp/services/chapter_text_formatter.dart';
import 'package:fqapp/ui/features/book_detail/book_detail.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/book_detail_fakes.dart';
import 'support/fakes.dart';
import 'support/routed_app.dart';

void main() {
  testWidgets('a long directory error can be scrolled to retry', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 560));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var attempts = 0;
    await tester.pumpWidget(
      RoutedTestApp(
        overrides: bookDetailOverrides(
          // 目录失败时会去查本地整本缓存；注入空缓存，让这条路径不碰真实存储。
          chapterCache: MemoryChapterCache(),
          detailLoader: (id, {String tab = '小说'}) async => {},
          directoryLoader: (id, {String tab = '小说'}) async {
            if (++attempts == 1) {
              throw StateError(List.filled(60, '目录请求失败，连接中断。').join('\n'));
            }
            return [_chapters];
          },
        ),
        home: BookDetailPage(bookId: _book.id, initialItem: _book),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('重试').hitTestable(), findsOneWidget);
    await tester.ensureVisible(find.text('重试'));
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('第一章'), findsOneWidget);
    expect(attempts, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selecting a chapter supersedes a pending continue action', (
    tester,
  ) async {
    final store = _PendingHistory();
    await tester.pumpWidget(
      RoutedTestApp(
        overrides: bookDetailOverrides(
          readerStore: store,
          detailLoader: (id, {String tab = '小说'}) async => {},
          directoryLoader: (id, {String tab = '小说'}) async => [_chapters],
        ),
        home: BookDetailPage(bookId: _book.id, initialItem: _book),
      ),
    );
    await tester.pumpAndSettle();
    await _revealSecondChapter(tester);
    await tester.tap(find.byKey(const Key('detail_read_button')));
    await tester.tap(find.text('第二章'));
    expect(_stackDepth(tester), 2);
    store.pending.complete({'chapterId': 'first', 'episode': 0});
    await tester.idle();
    expect(_stackDepth(tester), 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a failed directory stays retryable when metadata succeeds', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      RoutedTestApp(
        overrides: bookDetailOverrides(
          // 目录失败时会去查本地整本缓存；注入空缓存，让这条路径不碰真实存储。
          chapterCache: MemoryChapterCache(),
          detailLoader: (id, {String tab = '小说'}) async => {},
          directoryLoader: (id, {String tab = '小说'}) async {
            if (++attempts == 1) throw StateError('directory unavailable');
            return [_chapters];
          },
        ),
        home: BookDetailPage(bookId: _book.id, initialItem: _book),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('暂无目录'), findsNothing);
    // The bottom glass dock overlays the viewport bottom; scroll to the end so
    // the retry clears it before tapping.
    for (var i = 0; i < 3; i++) {
      await tester.drag(
        find.byKey(const Key('detail_scroll')),
        const Offset(0, -200),
      );
      await tester.pump();
    }
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('第一章'), findsOneWidget);
    expect(find.byKey(const Key('detail_read_button')), findsOneWidget);
    expect(attempts, 2);
  });

  testWidgets('目录失败但本地有整本缓存时，下载弹层给出离线缓存', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final cache = MemoryChapterCache();
    await cache.saveBook(
      CachedBook(id: 'book', title: '测试书', chapters: _chapters),
    );
    await cache.write(
      bookId: 'book',
      chapterId: 'first',
      title: '第一章',
      text: '离线正文',
    );
    await tester.pumpWidget(
      RoutedTestApp(
        overrides: bookDetailOverrides(
          chapterCache: cache,
          readerStore: MemoryReaderStore(),
          detailLoader: (id, {String tab = '小说'}) async => {},
          directoryLoader: (id, {String tab = '小说'}) async =>
              throw StateError('directory unavailable'),
        ),
        home: BookDetailPage(bookId: _book.id, initialItem: _book),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    // 改版后不再有额外的「从缓存阅读」按钮：它收进底栏「下载」弹层。
    expect(find.text('从缓存阅读'), findsNothing);
    await tester.tap(find.byKey(const Key('detail_action_下载')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('detail_download_sheet')), findsOneWidget);
    await tester.tap(find.byKey(const Key('detail_download_cached')));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderPage, skipOffstage: false), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('目录失败且本地没有缓存时，只留重试', (tester) async {
    await tester.pumpWidget(
      RoutedTestApp(
        overrides: bookDetailOverrides(
          chapterCache: MemoryChapterCache(),
          readerStore: MemoryReaderStore(),
          detailLoader: (id, {String tab = '小说'}) async => {},
          directoryLoader: (id, {String tab = '小说'}) async =>
              throw StateError('directory unavailable'),
        ),
        home: BookDetailPage(bookId: _book.id, initialItem: _book),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('从缓存阅读'), findsNothing);
    await tester.tap(find.byKey(const Key('detail_action_下载')));
    await tester.pumpAndSettle();
    expect(find.text('暂无本地缓存'), findsOneWidget);
  });

  testWidgets('离线时目录还没回来就先给出「从缓存阅读」', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final cache = MemoryChapterCache();
    await cache.saveBook(
      CachedBook(id: 'book', title: '测试书', chapters: _chapters),
    );
    await cache.write(
      bookId: 'book',
      chapterId: 'first',
      title: '第一章',
      text: '离线正文',
    );
    // 目录请求悬着不返回：弱网下页面停在 loading，错误卡片根本不会出现。
    final pending = Completer<List<List<Chapter>>>();
    addTearDown(() {
      if (!pending.isCompleted) pending.complete(const []);
    });
    final observer = _RouteObserver();
    await tester.pumpWidget(
      RoutedTestApp(
        navigatorObservers: [observer],
        overrides: bookDetailOverrides(
          chapterCache: cache,
          readerStore: MemoryReaderStore(),
          connectivity: () async => (online: false, metered: false),
          detailLoader: (id, {String tab = '小说'}) async => {},
          directoryLoader: (id, {String tab = '小说'}) => pending.future,
        ),
        home: BookDetailPage(bookId: _book.id, initialItem: _book),
      ),
    );
    // loading 期间 spinner 一直在动，pumpAndSettle 会超时，只能手动 pump。
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(find.text('正在加载书籍与目录'), findsOneWidget);
    expect(find.text('从缓存阅读'), findsNothing);
    // 加载中底栏仍在：下载弹层里的离线缓存就是原来的入口。
    await tester.tap(find.byKey(const Key('detail_action_下载')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('detail_download_cached')));
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(topRoutedPage(tester), isA<ReaderPage>());
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('metadata failure keeps the directory usable', (tester) async {
    await tester.pumpWidget(
      RoutedTestApp(
        overrides: bookDetailOverrides(
          detailLoader: (id, {String tab = '小说'}) async =>
              throw StateError('missing metadata'),
          directoryLoader: (id, {String tab = '小说'}) async => [_chapters],
        ),
        home: BookDetailPage(bookId: _book.id, initialItem: _book),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('第一章'), findsOneWidget);
    expect(find.byKey(const Key('detail_read_button')), findsOneWidget);
    // 简介自己失败、目录仍在：简介区给出自己的内联重试，不再整页静默。
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('continue follows the saved chapter ID', (tester) async {
    final observer = _RouteObserver();
    await tester.pumpWidget(
      RoutedTestApp(
        navigatorObservers: [observer],
        overrides: bookDetailOverrides(
          readerStore: MemoryReaderStore(
            entry: {'id': 'book', 'chapterId': 'second', 'episode': 0},
          ),
          detailLoader: (id, {String tab = '小说'}) async => {},
          directoryLoader: (id, {String tab = '小说'}) async => [_chapters],
        ),
        home: BookDetailPage(bookId: _book.id, initialItem: _book),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('detail_read_button')));
    final page = topRoutedPage(tester);
    expect(page, isA<ReaderPage>());
    expect((page as ReaderPage).startIndex, 1);
    // Inspect the navigation result before mounting the network-backed reader.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final media in [(kind: 'manga', tab: '漫画', action: '开始阅读')]) {
    testWidgets(
      '${media.kind} ignores a resume read after explicit selection',
      (tester) async {
        final store = _PendingHistory();
        await tester.pumpWidget(
          RoutedTestApp(
            overrides: bookDetailOverrides(
              readerStore: store,
              detailLoader: (id, {String tab = '小说'}) async => {},
              directoryLoader: (id, {String tab = '小说'}) async => [_chapters],
            ),
            home: BookDetailPage(
              bookId: _item(media.kind).id,
              kind: media.kind,
              initialItem: _item(media.kind),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _revealSecondChapter(tester);
        await tester.tap(find.byKey(const Key('detail_read_button')));
        await tester.tap(find.text('第二章'));
        expect(_stackDepth(tester), 2);
        store.pending.complete({'kind': media.kind, 'chapterId': 'first'});
        await tester.idle();
        expect(_stackDepth(tester), 2);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('the download sheet caches the whole book', (tester) async {
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    final cache = MemoryChapterCache(chapterCapacity: 1);
    final fetched = <String>[];
    await tester.pumpWidget(
      RoutedTestApp(
        overrides: bookDetailOverrides(
          detailLoader: (id, {String tab = '小说'}) async => {},
          directoryLoader: (id, {String tab = '小说'}) async => [_chapters],
          readerStore: MemoryReaderStore(),
          chapterCache: cache,
          contentLoader: (itemId, {String tab = '小说'}) async {
            fetched.add(itemId);
            return ChapterContent.fromPlainText(
              '正文$itemId',
              illustrationsChecked: true,
            ).toCacheText();
          },
        ),
        home: BookDetailPage(bookId: _book.id, initialItem: _book),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('detail_action_下载')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('detail_download_all')));
    await tester.pumpAndSettle();
    expect(fetched, ['first', 'second']);
    expect(await cache.cachedChapterIds('book'), {'first', 'second'});
    // A download is pinned: the cache's one-chapter automatic budget neither
    // truncates nor evicts it.
    expect(cache.pinned['book'], {'first', 'second'});
    expect(find.textContaining('缓存完成'), findsOneWidget);
    // The progress ring leaves the 下载 action once the batch ends.
    expect(_downloadProgress, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a running download stops it', (tester) async {
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    final cache = MemoryChapterCache();
    final pending = Completer<String>();
    final fetched = <String>[];
    await tester.pumpWidget(
      RoutedTestApp(
        overrides: bookDetailOverrides(
          detailLoader: (id, {String tab = '小说'}) async => {},
          directoryLoader: (id, {String tab = '小说'}) async => [_chapters],
          readerStore: MemoryReaderStore(),
          chapterCache: cache,
          contentLoader: (itemId, {String tab = '小说'}) {
            fetched.add(itemId);
            return pending.future;
          },
        ),
        home: BookDetailPage(bookId: _book.id, initialItem: _book),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('detail_action_下载')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('detail_download_all')));
    await tester.pump();
    await tester.pump();
    // A progress ring replaces the static icon while the batch runs.
    expect(_downloadProgress, findsOneWidget);
    // 再次点「下载」打开弹层，整本下载在运行中即停止。
    await tester.tap(find.byKey(const Key('detail_action_下载')));
    await tester.pumpAndSettle();
    expect(find.text('下载中 0/2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('detail_download_all')));
    await tester.pump();
    pending.complete('不应在停止后保存的正文');
    await tester.pumpAndSettle();
    expect(await cache.cachedChapterIds('book'), isEmpty);
    expect(find.textContaining('已停止缓存'), findsOneWidget);
    expect(find.byKey(const Key('detail_download_progress')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('autoOpenReader opens the reader directly for books', (
    tester,
  ) async {
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    final observer = _RouteObserver();
    await tester.pumpWidget(
      RoutedTestApp(
        navigatorObservers: [observer],
        overrides: bookDetailOverrides(
          detailLoader: (id, {String tab = '小说'}) async => {},
          directoryLoader: (id, {String tab = '小说'}) async => [_chapters],
          readerStore: MemoryReaderStore(),
          // The auto-opened reader mounts for real: a memory cache keeps
          // its chapter load off Hive (uninitialized in tests).
          chapterCache: MemoryChapterCache(),
        ),
        home: BookDetailPage(
          bookId: _book.id,
          initialItem: _book,
          autoOpenReader: true,
        ),
      ),
    );
    // Flush the detail load + the auto-open replacement. Each pump advances
    // the fake clock so the replacement route's transition finishes; the
    // reader's own chapter load fails into its error view (live API here).
    for (
      var i = 0;
      i < 20 && find.byType(BookDetailPage).evaluate().isNotEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.idle();
    }
    expect(find.byType(ReaderPage), findsOneWidget);
    expect(find.byType(BookDetailPage), findsNothing);
    final page = topRoutedPage(tester) as ReaderPage;
    expect(page.bookId, 'book');
    expect(page.startIndex, 0);
    expect(page.chapters.length, 2);
  });
}

final _book = MediaItem(
  id: 'book',
  title: '测试书',
  cover: '',
  author: '',
  badge: '',
  ep: '',
  kind: 'book',
);
final _chapters = <Chapter>[
  Chapter(itemId: 'first', title: '第一章', volumeName: ''),
  Chapter(itemId: 'second', title: '第二章', volumeName: ''),
];

MediaItem _item(String kind) => MediaItem(
  id: 'book',
  title: '测试作品',
  cover: '',
  author: '',
  badge: '',
  ep: '',
  kind: kind,
);

class _RouteObserver extends NavigatorObserver {
  Route<dynamic>? lastRoute;
  int pushes = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes++;
    lastRoute = route;
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    // pushReplacement (direct reader) swaps the route without a push.
    if (newRoute != null) lastRoute = newRoute;
  }
}

class _PendingHistory extends MemoryReaderStore {
  final pending = Completer<Map<String, dynamic>?>();

  @override
  Future<Map<String, dynamic>?> historyEntry(String id) => pending.future;
}

/// Pages on the go_router stack (the detail page plus every push), counting a
/// push as soon as it is requested: the Navigator only builds it a frame later.
int _stackDepth(WidgetTester tester) => GoRouter.of(
  tester.element(find.byType(BookDetailPage)),
).routerDelegate.currentConfiguration.matches.length;

/// The progress ring the 下载 action shows while a whole-book batch runs.
Finder get _downloadProgress => find.descendant(
  of: find.byKey(const Key('detail_action_下载')),
  matching: find.byType(CircularProgressIndicator),
);

Future<void> _revealSecondChapter(WidgetTester tester) async {
  // The page previews the first chapters inline; 第二章 is one of them but
  // sits below the fold of the default test viewport.
  final row = find.text('第二章', skipOffstage: false);
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
}
