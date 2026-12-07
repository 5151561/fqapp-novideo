import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/app/providers.dart';
import 'package:fqapp/data/services/api/api_services.dart';
import 'package:fqapp/services/api_client.dart';
import 'package:fqapp/services/backend_transport.dart';

typedef _RecordedRequest = ({
  String method,
  Uri url,
  Uint8List? body,
  BackendRequest? request,
});

class _FakeBackendTransport implements BackendTransport {
  _FakeBackendTransport(this._handler);

  final BackendResponse Function(_RecordedRequest recorded) _handler;
  final List<_RecordedRequest> requests = [];

  @override
  String get baseUrl => 'http://127.0.0.1:9999';

  @override
  String get capability => 'cap-token';

  @override
  Future<BackendResponse> send(
    String method,
    Uri url, {
    Uint8List? body,
    Duration? timeout,
    BackendRequest? request,
  }) async {
    if (request != null && request.isCancelled) {
      throw BackendRequestAborted('请求已取消');
    }
    final recorded = (
      method: method,
      url: url,
      body: body,
      request: request,
    );
    requests.add(recorded);
    return _handler(recorded);
  }

  @override
  Future<void> close() async {}
}

BackendResponse _jsonResponse(Map<String, dynamic> payload, {int status = 200}) {
  return BackendResponse(
    status,
    Uint8List.fromList(utf8.encode(jsonEncode(payload))),
    'application/json',
  );
}

void main() {
  group('Domain API services via fake BackendTransport', () {
    test('CatalogApiService routes homepage, detail, ranks, UGC, and Shuqi cleanly', () async {
      final transport = _FakeBackendTransport((req) {
        final path = req.url.path;
        if (path == '/api/v1/recommend/homepage') {
          return _jsonResponse({
            'code': 0,
            'data': {
              'tab_item': [
                {
                  'tab_type': 2,
                  'title': '推荐',
                  'next_offset': 20,
                  'session_id': 'sess-home',
                  'data': [
                    {'book_id': '101', 'book_name': '墨水屏指南'},
                  ],
                },
              ],
            },
          });
        }
        if (path == '/api/v1/books/101/detail') {
          return _jsonResponse({
            'code': 0,
            'data': {'book_id': '101', 'book_name': '墨水屏指南'},
          });
        }
        if (path == '/api/v1/recommend/ugc-stories') {
          return _jsonResponse({
            'code': 0,
            'data': {
              'has_more': false,
              'next_offset': 10,
              'session_id': 'ugc-s1',
              'items': <dynamic>[],
            },
          });
        }
        if (path == '/api/v1/shuqi/book') {
          return _jsonResponse({
            'code': 200,
            'data': {'book_id': 'sq-1', 'chapter_count': 42},
          });
        }
        return _jsonResponse({'code': 0, 'data': <dynamic, dynamic>{}});
      });

      final client = ApiTransportClient(transport: transport);
      final catalog = CatalogApiService(client);

      final home = await catalog.homepagePage(tabType: 2, offset: 0);
      expect(home.items.single.id, '101');
      expect(home.nextOffset, 20);
      expect(home.sessionId, 'sess-home');

      final rawDetail = await catalog.detail('101');
      expect((rawDetail['data'] as Map)['book_name'], '墨水屏指南');

      final ugc = await catalog.ugcStories(offset: 0, sessionId: 's0');
      expect(ugc.sessionId, 'ugc-s1');

      final shuqi = await catalog.shuqiBook('sq-1');
      expect((shuqi['data'] as Map)['chapter_count'], 42);

      expect(
        transport.requests.map((r) => '${r.method} ${r.url.path}').toList(),
        [
          'GET /api/v1/recommend/homepage',
          'GET /api/v1/books/101/detail',
          'GET /api/v1/recommend/ugc-stories',
          'GET /api/v1/shuqi/book',
        ],
      );
    });

    test('SearchApiService routes search, tabs, cue, suggest, hot, and Shuqi search', () async {
      final transport = _FakeBackendTransport((req) {
        final path = req.url.path;
        if (path == '/api/v1/search') {
          return _jsonResponse({
            'code': 0,
            'data': {
              'search_tabs': [
                {
                  'title': '小说',
                  'data': [
                    {'book_id': '202', 'book_name': '测试小说'},
                  ],
                },
              ],
            },
          });
        }
        if (path == '/api/v1/search/suggest') {
          return _jsonResponse({
            'code': 0,
            'data': {
              'query_result': ['墨水', '墨水屏'],
            },
          });
        }
        if (path == '/api/v1/search/hot') {
          return _jsonResponse({
            'code': 0,
            'data': [
              {
                'search_tag_data': [
                  {'tag_title': '热搜一'},
                ],
              },
            ],
          });
        }
        if (path == '/api/v1/shuqi/search') {
          return _jsonResponse({
            'code': 200,
            'data': {'items': <dynamic>[]},
          });
        }
        return _jsonResponse({'code': 0, 'data': <dynamic, dynamic>{}});
      });

      final search = SearchApiService(ApiTransportClient(transport: transport));

      final tabs = await search.searchTabs('墨水', page: 1);
      expect(tabs.single.items.single.title, '测试小说');

      final suggestions = await search.searchSuggestions('墨水');
      expect(suggestions.map((s) => s.text).toList(), ['墨水', '墨水屏']);

      final hot = await search.hotSearch();
      expect(hot.isEmpty, isFalse);

      final shuqi = await search.shuqiSearch('墨水');
      expect(shuqi['code'], 200);

      expect(
        transport.requests.map((r) => '${r.method} ${r.url.path}').toList(),
        [
          'GET /api/v1/search',
          'GET /api/v1/search/suggest',
          'GET /api/v1/search/hot',
          'GET /api/v1/shuqi/search',
        ],
      );
    });

    test('ReaderApiService routes directory, chapter text, comic images, and comments', () async {
      final transport = _FakeBackendTransport((req) {
        final path = req.url.path;
        if (path == '/api/v1/books/303/directory') {
          return _jsonResponse({
            'code': 0,
            'data': {
              'item_data_list': [
                {'item_id': 'ch1', 'title': '第一章', 'version': 'v1'},
              ],
            },
          });
        }
        if (path == '/api/v1/chapters/ch1') {
          return _jsonResponse({
            'code': 0,
            'data': {'content': '<p>正文第一段</p>'},
          });
        }
        if (path == '/api/v1/manga/m1') {
          return _jsonResponse({
            'code': 0,
            'data': {
              'images': ['/src/p1.jpg'],
            },
          });
        }
        if (path == '/api/v1/comments/cm1/replies') {
          return _jsonResponse({
            'code': 0,
            'data': {
              'reply_list': <dynamic>[],
              'comment_list_info': {'total': 0},
            },
          });
        }
        return _jsonResponse({'code': 0, 'data': <dynamic, dynamic>{}});
      });

      final client = ApiTransportClient(transport: transport);
      final reader = ReaderApiService(client);

      final volumes = await reader.directoryChapters('303');
      expect(volumes.single.single.itemId, 'ch1');

      final text = await reader.contentText('ch1');
      expect(text, contains('正文第一段'));

      final images = await reader.comicImages('m1', bookId: '303');
      expect(
        images.single.url,
        'http://127.0.0.1:9999/_session/cap-token/src/p1.jpg',
      );

      final replies = await reader.commentReplies(
        '303',
        'cm1',
        groupId: '303',
      );
      expect(replies.isEmpty, isTrue);

      expect(
        transport.requests.map((r) => '${r.method} ${r.url.path}').toList(),
        [
          'GET /api/v1/books/303/directory',
          'GET /api/v1/chapters/ch1',
          'GET /api/v1/manga/m1',
          'POST /api/v1/comments/cm1/replies',
        ],
      );
    });

    test('FanqieAccountApiService sends POST JSON bodies and GET metadata', () async {
      final transport = _FakeBackendTransport((req) {
        return _jsonResponse({'code': 0, 'data': {'ok': true}});
      });

      final account = FanqieAccountApiService(
        ApiTransportClient(transport: transport),
      );

      await account.fanqieLibraryResource(
        cookie: 'sid=abc',
        resource: 'bookshelf',
        offset: 10,
      );
      await account.fanqieBookMetadata('999');
      await account.fanqieHistoryPage(
        cookie: 'sid=abc',
        offset: 0,
        lastMinReadTimestampMs: 123456,
        firstLoad: true,
      );

      expect(transport.requests, hasLength(3));
      expect(transport.requests[0].method, 'POST');
      expect(transport.requests[0].url.path, '/api/v1/account/fanqie/library');
      final libraryBody =
          jsonDecode(utf8.decode(transport.requests[0].body!)) as Map;
      expect(libraryBody['cookie'], 'sid=abc');
      expect(libraryBody['resource'], 'bookshelf');
      expect(libraryBody['offset'], 10);

      expect(transport.requests[1].method, 'GET');
      expect(transport.requests[1].url.path, '/api/v1/books/999/detail');

      expect(transport.requests[2].method, 'POST');
      expect(transport.requests[2].url.path, '/api/v1/account/fanqie/history');
      final historyBody =
          jsonDecode(utf8.decode(transport.requests[2].body!)) as Map;
      expect(historyBody['cookie'], 'sid=abc');
      expect(historyBody['is_first_load'], isTrue);
      expect(historyBody['last_min_read_timestamp_ms'], 123456);
    });
  });

  group('Riverpod DI wiring for domain API services', () {
    test('default ProviderContainer resolves all 4 domain API services', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        container.read(apiTransportClientProvider),
        same(ApiClient.instance.transportClient),
      );
      expect(container.read(catalogApiServiceProvider), isA<CatalogApiService>());
      expect(container.read(searchApiServiceProvider), isA<SearchApiService>());
      expect(container.read(readerApiServiceProvider), isA<ReaderApiService>());
      expect(
        container.read(fanqieAccountApiServiceProvider),
        isA<FanqieAccountApiService>(),
      );
    });

    test(
      'overriding apiTransportClientProvider injects fake transport into all domain services and CatalogRepository',
      () async {
        final transport = _FakeBackendTransport((req) {
          if (req.url.path == '/health') {
            return BackendResponse(200, Uint8List(0), 'text/plain');
          }
          if (req.url.path == '/api/v1/books/777/detail') {
            return _jsonResponse({
              'code': 0,
              'data': {'book_id': '777', 'book_name': '注入验证'},
            });
          }
          if (req.url.path == '/api/v1/search/suggest') {
            return _jsonResponse({
              'code': 0,
              'data': {
                'query_result': ['提示词'],
              },
            });
          }
          if (req.url.path == '/api/v1/chapters/c777') {
            return _jsonResponse({
              'code': 0,
              'data': {'content': '第一章正文'},
            });
          }
          return _jsonResponse({'code': 0, 'data': <dynamic, dynamic>{}});
        });

        final fakeTransportClient = ApiTransportClient(transport: transport);
        final container = ProviderContainer(
          overrides: [
            apiTransportClientProvider.overrideWithValue(fakeTransportClient),
          ],
        );
        addTearDown(container.dispose);

        final repo = container.read(catalogRepositoryProvider);
        expect(await repo.health(), isTrue);

        final detail = await repo.detailRaw('777');
        expect((detail['data'] as Map)['book_name'], '注入验证');

        final suggestions = await repo.searchSuggestions('提示');
        expect(suggestions.single.text, '提示词');

        final text = await repo.contentText('c777');
        expect(text, '第一章正文');

        final accountRes = await container
            .read(fanqieAccountApiServiceProvider)
            .fanqieBookMetadata('777');
        expect((accountRes['data'] as Map)['book_id'], '777');

        // Cancellation propagates from CatalogRepository through ApiTransportClient
        // to the fake BackendTransport.
        final cancelToken = BackendRequest();
        await repo.withCancellation(cancelToken, () => repo.detailRaw('777'));
        expect(transport.requests.last.request, same(cancelToken));
      },
    );
  });
}
