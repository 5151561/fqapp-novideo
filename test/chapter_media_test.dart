import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/chapter_media.dart';

void main() {
  const base = 'http://127.0.0.1:18921';

  test('comic URL arrays preserve order and repeated pages', () {
    const signed = 'https://cdn.example/a.jpg?sign=a%2fb+xyz';
    final pages = parseComicImages({
      'code': 200,
      'data': {
        'images': [
          '/src/page-b.jpg',
          ' $signed ',
          '/src/page-b.jpg',
          '//cdn.example/page-c.jpg',
          '',
          null,
          123,
          {'unknown_url': '/src/not-a-page.jpg'},
          'data:image/png;base64,AAAA',
        ],
      },
    }, baseUrl: base);
    expect(pages.map((page) => page.url), [
      '$base/src/page-b.jpg',
      signed,
      '$base/src/page-b.jpg',
      'http://cdn.example/page-c.jpg',
    ]);
    for (final page in pages) {
      expect(page.width, isNull);
      expect(page.height, isNull);
      expect(page.headers, isEmpty);
    }
  });

  test('comic arrays take precedence over legacy content markup', () {
    final pages = parseComicImages({
      'data': {
        'images': ['/src/current.jpg'],
        'content': '<img src="/src/old.jpg">',
      },
    }, baseUrl: base);
    expect(pages.single.url, '$base/src/current.jpg');
  });

  test('comic HTML fallback uses src order and the backend origin', () {
    final pages = parseComicImages({
      'data': {
        'images': <dynamic>[],
        'content': '''
          <base href="https://unrelated.example/">
          <img src="/src/a.jpg?token=a%2Fb&amp;page=1">
          <img src="src/b.jpg">
          <img src="javascript:invalid()">
          <img data-src="/src/not-loaded.jpg">
          <img src="/src/a.jpg?token=a%2Fb&amp;page=1">
        ''',
      },
    }, baseUrl: base);
    expect(pages.map((page) => page.url), [
      '$base/src/a.jpg?token=a%2Fb&page=1',
      '$base/src/b.jpg',
      '$base/src/a.jpg?token=a%2Fb&page=1',
    ]);
  });

  test('comic accepts legacy images HTML inside a data wrapper', () {
    final pages = parseComicImages({
      'code': 200,
      'data': {
        'code': 0,
        'data': {'images': '<IMG SRC="/src/legacy.webp">'},
      },
    }, baseUrl: base);
    expect(pages.single.url, '$base/src/legacy.webp');
  });

  test('empty or unsupported comic content is an explicit error', () {
    for (final data in [
      <String, dynamic>{},
      {'images': <dynamic>[]},
      {
        'images': [' ', 'file:///tmp/image.jpg'],
      },
      {'content': '<p>没有图片</p>'},
      {'images': '<img src="data:image/png;base64,AAAA">'},
    ]) {
      expect(
        () => parseComicImages({'data': data}, baseUrl: base),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            '未获取到漫画图片',
          ),
        ),
      );
    }
  });
}
