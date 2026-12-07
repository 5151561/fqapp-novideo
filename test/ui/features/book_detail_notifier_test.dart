import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/book_comment.dart';
import 'package:fqapp/models/book_detail.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/services/chapter_cache_store.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:fqapp/ui/features/book_detail/book_detail.dart';

import '../../support/book_detail_fakes.dart';
import '../../support/fakes.dart';

Future<void> _flush() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  final sampleBook = MediaItem(
    id: 'book-1',
    title: '初始书名',
    cover: 'https://example.test/cover.jpg',
    author: '初始作者',
    badge: '玄幻',
    ep: '',
    kind: 'book',
  );

  final sampleChapters = <Chapter>[
    Chapter(itemId: 'ch-1', title: '第1章 开端', volumeName: '第一卷'),
    Chapter(itemId: 'ch-2', title: '第2章 转折', volumeName: '第一卷'),
    Chapter(itemId: 'ch-3', title: '第3章 终章', volumeName: '第二卷'),
  ];

  group('BookDetailRouteArgs & BookDetailState equality', () {
    test(
      'BookDetailRouteArgs ignores initialItem for family key stability',
      () {
        final a = BookDetailRouteArgs(
          bookId: '42',
          kind: 'book',
          source: 'fanqie',
          autoOpenReader: false,
          initialItem: sampleBook,
        );
        final b = BookDetailRouteArgs(
          bookId: '42',
          kind: 'book',
          source: 'fanqie',
          autoOpenReader: false,
          initialItem: sampleBook.copyWith(title: '另一个对象实例'),
        );
        const c = BookDetailRouteArgs(
          bookId: '42',
          kind: 'manga',
          source: 'fanqie',
          autoOpenReader: false,
        );
        expect(a, equals(b));
        expect(a.hashCode, equals(b.hashCode));
        expect(a, isNot(equals(c)));
      },
    );

    test('BookDetailState supports value equality and copyWith clearing', () {
      const detail = BookDetail(bookId: 'book-1', title: '书名', abstract: '简介');
      const comments = BookCommentPage(
        comments: [BookComment(id: 'c1', text: '好评', userName: '甲')],
        totalCount: 1,
      );
      final s1 = BookDetailState(
        item: sampleBook,
        tab: '小说',
        rawDetail: const {'book_name': '书名'},
        bookDetail: detail,
        comments: comments,
        allChapters: sampleChapters,
        loading: false,
        detailError: 'err',
        directoryError: 'dir-err',
        reviewsError: 'rev-err',
        resumeIndex: 1,
        resumeTime: 1000,
        onShelf: true,
        cachedChapterIds: const {'ch-1'},
        downloadRunning: true,
        downloadProgress: (completed: 1, total: 3),
        catalogueReversed: true,
      );
      final s2 = BookDetailState(
        item: sampleBook,
        tab: '小说',
        rawDetail: const {'book_name': '书名'},
        bookDetail: detail,
        comments: comments,
        allChapters: List<Chapter>.of(sampleChapters),
        loading: false,
        detailError: 'err',
        directoryError: 'dir-err',
        reviewsError: 'rev-err',
        resumeIndex: 1,
        resumeTime: 1000,
        onShelf: true,
        cachedChapterIds: const {'ch-1'},
        downloadRunning: true,
        downloadProgress: (completed: 1, total: 3),
        catalogueReversed: true,
      );
      expect(s1, equals(s2));
      expect(s1.hashCode, equals(s2.hashCode));

      final cleared = s1.copyWith(
        clearDetailError: true,
        clearDirectoryError: true,
        clearReviewsError: true,
        clearResumeIndex: true,
        clearResumeTime: true,
        clearDownloadProgress: true,
        downloadRunning: false,
      );
      expect(cleared, isNot(equals(s1)));
      expect(cleared.detailError, isNull);
      expect(cleared.directoryError, isNull);
      expect(cleared.reviewsError, isNull);
      expect(cleared.resumeIndex, isNull);
      expect(cleared.resumeTime, isNull);
      expect(cleared.downloadProgress, isNull);
      expect(cleared.volumeCount, 2);
      expect(cleared.directoryCountLabel, '2 卷 · 3 章');
    });
  });

  group('BookDetailNotifier', () {
    test(
      'initial load populates detail, directory, comments, and resume',
      () async {
        final shelf = MemoryShelfRepository();
        final prefs = MemoryPreferencesRepository(
          initialCatalogueReversed: true,
        );
        final container = ProviderContainer(
          overrides: bookDetailOverrides(
            shelfRepository: shelf,
            preferencesRepository: prefs,
            readerStore: MemoryReaderStore(
              entry: {
                'id': 'book-1',
                'kind': 'book',
                'chapterId': 'ch-2',
                'episode': 1,
                'time': DateTime.now()
                    .subtract(const Duration(days: 2))
                    .millisecondsSinceEpoch,
              },
            ),
            detailLoader: (bookId, {String tab = '小说'}) async => {
              'data': {
                'book_id': bookId,
                'book_name': '完整书名',
                'abstract': '这是一段完整的简介。',
                'creation_status': '1',
                'author_info': {'user_id': 'author-7', 'user_name': '名作家'},
              },
            },
            directoryLoader: (bookId, {String tab = '小说'}) async => [
              sampleChapters,
            ],
            commentsLoader: (bookId, {int count = 10, int offset = 0}) async =>
                const BookCommentPage(
                  comments: [
                    BookComment(id: 'c1', text: '很好看', userName: '读者'),
                  ],
                  totalCount: 1,
                ),
          ),
        );
        addTearDown(container.dispose);

        final args = BookDetailRouteArgs(
          bookId: 'book-1',
          initialItem: sampleBook,
        );
        final sub = container.listen(bookDetailProvider(args), (_, _) {});
        addTearDown(sub.close);

        expect(sub.read().loading, isTrue);
        await _flush();

        final state = sub.read();
        expect(state.loading, isFalse);
        expect(state.detailError, isNull);
        expect(state.directoryError, isNull);
        expect(state.reviewsError, isNull);
        expect(state.bookDetail?.title, '完整书名');
        expect(state.item.title, '完整书名');
        expect(state.item.author, '名作家');
        expect(state.allChapters, hasLength(3));
        expect(state.resumeIndex, 1);
        expect(state.readBarLabel, '继续阅读 · 第2章');
        expect(state.comments.comments, hasLength(1));
        expect(state.catalogueReversed, isTrue);
      },
    );

    test(
      'deep-link restore without initialItem synthesizes MediaItem from detail',
      () async {
        final shelf = MemoryShelfRepository();
        final prefs = MemoryPreferencesRepository();
        final container = ProviderContainer(
          overrides: bookDetailOverrides(
            shelfRepository: shelf,
            preferencesRepository: prefs,
            detailLoader: (bookId, {String tab = '小说'}) async => {
              'data': {
                'book_id': bookId,
                'book_name': '深链恢复的书',
                'abstract': '深链简介',
                'thumb_url': 'https://example.test/deep.jpg',
                'author_info': {'user_id': 'a1', 'user_name': '深链作者'},
                'category': '科幻',
              },
            },
            directoryLoader: (bookId, {String tab = '小说'}) async => [
              sampleChapters,
            ],
          ),
        );
        addTearDown(container.dispose);

        const args = BookDetailRouteArgs(bookId: '12345');
        final sub = container.listen(bookDetailProvider(args), (_, _) {});
        addTearDown(sub.close);

        expect(sub.read().item.id, '12345');
        expect(sub.read().item.title, isEmpty);

        await _flush();

        final state = sub.read();
        expect(state.loading, isFalse);
        expect(state.item.id, '12345');
        expect(state.item.title, '深链恢复的书');
        expect(state.item.author, '深链作者');
        expect(state.item.cover, 'https://example.test/deep.jpg');
        expect(state.item.badge, '科幻');
        expect(state.allChapters, hasLength(3));
      },
    );

    test(
      'deep-link restore seeds initial item from ShelfRepository when on shelf',
      () async {
        final shelfItem = sampleBook.copyWith(id: 'shelf-99', title: '书架里的书');
        final shelf = MemoryShelfRepository(
          initialRecords: [
            ShelfRecord(item: shelfItem, addedAt: DateTime(2026, 1, 1)),
          ],
        );
        final prefs = MemoryPreferencesRepository();
        final pending = Completer<Map<String, dynamic>>();
        final container = ProviderContainer(
          overrides: bookDetailOverrides(
            shelfRepository: shelf,
            preferencesRepository: prefs,
            detailLoader: (_, {String tab = '小说'}) => pending.future,
            directoryLoader: (_, {String tab = '小说'}) async => const [],
          ),
        );
        addTearDown(container.dispose);

        const args = BookDetailRouteArgs(bookId: 'shelf-99');
        final sub = container.listen(bookDetailProvider(args), (_, _) {});
        addTearDown(sub.close);

        expect(sub.read().item.title, '书架里的书');
        expect(sub.read().onShelf, isTrue);

        pending.complete(const {});
        await _flush();
      },
    );

    test(
      'detail failure keeps directory usable; directory failure recovers on retryDirectory',
      () async {
        final shelf = MemoryShelfRepository();
        final prefs = MemoryPreferencesRepository();
        final cache = MemoryChapterCache();
        await cache.saveBook(
          CachedBook(id: 'book-1', title: '缓存书', chapters: sampleChapters),
        );
        await cache.write(
          bookId: 'book-1',
          chapterId: 'ch-1',
          title: '第1章 开端',
          text: '正文',
        );
        var directoryAttempts = 0;
        final container = ProviderContainer(
          overrides: bookDetailOverrides(
            shelfRepository: shelf,
            preferencesRepository: prefs,
            chapterCache: cache,
            detailLoader: (_, {String tab = '小说'}) async =>
                throw StateError('detail offline'),
            directoryLoader: (_, {String tab = '小说'}) async {
              if (++directoryAttempts == 1) {
                throw StateError('directory offline');
              }
              return [sampleChapters];
            },
          ),
        );
        addTearDown(container.dispose);

        final args = BookDetailRouteArgs(
          bookId: 'book-1',
          initialItem: sampleBook,
        );
        final sub = container.listen(bookDetailProvider(args), (_, _) {});
        addTearDown(sub.close);

        await _flush();

        var state = sub.read();
        expect(state.loading, isFalse);
        expect(state.detailError, isNotNull);
        expect(state.directoryError, isNotNull);
        expect(state.allChapters, isEmpty);
        expect(state.cachedBook, isNotNull);

        await container
            .read(bookDetailProvider(args).notifier)
            .retryDirectory();
        state = sub.read();
        expect(directoryAttempts, 2);
        expect(state.directoryRetrying, isFalse);
        expect(state.directoryError, isNull);
        expect(state.allChapters, hasLength(3));
        expect(state.cachedBook, isNull);
        // Unrelated detailError is untouched by directory-only retry.
        expect(state.detailError, isNotNull);
      },
    );

    test('loadMoreComments appends pages and re-enables on error', () async {
      final shelf = MemoryShelfRepository();
      final prefs = MemoryPreferencesRepository();
      var failSecondPage = true;
      final container = ProviderContainer(
        overrides: bookDetailOverrides(
          shelfRepository: shelf,
          preferencesRepository: prefs,
          commentsLoader: (bookId, {int count = 10, int offset = 0}) async {
            if (offset == 0) {
              return const BookCommentPage(
                comments: [BookComment(id: 'c1', text: '第一条', userName: '甲')],
                totalCount: 2,
                scoreCount: 100,
                scoreContext: '100人点评',
                hasMore: true,
                nextOffset: 10,
              );
            }
            if (failSecondPage) {
              failSecondPage = false;
              throw StateError('timeout');
            }
            return const BookCommentPage(
              comments: [BookComment(id: 'c2', text: '第二条', userName: '乙')],
              totalCount: 2,
              hasMore: false,
              nextOffset: 20,
            );
          },
        ),
      );
      addTearDown(container.dispose);

      final args = BookDetailRouteArgs(
        bookId: 'book-1',
        initialItem: sampleBook,
      );
      final sub = container.listen(bookDetailProvider(args), (_, _) {});
      addTearDown(sub.close);
      await _flush();

      expect(sub.read().comments.comments.map((c) => c.id), ['c1']);
      expect(sub.read().comments.hasMore, isTrue);

      final notifier = container.read(bookDetailProvider(args).notifier);
      // First pagination attempt fails: existing list stays intact, flag resets.
      await notifier.loadMoreComments();
      expect(sub.read().commentsLoadingMore, isFalse);
      expect(sub.read().comments.comments.map((c) => c.id), ['c1']);
      expect(sub.read().comments.hasMore, isTrue);

      // Second pagination attempt succeeds and merges comments & metadata.
      await notifier.loadMoreComments();
      final state = sub.read();
      expect(state.commentsLoadingMore, isFalse);
      expect(state.comments.comments.map((c) => c.id), ['c1', 'c2']);
      expect(state.comments.hasMore, isFalse);
      expect(state.comments.scoreCount, 100);
      expect(state.comments.scoreContext, '100人点评');
    });

    test(
      'generation guard ignores stale responses from an earlier load',
      () async {
        final shelf = MemoryShelfRepository();
        final prefs = MemoryPreferencesRepository();
        final firstDetail = Completer<Map<String, dynamic>>();
        final firstDir = Completer<List<List<Chapter>>>();
        var calls = 0;

        final container = ProviderContainer(
          overrides: bookDetailOverrides(
            shelfRepository: shelf,
            preferencesRepository: prefs,
            detailLoader: (_, {String tab = '小说'}) {
              calls++;
              if (calls == 1) return firstDetail.future;
              return Future.value({
                'data': {'book_name': '最新标题', 'abstract': '最新简介'},
              });
            },
            directoryLoader: (_, {String tab = '小说'}) {
              if (calls == 1) return firstDir.future;
              return Future.value([
                [Chapter(itemId: 'new-1', title: '新第一章', volumeName: '')],
              ]);
            },
          ),
        );
        addTearDown(container.dispose);

        final args = BookDetailRouteArgs(
          bookId: 'book-1',
          initialItem: sampleBook,
        );
        final sub = container.listen(bookDetailProvider(args), (_, _) {});
        addTearDown(sub.close);
        await _flush();

        // Trigger a fresh load while the first load is still in flight.
        await container.read(bookDetailProvider(args).notifier).load();
        expect(sub.read().bookDetail?.title, '最新标题');
        expect(sub.read().allChapters.map((c) => c.itemId), ['new-1']);

        // Complete the stale first load: it must be ignored.
        firstDetail.complete({
          'data': {'book_name': '旧标题', 'abstract': '旧简介'},
        });
        firstDir.complete([sampleChapters]);
        await _flush();

        expect(sub.read().bookDetail?.title, '最新标题');
        expect(sub.read().allChapters.map((c) => c.itemId), ['new-1']);
      },
    );

    test(
      'toggleShelf updates shelf state optimistically and rolls back on failure',
      () async {
        final shelf = MemoryShelfRepository();
        final prefs = MemoryPreferencesRepository();
        final container = ProviderContainer(
          overrides: bookDetailOverrides(
            shelfRepository: shelf,
            preferencesRepository: prefs,
            directoryLoader: (_, {String tab = '小说'}) async => [sampleChapters],
          ),
        );
        addTearDown(container.dispose);

        final args = BookDetailRouteArgs(
          bookId: 'book-1',
          initialItem: sampleBook,
        );
        final sub = container.listen(bookDetailProvider(args), (_, _) {});
        addTearDown(sub.close);
        await _flush();

        final notifier = container.read(bookDetailProvider(args).notifier);
        expect(sub.read().onShelf, isFalse);

        await notifier.toggleShelf();
        expect(sub.read().onShelf, isTrue);
        expect(shelf.containsItem(sampleBook), isTrue);
        expect(sub.read().notice?.message, '已加入书架');

        // Simulate disk persistence failure on next toggle (removal).
        shelf.failNextPersist = true;
        await notifier.toggleShelf();
        expect(sub.read().onShelf, isTrue);
        expect(shelf.containsItem(sampleBook), isTrue);
        expect(sub.read().notice?.message, '书架保存失败，请重试');
      },
    );

    test(
      'toggleCatalogueOrder flips order and notifies if save fails',
      () async {
        final shelf = MemoryShelfRepository();
        final prefs = MemoryPreferencesRepository(
          initialCatalogueReversed: false,
          saveCatalogueSucceeds: true,
        );
        final container = ProviderContainer(
          overrides: bookDetailOverrides(
            shelfRepository: shelf,
            preferencesRepository: prefs,
          ),
        );
        addTearDown(container.dispose);

        final args = BookDetailRouteArgs(
          bookId: 'book-1',
          initialItem: sampleBook,
        );
        final sub = container.listen(bookDetailProvider(args), (_, _) {});
        addTearDown(sub.close);
        await _flush();

        final notifier = container.read(bookDetailProvider(args).notifier);
        expect(sub.read().catalogueReversed, isFalse);

        await notifier.toggleCatalogueOrder();
        expect(sub.read().catalogueReversed, isTrue);
        expect(sub.read().catalogueOrderSaving, isFalse);
        expect(sub.read().notice, isNull);

        prefs.saveCatalogueSucceeds = false;
        await notifier.toggleCatalogueOrder();
        expect(sub.read().catalogueReversed, isFalse);
        expect(sub.read().notice?.message, '目录顺序保存失败，请重试');
      },
    );
  });
}
