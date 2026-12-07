import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/services/fanqie_sync_api.dart';
import 'package:fqapp/services/fanqie_sync_service.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _cookie = 'sessionid=abc; sid_tt=abc';
const _book = '7000000000000000001';
const _ch1 = '7100000000000000001';
const _ch2 = '7100000000000000002';
const _ch3 = '7100000000000000003';

http.Response _ok([Object? data]) => http.Response(
  jsonEncode({'code': 0, 'message': 'SUCCESS', 'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);

Chapter _chapter(String id, String title) =>
    Chapter(itemId: id, title: title, volumeName: '');

void main() {
  group('FanqieSyncApi', () {
    test('shelf add matches the koplugin request shape', () async {
      late http.Request seen;
      final api = FanqieSyncApi(
        client: MockClient((request) async {
          seen = request;
          return _ok();
        }),
      );
      await api.shelfAdd(_cookie, _book, modifyTimeMs: 1234);
      expect(
        seen.url.toString(),
        'https://fanqienovel.com/reading/bookapi/bookshelf/add/v:version'
        '?aid=1967&iid=0&version_code=57700&update_version_code=57700',
      );
      expect(seen.method, 'POST');
      expect(seen.headers['Cookie'], _cookie);
      expect(seen.headers['Origin'], 'https://fanqienovel.com');
      expect(seen.headers['Referer'], 'https://fanqienovel.com/');
      expect(jsonDecode(seen.body), {
        'identify_data': [
          {
            'asterisked': false,
            'modify_time': 1234,
            'book_type': 0,
            'book_id': _book,
          },
        ],
        'add_book_source': 0,
      });
    });

    test('shelf delete and progress upload bodies', () async {
      final seen = <http.Request>[];
      final api = FanqieSyncApi(
        client: MockClient((request) async {
          seen.add(request);
          return _ok();
        }),
      );
      await api.shelfRemove(_cookie, _book);
      await api.uploadProgress(
        _cookie,
        bookId: _book,
        itemId: _ch2,
        index: 1,
        chapterProgress: 0.5,
        readTimestampSeconds: 1700000000,
      );
      expect(seen[0].url.path, '/reading/bookapi/bookshelf/delete/v:version');
      expect(jsonDecode(seen[0].body), {
        'identify_data': [
          {'book_id': _book},
        ],
      });
      expect(seen[1].url.path, '/api/reader/book/update_progress');
      expect(jsonDecode(seen[1].body), {
        'book_id': _book,
        'item_id': _ch2,
        'read_progress': 0.5,
        'index': 1,
        'read_timestamp': '1700000000',
        'genre_type': 0,
      });
    });

    test('无用户信息 is an auth failure, other codes are plain errors', () async {
      var body = {'code': 101108, 'message': '无用户信息'};
      final api = FanqieSyncApi(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode(body),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        ),
      );
      await expectLater(
        api.shelfRemove(_cookie, _book),
        throwsA(isA<FanqieAuthExpired>()),
      );
      body = {'code': 100103, 'message': 'book_id 无效'};
      await expectLater(
        api.shelfRemove(_cookie, _book),
        throwsA(
          allOf(isA<FanqieSyncException>(), isNot(isA<FanqieAuthExpired>())),
        ),
      );
    });

    test('rejects non-numeric ids before any request', () async {
      var calls = 0;
      final api = FanqieSyncApi(
        client: MockClient((_) async {
          calls++;
          return _ok();
        }),
      );
      await expectLater(
        api.shelfAdd(_cookie, 'local_abc'),
        throwsA(isA<FanqieSyncException>()),
      );
      expect(calls, 0);
    });

    test('progress list parsing normalises milliseconds', () async {
      final api = FanqieSyncApi(
        client: MockClient(
          (_) async => _ok([
            {'book_id': _book, 'item_id': _ch1, 'read_timestamp': 1700000000},
            {
              'book_id': '7000000000000000002',
              'item_id': _ch2,
              'read_timestamp': '1700000000123',
            },
            {'book_id': 'x', 'item_id': _ch2, 'read_timestamp': 1},
          ]),
        ),
      );
      final list = await api.fetchProgress(_cookie);
      expect(list, hasLength(2));
      expect(list[0].readTimestampSeconds, 1700000000);
      expect(list[1].readTimestampSeconds, 1700000000);
    });

    test('close() does not close an injected http.Client', () {
      final spy = _SpyHttpClient();
      final api = FanqieSyncApi(client: spy);
      api.close();
      expect(spy.closed, isFalse);
    });

    test('close() closes an owned default http.Client cleanly', () {
      final api = FanqieSyncApi();
      expect(api.close, returnsNormally);
    });
  });

  group('progressFromHistory', () {
    Map<String, dynamic> entry([Map<String, dynamic> extra = const {}]) => {
      'id': _book,
      'kind': 'book',
      'bookId': _book,
      'chapterId': _ch2,
      'episode': 1,
      'chapterCount': 4,
      'progress': (1 + 0.25) / 4,
      'time': 1700000000999,
      ...extra,
    };

    test('turns the whole-book fraction into an in-chapter fraction', () {
      final p = FanqieSync.progressFromHistory(entry())!;
      expect(p.bookId, _book);
      expect(p.itemId, _ch2);
      expect(p.index, 1);
      expect(p.chapterProgress, closeTo(0.25, 1e-9));
      expect(p.timeMs, 1700000000999);
    });

    test('ignores everything that is not a 番茄 novel', () {
      expect(FanqieSync.progressFromHistory(entry({'kind': 'manga'})), isNull);
      expect(
        FanqieSync.progressFromHistory(
          entry({'contentId': '123', 'source': 'shuqi', 'id': 'shuqi:123'}),
        ),
        isNull,
      );
      expect(
        FanqieSync.progressFromHistory(
          entry({'id': 'local_1', 'bookId': 'local_1'}),
        ),
        isNull,
      );
      expect(
        FanqieSync.progressFromHistory(entry({'chapterId': 'c-1'})),
        isNull,
      );
    });
  });

  group('FanqieSync', () {
    late List<http.Request> requests;
    late List<Object?> progressData;
    late Map<String, Map<String, dynamic>> history;
    late List<List<Map<String, dynamic>>> merged;
    late List<Object?> remoteShelfData;
    late List<Object?> detailData;
    late _FakeShelf localShelf;
    late int directoryCalls;
    late FanqieSync sync;

    Future<FanqieSync> create({
      bool? progress = true,
      bool? shelf = true,
      bool linked = true,
      String? cookie = _cookie,
    }) async {
      SharedPreferences.setMockInitialValues({
        FanqieSync.progressEnabledKey: ?progress,
        FanqieSync.shelfEnabledKey: ?shelf,
        FanqieSync.linkedKey: linked,
      });
      final s = FanqieSync(
        api: FanqieSyncApi(
          client: MockClient((request) async {
            requests.add(request);
            if (request.url.path == '/api/reader/book/progress') {
              return _ok(progressData);
            }
            if (request.url.path ==
                '/reading/bookapi/bookshelf/info/v:version/') {
              return _ok({'book_shelf_info': remoteShelfData});
            }
            if (request.url.path == '/api/bookshelf/multidetail') {
              return _ok({'detail_list': detailData});
            }
            return _ok();
          }),
        ),
        sessionCookie: () async => cookie,
        historyEntry: (id) async => history[id],
        mergeHistory: (records) async {
          merged.add(records);
          return records.length;
        },
        directory: (_) async {
          directoryCalls++;
          return [
            _chapter(_ch1, '一'),
            _chapter(_ch2, '二'),
            _chapter(_ch3, '三'),
          ];
        },
        shelf: localShelf,
      );
      await s.init(observeLifecycle: false);
      return s;
    }

    setUp(() {
      requests = [];
      progressData = [];
      history = {};
      merged = [];
      remoteShelfData = [];
      detailData = [];
      localShelf = _FakeShelf();
      directoryCalls = 0;
    });

    tearDown(() => sync.dispose());

    Map<String, dynamic> readerEntry(String chapterId, int episode) => {
      'id': _book,
      'kind': 'book',
      'bookId': _book,
      'chapterId': chapterId,
      'episode': episode,
      'chapterCount': 3,
      'progress': (episode + 0.5) / 3,
      'time': 1700000100000,
    };

    test('reading sends nothing; leaving the book uploads once', () async {
      sync = await create();
      sync.recordProgress(readerEntry(_ch1, 0));
      sync.recordProgress(readerEntry(_ch2, 1)); // chapter change
      sync.recordProgress(readerEntry(_ch2, 1)); // page turn
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(requests, isEmpty);
      expect(sync.pendingProgress.keys, [_book]);
      // What the reader's dispose triggers.
      await sync.flush();
      final uploads = requests
          .where((r) => r.url.path == '/api/reader/book/update_progress')
          .toList();
      expect(uploads, hasLength(1));
      final body = jsonDecode(uploads.single.body) as Map;
      expect(body['item_id'], _ch2);
      expect(body['read_timestamp'], '1700000100');
      expect(body['read_progress'], closeTo(0.5, 1e-9));
      expect(sync.pendingProgress, isEmpty);
    });

    test('no cookie keeps the queue and uploads nothing', () async {
      sync = await create(cookie: null);
      sync.recordProgress(readerEntry(_ch2, 1));
      await sync.flush();
      expect(requests, isEmpty);
      expect(sync.pendingProgress.keys, [_book]);
      expect(sync.status.value.loggedIn, isFalse);
    });

    test('disabled progress sync records nothing', () async {
      sync = await create(progress: false);
      sync.recordProgress(readerEntry(_ch2, 1));
      await sync.flush();
      expect(requests, isEmpty);
      expect(sync.pendingProgress, isEmpty);
    });

    test('shelf mirrors only 番茄 novels', () async {
      sync = await create();
      MediaItem item(String id, {String kind = 'book', String? source}) =>
          MediaItem(
            id: id,
            title: 't',
            cover: '',
            author: '',
            badge: '',
            ep: '',
            kind: kind,
            source: source ?? 'fanqie',
          );
      sync.shelfChanged(item(_book), onShelf: true);
      sync.shelfChanged(item('123', source: 'shuqi'), onShelf: true);
      sync.shelfChanged(
        item('7000000000000000009', kind: 'video'),
        onShelf: true,
      );
      sync.shelfChanged(item('local_x'), onShelf: false);
      await sync.flush();
      expect(requests.map((r) => r.url.path), [
        '/reading/bookapi/bookshelf/add/v:version',
      ]);
    });

    test('pull applies only newer remote chapters of local books', () async {
      sync = await create();
      history = {
        // newer remote, different chapter → applied
        _book: {
          'id': _book,
          'kind': 'book',
          'title': '书',
          'chapterId': _ch1,
          'time': 1700000000000,
        },
        // same chapter → keep the local in-chapter offset
        '7000000000000000002': {
          'id': '7000000000000000002',
          'kind': 'book',
          'chapterId': _ch2,
          'time': 1,
        },
        // local is newer → skipped
        '7000000000000000003': {
          'id': '7000000000000000003',
          'kind': 'book',
          'chapterId': _ch1,
          'time': 1800000000000,
        },
      };
      progressData = [
        {'book_id': _book, 'item_id': _ch3, 'read_timestamp': 1700000500},
        {
          'book_id': '7000000000000000002',
          'item_id': _ch2,
          'read_timestamp': 1700000500,
        },
        {
          'book_id': '7000000000000000003',
          'item_id': _ch3,
          'read_timestamp': 1700000500,
        },
        // not in local history → left to the full importer
        {
          'book_id': '7000000000000000004',
          'item_id': _ch3,
          'read_timestamp': 1700000500,
        },
      ];
      final applied = await sync.pull(force: true);
      expect(applied!.progressUpdated, 1);
      final record = merged.single.single;
      expect(record['id'], _book);
      expect(record['chapterId'], _ch3);
      expect(record['episode'], 2);
      expect(record['time'], 1700000500000);
      expect(record.containsKey('fanqieImported'), isFalse);
    });

    test('pull ignores the echo of our own upload', () async {
      sync = await create();
      sync.recordProgress(readerEntry(_ch2, 1));
      await sync.flush();
      history = {
        _book: {'id': _book, 'kind': 'book', 'chapterId': _ch1, 'time': 1},
      };
      progressData = [
        {'book_id': _book, 'item_id': _ch2, 'read_timestamp': 1900000000},
      ];
      expect((await sync.pull(force: true))!.progressUpdated, 0);
      expect(merged, isEmpty);
    });

    test('pull puts the 番茄 shelf straight onto the local shelf', () async {
      sync = await create();
      const comic = '7000000000000000005';
      const removedLocally = '7000000000000000006';
      remoteShelfData = [
        {'book_id': _book, 'book_type': 0, 'add_shelf_time': 1700000000},
        {'book_id': comic, 'book_type': 1},
        {'book_id': removedLocally, 'book_type': 0},
        {'book_id': '7000000000000000007', 'book_type': 0, 'is_delete': true},
      ];
      detailData = [
        {
          'book_id': _book,
          'book_name': '番茄书',
          'author': '作者',
          'thumb_url':
              'https://p9-novel-sign.byteimg.com/novel-pic/abc~tplv-resize:225:300.image?x-expires=1&x-signature=x',
        },
      ];
      progressData = [
        {'book_id': _book, 'item_id': _ch2, 'read_timestamp': 1700000500},
      ];
      // The user removed this one here; the removal has not reached 番茄 yet
      // and must win over the remote snapshot. The pull sends it first.
      localShelf.items[removedLocally] = _record(removedLocally);
      sync.shelfChanged(_record(removedLocally).item, onShelf: false);
      localShelf.items.remove(removedLocally);
      await Future<void>.delayed(Duration.zero);
      requests.clear();

      final result = await sync.pull(force: true);
      expect(result!.shelfAdded, 1);
      expect(result.shelfRemoved, 0);
      final added = localShelf.items[_book]!;
      expect(added.item.title, '番茄书');
      expect(added.item.author, '作者');
      expect(
        added.item.cover,
        'https://p6-novel.byteimg.com/novel-pic/abc~tplv-shrink:320:0.image',
      );
      expect(added.addedAt.millisecondsSinceEpoch, 1700000000000);
      expect(localShelf.items.containsKey(comic), isFalse);
      expect(localShelf.items.containsKey(removedLocally), isFalse);
      // A reading record for the new book, without a directory request.
      final record = merged.single.single;
      expect(record['id'], _book);
      expect(record['chapterId'], _ch2);
      expect(record['title'], '番茄书');
      expect(directoryCalls, 0);
      final detailBody = jsonDecode(
        requests
            .singleWhere((r) => r.url.path == '/api/bookshelf/multidetail')
            .body,
      );
      expect(detailBody, {
        'books': [
          {'book_id': _book, 'item_id': _ch2},
        ],
      });
    });

    test('a book removed on 番茄 leaves only if a pull saw it there', () async {
      sync = await create();
      const localOnly = '7000000000000000008';
      remoteShelfData = [
        {'book_id': _book, 'book_type': 0},
      ];
      localShelf.items[_book] = _record(_book);
      localShelf.items[localOnly] = _record(localOnly);
      await sync.pull(force: true);
      expect(localShelf.items.keys, containsAll([_book, localOnly]));
      // Removed on the account: it goes. The local-only book stays.
      remoteShelfData = [];
      final result = await sync.pull(force: true);
      expect(result!.shelfRemoved, 1);
      expect(localShelf.items.keys, [localOnly]);
      // Nothing new on the shelf: no detail request at all.
      expect(
        requests.where((r) => r.url.path == '/api/bookshelf/multidetail'),
        isEmpty,
      );
    });

    test('pull does not send reader positions', () async {
      sync = await create();
      sync.recordProgress(readerEntry(_ch2, 1));
      await sync.pull(force: true);
      expect(
        requests.where((r) => r.url.path == '/api/reader/book/update_progress'),
        isEmpty,
      );
      expect(sync.pendingProgress.keys, [_book]);
    });

    test('switches default to on once linked', () async {
      sync = await create(progress: null, shelf: null);
      expect(sync.progressEnabled, isTrue);
      expect(sync.shelfEnabled, isTrue);
      expect(sync.active, isTrue);
    });

    test('an unlinked device queues nothing and pulls nothing', () async {
      sync = await create(progress: null, shelf: null, linked: false);
      expect(sync.active, isFalse);
      sync.recordProgress(readerEntry(_ch2, 1));
      sync.shelfChanged(
        MediaItem(
          id: _book,
          title: '书',
          cover: '',
          author: '',
          badge: '',
          ep: '',
          kind: 'book',
          source: 'fanqie',
        ),
        onShelf: true,
      );
      expect(sync.pendingProgress, isEmpty);
      expect(sync.pendingShelf, isEmpty);
      expect(await sync.pull(force: true), isNull);
      expect(requests, isEmpty);
    });

    test(
      'a saved session found by refreshLoginState links the device',
      () async {
        sync = await create(linked: false);
        expect(await sync.refreshLoginState(), isTrue);
        expect(sync.linked, isTrue);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(FanqieSync.linkedKey), isTrue);
      },
    );

    test('no saved session leaves the device unlinked', () async {
      sync = await create(linked: false, cookie: null);
      expect(await sync.refreshLoginState(), isFalse);
      expect(sync.linked, isFalse);
      expect(sync.status.value.loggedIn, isFalse);
    });

    test('auth failure flags re-login and keeps the queue', () async {
      SharedPreferences.setMockInitialValues({
        FanqieSync.progressEnabledKey: true,
        FanqieSync.linkedKey: true,
      });
      sync = FanqieSync(
        api: FanqieSyncApi(
          client: MockClient(
            (_) async => http.Response(
              jsonEncode({'code': 101108, 'message': '无用户信息'}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            ),
          ),
        ),
        sessionCookie: () async => _cookie,
        historyEntry: (_) async => null,
        mergeHistory: (_) async => 0,
        directory: (_) async => const [],
      );
      await sync.init(observeLifecycle: false);
      sync.recordProgress(readerEntry(_ch2, 1));
      await sync.flush();
      expect(sync.status.value.needsLogin, isTrue);
      expect(sync.pendingProgress.keys, [_book]);
    });

    test('flushSoon debounces rapid calls into one upload', () {
      fakeAsync((async) {
        SharedPreferences.setMockInitialValues({
          FanqieSync.progressEnabledKey: true,
          FanqieSync.shelfEnabledKey: true,
          FanqieSync.linkedKey: true,
        });
        sync = FanqieSync(
          api: FanqieSyncApi(
            client: MockClient((request) async {
              requests.add(request);
              return _ok();
            }),
          ),
          sessionCookie: () async => _cookie,
          historyEntry: (_) async => null,
          mergeHistory: (_) async => 0,
          directory: (_) async => const [],
          shelf: localShelf,
        );
        sync.init(observeLifecycle: false);
        async.flushMicrotasks();

        sync.recordProgress(readerEntry(_ch1, 0));
        sync.flushSoon(const Duration(seconds: 1));
        async.elapse(const Duration(milliseconds: 500));
        expect(requests, isEmpty);

        // Calling flushSoon again resets the debounce timer.
        sync.recordProgress(readerEntry(_ch2, 1));
        sync.flushSoon(const Duration(seconds: 1));
        async.elapse(const Duration(milliseconds: 700));
        expect(requests, isEmpty);

        async.elapse(const Duration(milliseconds: 300));
        async.flushMicrotasks();
        final uploads = requests
            .where((r) => r.url.path == '/api/reader/book/update_progress')
            .toList();
        expect(uploads, hasLength(1));
        final body = jsonDecode(uploads.single.body) as Map;
        expect(body['item_id'], _ch2);
      });
    });

    test('dispose cancels pending flushSoon timer', () {
      fakeAsync((async) {
        SharedPreferences.setMockInitialValues({
          FanqieSync.progressEnabledKey: true,
          FanqieSync.shelfEnabledKey: true,
          FanqieSync.linkedKey: true,
        });
        sync = FanqieSync(
          api: FanqieSyncApi(
            client: MockClient((request) async {
              requests.add(request);
              return _ok();
            }),
          ),
          sessionCookie: () async => _cookie,
          historyEntry: (_) async => null,
          mergeHistory: (_) async => 0,
          directory: (_) async => const [],
          shelf: localShelf,
        );
        sync.init(observeLifecycle: false);
        async.flushMicrotasks();

        sync.recordProgress(readerEntry(_ch2, 1));
        sync.flushSoon(const Duration(seconds: 1));
        sync.dispose();

        async.elapse(const Duration(seconds: 5));
        async.flushMicrotasks();
        expect(requests, isEmpty);
      });
    });

    testWidgets('dispose cancels startup pull and flush timers cleanly', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        FanqieSync.progressEnabledKey: true,
        FanqieSync.shelfEnabledKey: true,
        FanqieSync.linkedKey: true,
        'fanqie_sync_pending_progress': jsonEncode({
          _book: {
            'bookId': _book,
            'itemId': _ch2,
            'index': 1,
            'progress': 0.5,
            'time': 1700000100000,
          },
        }),
      });
      sync = FanqieSync(
        api: FanqieSyncApi(
          client: MockClient((request) async {
            requests.add(request);
            return _ok();
          }),
        ),
        sessionCookie: () async => _cookie,
        historyEntry: (_) async => null,
        mergeHistory: (_) async => 0,
        directory: (_) async => const [],
        shelf: localShelf,
      );
      await sync.init(observeLifecycle: true);
      sync.flushSoon(const Duration(seconds: 2));
      sync.dispose();

      // Advance past both 8s startup pull and 10s startup flush timers.
      await tester.pump(const Duration(seconds: 15));
      expect(requests, isEmpty);
    });
  });
}

class _SpyHttpClient extends http.BaseClient {
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    throw UnimplementedError();
  }

  @override
  void close() {
    closed = true;
    super.close();
  }
}

ShelfRecord _record(String id) => ShelfRecord(
  item: MediaItem(
    id: id,
    title: '本地',
    cover: '',
    author: '',
    badge: '',
    ep: '',
    kind: 'book',
  ),
  addedAt: DateTime.fromMillisecondsSinceEpoch(1),
);

class _FakeShelf implements FanqieLocalShelf {
  final Map<String, ShelfRecord> items = {};

  @override
  bool get isReady => true;

  @override
  List<ShelfRecord> records() => items.values.toList();

  @override
  Future<void> add(List<ShelfRecord> records) async {
    for (final record in records) {
      items[record.item.id] = record;
    }
  }

  @override
  Future<void> remove(List<String> keys) async {
    items.removeWhere(
      (id, record) => keys.contains(ShelfStore.keyOf(record.item)),
    );
  }
}
