import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// 冒烟测试用的假后端：一本书、三章、每章够翻好几页的正文。
///
/// 只伪造 HTTP 这一层，页面、仓库、解析都走真实代码。没有列出来的接口一律
/// 回空数据（`code: 0, data: {}`），页面按「没有评论 / 没有热搜」退化。
class FakeBackend {
  static const bookId = '7300000000000000001';
  static const bookTitle = '冒烟测试之书';
  static const author = '测试作者';
  static const chapterTitles = ['第1章 启程', '第2章 途中', '第3章 抵达'];

  /// 收到的请求路径，按到达顺序。
  final List<String> paths = [];

  late final http.Client client = MockClient(_handle);

  static String chapterId(int index) => 'chapter-${index + 1}';

  /// 每章 120 段，任何屏幕尺寸下都要翻很多页。
  static String chapterHtml(int index) => [
    for (var p = 1; p <= 120; p++)
      '<p>${chapterTitles[index]}的第 $p 段。这是一段用于冒烟测试的正文，'
          '长度足够在墨水屏上占满两三行，好让分页器切出很多页。</p>',
  ].join();

  Future<http.Response> _handle(http.Request request) async {
    final path = request.url.path;
    paths.add(path);
    if (path == '/api/v1/recommend/homepage') {
      // 书城的真实形状：`data.tab_item[]` 逐条是一个分类，卡片在两层
      // `cell_data` 下面的 `book_data[]` 里。
      return _json({
        'code': 0,
        'data': {
          'tab_item': [
            {
              'tab_type': 2,
              'title': '推荐',
              'cell_data': [
                {
                  'cell_data': [
                    {
                      'book_data': [
                        {
                          'book_id': bookId,
                          'book_name': bookTitle,
                          'author': author,
                          'abstract': '用来走通冷启动到书架这条链路的一本书。',
                          'thumb_url': '',
                          'score': '9.1',
                        },
                      ],
                    },
                  ],
                },
              ],
            },
          ],
        },
      });
    }
    if (path == '/api/v1/books/$bookId/detail') {
      return _json({
        'code': 0,
        'data': {
          'book_id': bookId,
          'book_name': bookTitle,
          'author': author,
          'abstract': '用来走通冷启动到书架这条链路的一本书。',
          'creation_status': '1',
          'category': '测试',
          'serial_count': '${chapterTitles.length}',
        },
      });
    }
    if (path == '/api/v1/books/$bookId/directory') {
      return _json({
        'code': 0,
        'data': {
          'item_data_list': [
            for (var i = 0; i < chapterTitles.length; i++)
              {
                'item_id': chapterId(i),
                'title': chapterTitles[i],
                'version': 'v1',
              },
          ],
        },
      });
    }
    for (var i = 0; i < chapterTitles.length; i++) {
      if (path == '/api/v1/chapters/${chapterId(i)}/novel') {
        return _json({
          'code': 0,
          'data': {'content_decrypted': true, 'content': chapterHtml(i)},
        });
      }
    }
    return _json({'code': 0, 'data': const <String, Object>{}});
  }

  http.Response _json(Map<String, Object?> body) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}
