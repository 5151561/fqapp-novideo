import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/api_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const base = 'http://localhost:9000';
  const special = 'id &mode=changed#+/中文%';

  test(
    'comic API returns ordered absolute URLs from the manga bridge',
    () async {
      late Uri sent;
      final transport = MockClient((request) async {
        sent = request.url;
        return _json({
          'code': 200,
          'data': {
            'images': ['/src/b.jpg', 'https://cdn.example/a.jpg', '/src/b.jpg'],
          },
        });
      });
      addTearDown(transport.close);
      final images = await ApiClient(
        client: transport,
        baseUrl: base,
      ).comicImages(special);
      // Comics are their own v1 route; the id travels in the path, so the
      // encoded id must arrive as the last segment.
      expect(sent.pathSegments.sublist(sent.pathSegments.length - 3), [
        'v1',
        'manga',
        special,
      ]);
      expect(sent.queryParameters, isEmpty);
      expect(images.map((image) => image.url), [
        '$base/src/b.jpg',
        'https://cdn.example/a.jpg',
        '$base/src/b.jpg',
      ]);
    },
  );

  test('comic API parses the backend content HTML fallback', () async {
    final transport = MockClient(
      (_) async => _json({
        'code': 200,
        'data': {'content': '<img src="/src/page.webp?x=1&amp;y=2">'},
      }),
    );
    addTearDown(transport.close);
    final pages = await ApiClient(
      client: transport,
      baseUrl: base,
    ).comicImages('chapter');
    expect(pages.single.url, '$base/src/page.webp?x=1&y=2');
  });

  test(
    'typed media APIs reject empty content rather than reporting success',
    () async {
      final transport = MockClient(
        (_) async => _json({
          'code': 200,
          'data': {'images': <dynamic>[], 'audio_url': ''},
        }),
      );
      addTearDown(transport.close);
      final api = ApiClient(client: transport, baseUrl: base);
      await expectLater(
        api.comicImages('chapter'),
        throwsA(
          isA<ApiException>().having((e) => e.message, 'message', '未获取到漫画图片'),
        ),
      );
    },
  );

  test('comic fetch can outlast the ordinary API timeout', () async {
    final transport = MockClient((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      return _json({
        'code': 200,
        'data': {
          'images': ['/src/page.jpg'],
        },
      });
    });
    addTearDown(transport.close);
    final api = ApiClient(
      client: transport,
      baseUrl: base,
      timeout: const Duration(milliseconds: 20),
      comicTimeout: const Duration(milliseconds: 250),
    );
    expect((await api.comicImages('chapter')).single.url, '$base/src/page.jpg');
  });

  for (final stallsBody in [false, true]) {
    test(
      'comic timeout aborts stalled ${stallsBody ? 'body' : 'headers'} and keeps the client usable',
      () async {
        final transport = _AbortAwareMediaClient(stallsBody: stallsBody);
        addTearDown(transport.close);
        final api = ApiClient(
          client: transport,
          baseUrl: base,
          comicTimeout: const Duration(milliseconds: 20),
        );
        await expectLater(
          api.comicImages('stalled'),
          throwsA(isA<TimeoutException>()),
        );
        await transport.aborted.future.timeout(const Duration(seconds: 1));
        expect(await api.search('healthy'), {'code': 200});
      },
    );
  }
}

http.Response _json(Object? body, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

class _AbortAwareMediaClient extends http.BaseClient {
  _AbortAwareMediaClient({required this.stallsBody});

  final bool stallsBody;
  final aborted = Completer<void>();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    // The v1 routes carry the item id in the path, not as a query parameter.
    final segments = request.url.pathSegments;
    if (segments.isEmpty || segments.last != 'stalled') {
      return Future.value(
        http.StreamedResponse(Stream.value(utf8.encode('{"code":200}')), 200),
      );
    }
    final pending = Completer<http.StreamedResponse>();
    final body = StreamController<List<int>>();
    if (stallsBody) pending.complete(http.StreamedResponse(body.stream, 200));
    (request as http.AbortableRequest).abortTrigger!.then((_) {
      aborted.complete();
      final error = http.RequestAbortedException(request.url);
      if (stallsBody) {
        body.addError(error);
        body.close().ignore();
      } else {
        pending.completeError(error);
        body.close().ignore();
      }
    });
    return pending.future;
  }
}
