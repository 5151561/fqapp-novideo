import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/pages/library_page.dart';
import 'package:fqapp/pages/library_cached_view.dart';
import 'package:fqapp/pages/reader_page.dart';
import 'package:fqapp/services/app_style_tokens.dart';
import 'package:fqapp/services/cached_library.dart';
import 'package:fqapp/services/chapter_cache_store.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/reader_bookmark_store.dart';
import 'package:fqapp/services/reader_underline_store.dart';
import 'package:fqapp/services/secure_key_provider.dart';
import 'package:fqapp/services/shelf_group_store.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:fqapp/services/shelf_view_store.dart';
import 'package:fqapp/widgets/tab_swipe_area.dart';
import 'package:fqapp/widgets/home/home_chip.dart';
import 'package:fqapp/widgets/shelf/shelf_kind_filter.dart';

import 'support/fakes.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const secure = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  late Directory root;
  late _WidgetChapterCache novels;
  late _WidgetCachedLibrary library;

  setUp(() async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      secure,
      (_) => throw PlatformException(code: 'unavailable'),
    );
    SecureKeyProvider.instance.resetForTest();
    setSingleChapterPrefs({
      'shelfLayout': 'list',
      'reader_show_swipe_guide': false,
    });
    ShelfViewStore.instance.resetForTest();
    root = await Directory.systemTemp.createTemp('library-cached-tab-');
    Hive.init(root.path);
    await LibraryStore.instance.init();
    await ShelfStore.instance.init();
    await ShelfGroupStore.instance.init();
    novels = _WidgetChapterCache();
    await novels.books();
    library = _WidgetCachedLibrary(novels);
    ReaderUnderlineStore.hiveReady = false;
    ReaderBookmarkStore.hiveReady = false;
  });

  tearDown(() async {
    await ShelfGroupStore.instance.whenIdle();
    await Hive.close();
    await root.delete(recursive: true);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(secure, null);
    SecureKeyProvider.instance.resetForTest();
    ReaderUnderlineStore.hiveReady = true;
    ReaderBookmarkStore.hiveReady = true;
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
    }
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );
  }

  Future<void> seed() async {
    await novels.saveBook(
      CachedBook(
        id: 'cached',
        title: '离线小说',
        chapters: [
          Chapter(itemId: 'missing', title: '第一章', volumeName: ''),
          Chapter(itemId: 'available', title: '第二章', volumeName: ''),
        ],
      ),
    );
    await novels.write(
      bookId: 'cached',
      chapterId: 'available',
      title: '第二章',
      text: '第二章\n这是一段本地缓存的小说正文。',
      pinned: true,
    );
    library.replace(
      CachedLibrarySnapshot([
        CachedContent(
          item: MediaItem(
            id: 'cached',
            title: '离线小说',
            cover: '',
            author: '',
            badge: '',
            ep: '',
            kind: 'book',
          ),
          chapters: novels.memory.catalogs['cached']!.chapters,
          cachedIds: {'available'},
          bytes: 64,
        ),
      ]),
    );
  }

  Widget app({
    required bool classic,
    VoidCallback? browse,
    NavigatorObserver? observer,
  }) => MaterialApp(
    navigatorObservers: [?observer],
    theme: ThemeData(
      extensions: [
        if (classic)
          const AppStyleTokens.classic()
        else
          const AppStyleTokens.archive(),
      ],
    ),
    home: LibraryPage(
      cacheStore: novels,
      cachedLibrary: library,
      readerStore: MemoryReaderStore(),
      onBrowse: browse,
      chapterCountLoader: (_) async => 2,
    ),
  );

  Finder cachedChip(String kind) => find.descendant(
    of: find.byType(LibraryCachedView),
    matching: find.byKey(Key('library-shelf-kind-$kind')),
  );

  CachedContent entry(String kind, String title, int bytes) => CachedContent(
    item: MediaItem(
      id: kind,
      title: title,
      cover: '',
      author: '',
      badge: '',
      ep: '',
      kind: kind,
    ),
    chapters: [Chapter(itemId: kind, title: '已缓存章节', volumeName: '')],
    cachedIds: {kind},
    bytes: bytes,
  );

  for (final classic in [false, true]) {
    testWidgets(
      '${classic ? 'classic' : 'archive'} exposes a peer tab, empty-link switch, swipe and browse action',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
        var browsed = 0;
        await tester.pumpWidget(app(classic: classic, browse: () => browsed++));
        await settle(tester);
        expect(find.text('书架'), findsWidgets);
        expect(find.text('浏览历史'), findsOneWidget);
        // 收藏 tab 只放短剧/漫剧，已随它们一起移除。
        expect(find.text('收藏'), findsNothing);
        expect(find.text('已缓存'), findsOneWidget);
        expect(find.text('查看已缓存'), findsOneWidget);
        expect(find.text('查看离线缓存'), findsNothing);
        await tester.tap(find.byKey(const Key('shelf-cached-books-button')));
        await settle(tester);
        expect(find.byType(LibraryCachedView), findsOneWidget);
        expect(find.text('暂无已缓存内容'), findsOneWidget);
        expect(cachedChip('video'), findsNothing);
        await tester.tap(cachedChip('manga'));
        await tester.pumpAndSettle();
        expect(find.text('暂无已缓存的漫画'), findsOneWidget);
        expect(cachedChip('all'), findsOneWidget);
        await tester.tap(cachedChip('all'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('cached-browse-button')));
        expect(browsed, 1);
        // 右滑回到相邻的浏览历史 tab。
        await tester.drag(find.byType(TabSwipeArea), const Offset(300, 0));
        await settle(tester);
        expect(find.byType(LibraryCachedView), findsNothing);
        expect(find.text('未找到相关内容'), findsOneWidget);
        await tester.ensureVisible(find.text('已缓存'));
        await tester.tap(find.text('已缓存'));
        await settle(tester);
        expect(find.text('暂无已缓存内容'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      '${classic ? 'classic' : 'archive'} filters groups with inline sizes and resets on tab return',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
        const groups = {'book': '小说'};
        library.replace(
          CachedLibrarySnapshot([
            for (final kind in groups.keys) entry(kind, '缓存$kind', 25),
          ]),
        );
        await tester.pumpWidget(app(classic: classic));
        await settle(tester);
        await tester.ensureVisible(find.text('已缓存'));
        await tester.tap(find.text('已缓存'));
        await settle(tester);
        final filter = find.descendant(
          of: find.byType(LibraryCachedView),
          matching: find.byType(ShelfKindFilter),
        );
        final chips = find.descendant(
          of: filter,
          matching: find.byType(HomeChip),
        );
        expect(tester.widgetList<HomeChip>(chips).map((chip) => chip.label), [
          '全部',
          '小说',
          '漫画',
        ]);
        expect(tester.widget<HomeChip>(cachedChip('all')).selected, isTrue);
        for (final group in groups.entries) {
          expect(
            find.byKey(ValueKey('cached-${group.key}:${group.key}')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(ValueKey('cached-${group.key}:${group.key}')),
              matching: find.textContaining(' · 25 B'),
            ),
            findsOneWidget,
          );
          expect(find.text(group.value), findsNWidgets(2));
        }
        for (final kind in groups.keys) {
          await tester.tap(cachedChip(kind));
          await tester.pumpAndSettle();
          expect(tester.widget<HomeChip>(cachedChip(kind)).selected, isTrue);
          expect(tester.widget<HomeChip>(cachedChip('all')).selected, isFalse);
          for (final group in groups.entries) {
            expect(
              find.byKey(ValueKey('cached-${group.key}:${group.key}')),
              group.key == kind ? findsOneWidget : findsNothing,
            );
            expect(
              find.text(group.value),
              group.key == kind ? findsNWidgets(2) : findsOneWidget,
            );
          }
          expect(find.textContaining(' · 25 B'), findsOneWidget);
        }
        await tester.tap(cachedChip('manga'));
        await tester.pumpAndSettle();
        expect(find.text('暂无已缓存的漫画'), findsOneWidget);
        for (final kind in groups.keys) {
          expect(find.byKey(ValueKey('cached-$kind:$kind')), findsNothing);
        }
        expect(chips, findsNWidgets(3));
        await tester.tap(cachedChip('all'));
        await tester.pumpAndSettle();
        for (final kind in groups.keys) {
          expect(find.byKey(ValueKey('cached-$kind:$kind')), findsOneWidget);
        }
        await tester.tap(cachedChip('manga'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('浏览历史'));
        await tester.tap(find.text('浏览历史'));
        await settle(tester);
        await tester.ensureVisible(find.text('已缓存'));
        await tester.tap(find.text('已缓存'));
        await settle(tester);
        expect(tester.widget<HomeChip>(cachedChip('all')).selected, isTrue);
        for (final kind in groups.keys) {
          expect(find.byKey(ValueKey('cached-$kind:$kind')), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'delete confirmation updates entries and inline sizes; store changes refresh the visible tab',
    (tester) async {
      await tester.runAsync(seed);
      library.replace(
        CachedLibrarySnapshot([
          ...library.snapshot.entries,
          entry('manga', '保留的漫画', 36),
        ]),
      );
      await tester.pumpWidget(app(classic: false));
      await settle(tester);
      await tester.tap(find.text('已缓存'));
      await settle(tester);
      await tester.tap(cachedChip('book'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cached-book:cached')), findsOneWidget);
      expect(find.text('已缓存 1 章 · 64 B'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('delete-cached-book:cached')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cached-book:cached')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('delete-cached-book:cached')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除').last);
      await settle(tester);
      expect(find.byKey(const ValueKey('cached-book:cached')), findsNothing);
      expect(find.text('已缓存 1 章 · 64 B'), findsNothing);
      expect(find.text('暂无已缓存的小说'), findsOneWidget);
      expect(tester.widget<HomeChip>(cachedChip('book')).selected, isTrue);
      expect(find.text('保留的漫画'), findsNothing);
      await tester.tap(cachedChip('all'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cached-manga:manga')), findsOneWidget);
      expect(find.text('已缓存 1 章 · 36 B'), findsOneWidget);
      await tester.runAsync(seed);
      await settle(tester);
      expect(find.byKey(const ValueKey('cached-book:cached')), findsOneWidget);
      expect(find.text('已缓存 1 章 · 64 B'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'novel entry renders cached text at the first available chapter',
    (tester) async {
      await tester.runAsync(seed);
      await tester.pumpWidget(app(classic: false));
      await settle(tester);
      await tester.tap(find.text('已缓存'));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('cached-book:cached')));
      await settle(tester);
      final reader = tester.widget<ReaderPage>(find.byType(ReaderPage));
      expect(reader.startIndex, 1);
      expect(reader.bookId, 'cached');
      expect(find.textContaining('这是一段本地缓存的小说正文。'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    },
  );

  testWidgets('kept-alive classic cache tab scans only when visible', (
    tester,
  ) async {
    await tester.pumpWidget(app(classic: true));
    await settle(tester);
    await tester.tap(find.byKey(const Key('shelf-cached-books-button')));
    await settle(tester);
    await tester.ensureVisible(find.text('浏览历史'));
    await tester.tap(find.text('浏览历史'));
    await settle(tester);
    final loads = library.loads;
    library.replace(const CachedLibrarySnapshot([]));
    await settle(tester);
    expect(library.loads, loads);
    await tester.ensureVisible(find.text('已缓存'));
    await tester.tap(find.text('已缓存'));
    await settle(tester);
    expect(library.loads, greaterThan(loads));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

// Storage reconciliation has real-file coverage in cached_library_test. Keep
// widget navigation in the fake clock, without scheduling disk flushes there.
class _WidgetCachedLibrary extends CachedLibrary {
  _WidgetCachedLibrary(ChapterCacheStore novels) : super(novels: novels);

  CachedLibrarySnapshot snapshot = const CachedLibrarySnapshot([]);
  int loads = 0;
  final ValueNotifier<int> _changes = ValueNotifier<int>(0);
  @override
  Listenable get changes => _changes;

  void replace(CachedLibrarySnapshot value) {
    snapshot = value;
    _changes.value++;
  }

  @override
  Future<CachedLibrarySnapshot> load() async {
    loads++;
    return snapshot;
  }

  @override
  Future<void> remove(CachedContent entry) async => replace(
    CachedLibrarySnapshot(
      snapshot.entries.where((e) => e.key != entry.key).toList(),
    ),
  );
}

class _WidgetChapterCache extends ChapterCacheStore {
  final memory = MemoryChapterCache();

  @override
  Future<String?> read({required String bookId, required String chapterId}) =>
      memory.read(bookId: bookId, chapterId: chapterId);

  @override
  Future<void> write({
    required String bookId,
    required String chapterId,
    required String title,
    required String text,
    bool pinned = false,
  }) => memory.write(
    bookId: bookId,
    chapterId: chapterId,
    title: title,
    text: text,
    pinned: pinned,
  );

  @override
  Future<void> saveBook(CachedBook book) => memory.saveBook(book);

  @override
  Future<Set<String>> cachedChapterIds(String bookId) =>
      memory.cachedChapterIds(bookId);

  @override
  Future<CachedBook?> cachedBook(String bookId) => memory.cachedBook(bookId);

  @override
  Future<CachedBook?> savedCatalogue(String bookId) =>
      memory.savedCatalogue(bookId);
}
