import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/services/chapter_text_formatter.dart';
import 'package:fqapp/ui/features/book_detail/book_detail.dart';
import 'package:fqapp/widgets/chapter_cache_sheet.dart';
import 'package:material_ui/material_ui.dart';

import 'support/book_detail_fakes.dart';
import 'support/fakes.dart';

void main() {
  group('U03 detail download', () {
    for (final scenario in <({int chapters, int? resume})>[
      (chapters: 1, resume: null),
      (chapters: 3, resume: null),
      (chapters: 3, resume: 2),
    ]) {
      testWidgets('${scenario.chapters} chapters, resume ${scenario.resume}: '
          '整本下载 caches the entire catalogue', (tester) async {
        addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
        final chapters = <Chapter>[
          for (var index = 0; index < scenario.chapters; index++)
            Chapter(
              itemId: 'chapter-$index',
              title: '第${index + 1}章',
              volumeName: '',
            ),
        ];
        final cache = MemoryChapterCache();
        final item = MediaItem(
          id: 'book',
          title: '缓存范围测试',
          cover: '',
          author: '',
          badge: '',
          ep: '',
          kind: 'book',
        );
        await tester.pumpWidget(
          MaterialApp(
            home: ProviderScope(
              overrides: bookDetailOverrides(
                detailLoader: (_, {String tab = '小说'}) async => {},
                directoryLoader: (_, {String tab = '小说'}) async => [chapters],
                readerStore: MemoryReaderStore(
                  entry: scenario.resume == null
                      ? null
                      : {
                          'id': 'book',
                          'kind': 'book',
                          'chapterId': 'chapter-${scenario.resume}',
                          'episode': scenario.resume,
                        },
                ),
                chapterCache: cache,
                contentLoader: (itemId, {String tab = '小说'}) async =>
                    ChapterContent.fromPlainText(
                      '正文$itemId',
                      illustrationsChecked: true,
                    ).toCacheText(),
              ),
              child: BookDetailPage(bookId: item.id, initialItem: item),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('detail_action_下载')));
        await tester.pumpAndSettle();
        // 改版后「下载」先开弹层，整本下载在弹层里；没有范围要选。
        expect(find.byKey(const Key('detail_download_sheet')), findsOneWidget);
        expect(find.byType(ChapterCacheSheet), findsNothing);
        await tester.tap(find.byKey(const Key('detail_download_all')));
        await tester.pumpAndSettle();
        expect(await cache.cachedChapterIds('book'), {
          for (var index = 0; index < scenario.chapters; index++)
            'chapter-$index',
        });
        expect(find.textContaining('缓存完成'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
