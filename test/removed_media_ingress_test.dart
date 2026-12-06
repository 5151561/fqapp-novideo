import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/category_front.dart';
import 'package:fqapp/models/home_cell.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/models/supported_media.dart';

/// 短剧 / 漫剧 / 听书已移除，但上游接口仍会返回它们。页面层不再过滤，
/// 这里钉住唯一的一道关：解析入口。
void main() {
  group('MediaItem.tryFromRaw', () {
    test('keeps books and manga', () {
      expect(
        MediaItem.tryFromRaw({'book_id': '1', 'book_name': '小说'})?.kind,
        'book',
      );
      expect(
        MediaItem.tryFromRaw({
          'book_id': '2',
          'book_name': '漫画',
          'genre': '1',
          'genre_type': '110',
        })?.kind,
        'manga',
      );
    });

    test('drops cards the upstream marks as drama, manju or audio', () {
      for (final sample in [
        (genre: '203', genreType: '2130'),
        (genre: '205', genreType: '2150'),
        (genre: '4', genreType: '1'),
      ]) {
        expect(
          MediaItem.tryFromRaw({
            'book_id': '3',
            'book_name': '作品',
            'genre': sample.genre,
            'genre_type': sample.genreType,
          }),
          isNull,
          reason: 'genre ${sample.genre}',
        );
      }
    });

    test('drops an explicitly removed kind and a card without an id', () {
      for (final kind in ['video', 'manju', 'audio', '短剧']) {
        expect(
          MediaItem.tryFromRaw({'id': '4', 'title': '作品', 'kind': kind}),
          isNull,
          reason: kind,
        );
      }
      expect(MediaItem.tryFromRaw({'book_name': '没有标识'}), isNull);
    });
  });

  test('parseSearchTabs drops a removed tab and removed cards', () {
    final tabs = parseSearchTabs({
      'search_tabs': [
        {
          'title': '短剧',
          'data': [
            {'book_id': '10', 'book_name': '放错栏目的书'},
          ],
        },
        {
          'title': '书籍',
          'data': [
            {'book_id': '11', 'book_name': '小说'},
            {'book_id': '12', 'book_name': '短剧', 'genre': '203'},
          ],
        },
      ],
    });
    expect(tabs.map((tab) => tab.title), ['书籍']);
    expect(tabs.single.items.map((item) => item.id), ['11']);
  });

  test('parseHomeCells drops a removed block but keeps a book block', () {
    Map<String, dynamic> book(String id) => {
      'book_data': {'book_id': id, 'book_name': '书 $id', 'thumb_url': ''},
    };
    final cells = parseHomeCells({
      'code': 0,
      'data': {
        'tab_index': 0,
        'tab_item': [
          {
            'tab_type': 2,
            'cell_data': [
              {
                'show_type': 384,
                'cell_name': '听书',
                'cell_data': [book('20')],
              },
              {
                'show_type': 384,
                'cell_name': '短剧原著小说',
                'cell_data': [book('21')],
              },
            ],
          },
        ],
      },
    });
    expect(cells.map((cell) => cell.name), ['短剧原著小说']);
  });

  test('CategoryFront drops the audio channel', () {
    final front = CategoryFront.fromPayload({
      'code': 0,
      'data': {
        'rule': {
          'tab': [
            {'name': '男生', 'value': '1'},
            {'name': '有声书', 'value': '3'},
          ],
          'dim': [
            {'name': '全部', 'value': '0'},
          ],
        },
        'down_category': [
          {'name': '都市', 'dim': '0'},
        ],
      },
    });
    expect(front.tabs.map((tab) => tab.name), ['男生', '漫画']);
  });

  test('labels match whole names, board names match by substring', () {
    expect(SupportedMedia.allowsLabel('短剧'), isFalse);
    expect(SupportedMedia.allowsLabel('短剧原著小说'), isTrue);
    expect(SupportedMedia.allowsBoardName('短剧榜'), isFalse);
    expect(SupportedMedia.allowsBoardName('有声书'), isFalse);
    expect(SupportedMedia.allowsBoardName('推荐榜'), isTrue);
  });
}
