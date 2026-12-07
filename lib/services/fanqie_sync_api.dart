import 'dart:convert';

import 'package:http/http.dart' as http;

/// Write-capable client for the fanqienovel.com web account endpoints.
///
/// The Rust core only exposes a read-only whitelist, so these requests go
/// straight from Dart to the web domain with the user's own web-login cookie.
/// Request shapes follow hesan1232/fanqie.koplugin (fanqie/store.lua,
/// fanqie/client.lua), which has used them against real accounts:
///
/// * `POST /reading/bookapi/bookshelf/add/v:version?…` (literal `v:version`,
///   no trailing slash) with `identify_data` + `add_book_source = 0`;
/// * `POST /reading/bookapi/bookshelf/delete/v:version?…`;
/// * `GET  /reading/bookapi/bookshelf/check/v:version/?book_id=` → `data` 1/0;
/// * `GET  /api/reader/book/progress` → `data[]` of `{book_id, item_id,
///   read_timestamp (unix seconds), read_progress}`;
/// * `POST /api/reader/book/update_progress` with `book_id`, `item_id`,
///   `read_progress` (0..1 within the chapter), `index` (0-based chapter,
///   advisory only), `read_timestamp` (unix seconds as a string),
///   `genre_type = 0`.
class FanqieSyncApi {
  FanqieSyncApi({http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  static const origin = 'https://fanqienovel.com';
  static const userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
  static const _shelfQuery =
      'aid=1967&iid=0&version_code=57700&update_version_code=57700';
  static const _timeout = Duration(seconds: 20);
  static final _bookId = RegExp(r'^[1-9][0-9]{0,19}$');

  final http.Client _client;
  final bool _ownsClient;

  void close() {
    if (_ownsClient) _client.close();
  }

  static bool isValidId(String id) => _bookId.hasMatch(id);

  Future<void> shelfAdd(
    String cookie,
    String bookId, {
    int? modifyTimeMs,
  }) async => _post(
    cookie,
    '$origin/reading/bookapi/bookshelf/add/v:version?$_shelfQuery',
    {
      'identify_data': [
        {
          'asterisked': false,
          'modify_time': modifyTimeMs ?? DateTime.now().millisecondsSinceEpoch,
          'book_type': 0,
          'book_id': _checked(bookId),
        },
      ],
      'add_book_source': 0,
    },
  );

  Future<void> shelfRemove(String cookie, String bookId) async => _post(
    cookie,
    '$origin/reading/bookapi/bookshelf/delete/v:version?$_shelfQuery',
    {
      'identify_data': [
        {'book_id': _checked(bookId)},
      ],
    },
  );

  Future<bool> shelfContains(String cookie, String bookId) async {
    final data = await _get(
      cookie,
      '$origin/reading/bookapi/bookshelf/check/v:version/'
      '?$_shelfQuery&book_id=${_checked(bookId)}',
    );
    return data['data']?.toString() == '1';
  }

  Future<void> uploadProgress(
    String cookie, {
    required String bookId,
    required String itemId,
    required int index,
    required double chapterProgress,
    required int readTimestampSeconds,
  }) async => _post(cookie, '$origin/api/reader/book/update_progress', {
    'book_id': _checked(bookId),
    'item_id': _checked(itemId),
    'read_progress': chapterProgress.isFinite
        ? chapterProgress.clamp(0.0, 1.0)
        : 0.0,
    'index': index < 0 ? 0 : index,
    'read_timestamp': '$readTimestampSeconds',
    'genre_type': 0,
  });

  /// The whole account shelf: `data.book_shelf_info[]`. Deleted rows are
  /// dropped. Every book type is returned; callers filter novels.
  Future<List<FanqieShelfBook>> fetchShelf(String cookie) async {
    final data = await _get(
      cookie,
      '$origin/reading/bookapi/bookshelf/info/v:version/?$_shelfQuery',
    );
    final body = data['data'];
    final list = body is Map
        ? (body['book_shelf_info'] ?? body['bookShelfInfo'])
        : body;
    if (list is! List) {
      throw const FanqieSyncException('番茄书架响应格式不受支持');
    }
    return [
      for (final raw in list)
        if (raw is Map) ?FanqieShelfBook.tryParse(raw),
    ];
  }

  /// Title, author and cover for books on the account shelf. `item_id` picks
  /// the chapter the response describes; "0" means the first chapter. Only
  /// books that are on the shelf come back.
  Future<Map<String, FanqieBookDetail>> fetchDetails(
    String cookie,
    Map<String, String> itemIdByBook,
  ) async {
    final result = <String, FanqieBookDetail>{};
    final ids = itemIdByBook.keys.where(isValidId).toList();
    for (var start = 0; start < ids.length; start += 100) {
      final chunk = ids.sublist(start, (start + 100).clamp(0, ids.length));
      final data = await _post(cookie, '$origin/api/bookshelf/multidetail', {
        'books': [
          for (final id in chunk)
            {'book_id': id, 'item_id': itemIdByBook[id] ?? '0'},
        ],
      });
      final body = data['data'];
      final list = body is Map ? body['detail_list'] : null;
      if (list is! List) continue;
      for (final raw in list) {
        if (raw is! Map) continue;
        final detail = FanqieBookDetail.tryParse(raw);
        if (detail != null) result[detail.bookId] = detail;
      }
    }
    return result;
  }

  Future<List<FanqieRemoteProgress>> fetchProgress(String cookie) async {
    final data = await _get(cookie, '$origin/api/reader/book/progress');
    final list = data['data'];
    if (list is! List) {
      throw const FanqieSyncException('番茄进度响应格式不受支持');
    }
    return [
      for (final raw in list)
        if (raw is Map) ?FanqieRemoteProgress.tryParse(raw),
    ];
  }

  String _checked(String id) {
    if (!isValidId(id)) throw FanqieSyncException('无效的番茄 ID：$id');
    return id;
  }

  Map<String, String> _headers(String cookie, {bool json = false}) => {
    'Cookie': cookie,
    'User-Agent': userAgent,
    'Referer': '$origin/',
    'Accept': 'application/json, text/plain, */*',
    if (json) ...{
      'Content-Type': 'application/json;charset=UTF-8',
      'Origin': origin,
    },
  };

  Future<Map<String, dynamic>> _get(String cookie, String url) async {
    final response = await _client
        .get(Uri.parse(url), headers: _headers(cookie))
        .timeout(_timeout);
    return _decode(response);
  }

  Future<Map<String, dynamic>> _post(
    String cookie,
    String url,
    Map<String, dynamic> body,
  ) async {
    final response = await _client
        .post(
          Uri.parse(url),
          headers: _headers(cookie, json: true),
          body: jsonEncode(body),
        )
        .timeout(_timeout);
    return _decode(response);
  }

  Map<String, dynamic> _decode(http.Response response) {
    Object? data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      data = null;
    }
    final map = data is Map<String, dynamic> ? data : null;
    final code = map?['code'] ?? map?['errCode'] ?? map?['errcode'];
    final message = (map?['message'] ?? map?['errMsg'] ?? map?['msg'] ?? '')
        .toString();
    if (response.statusCode == 401 ||
        response.statusCode == 403 ||
        _authCodes.contains(code?.toString()) ||
        message.contains('登录') ||
        message.toLowerCase().contains('login') ||
        message.contains('无用户信息')) {
      throw FanqieAuthExpired(
        message.isEmpty ? '番茄登录已失效，请重新登录' : '番茄登录已失效：$message',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw FanqieSyncException('番茄接口 HTTP ${response.statusCode}');
    }
    if (map == null) throw const FanqieSyncException('番茄接口返回的不是 JSON');
    if (code?.toString() != '0') {
      throw FanqieSyncException(
        '番茄接口拒绝：code=$code${message.isEmpty ? '' : ' $message'}',
      );
    }
    return map;
  }

  /// 101108 = 无用户信息 (no session); -1 is what multidetail returns without
  /// a cookie.
  static const _authCodes = {'101108', '-1'};
}

class FanqieRemoteProgress {
  const FanqieRemoteProgress({
    required this.bookId,
    required this.itemId,
    required this.readTimestampSeconds,
  });

  final String bookId;
  final String itemId;
  final int readTimestampSeconds;

  static FanqieRemoteProgress? tryParse(Map<dynamic, dynamic> raw) {
    final bookId = (raw['book_id_str'] ?? raw['book_id'])?.toString() ?? '';
    final itemId = (raw['item_id_str'] ?? raw['item_id'])?.toString() ?? '';
    final ts = int.tryParse(raw['read_timestamp']?.toString() ?? '') ?? 0;
    if (!FanqieSyncApi.isValidId(bookId) ||
        !FanqieSyncApi.isValidId(itemId) ||
        ts <= 0) {
      return null;
    }
    // Some responses carry milliseconds; normalise to seconds.
    return FanqieRemoteProgress(
      bookId: bookId,
      itemId: itemId,
      readTimestampSeconds: ts > 100000000000 ? ts ~/ 1000 : ts,
    );
  }
}

class FanqieSyncException implements Exception {
  const FanqieSyncException(this.message);
  final String message;
  @override
  String toString() => message;
}

class FanqieAuthExpired extends FanqieSyncException {
  const FanqieAuthExpired(super.message);
}

class FanqieShelfBook {
  const FanqieShelfBook({
    required this.bookId,
    required this.bookType,
    required this.addedAtMs,
  });

  final String bookId;

  /// 0 = novel. Other values are comics, audio and so on.
  final int bookType;
  final int addedAtMs;

  bool get isNovel => bookType == 0;

  static FanqieShelfBook? tryParse(Map<dynamic, dynamic> raw) {
    final bookId = (raw['book_id_str'] ?? raw['book_id'])?.toString() ?? '';
    if (!FanqieSyncApi.isValidId(bookId)) return null;
    if (raw['is_delete'] == true || raw['is_delete'] == 1) return null;
    final type = int.tryParse(raw['book_type']?.toString() ?? '') ?? 0;
    final added = int.tryParse(raw['add_shelf_time']?.toString() ?? '') ?? 0;
    return FanqieShelfBook(
      bookId: bookId,
      bookType: type,
      addedAtMs: added <= 0
          ? 0
          : added > 100000000000
          ? added
          : added * 1000,
    );
  }
}

class FanqieBookDetail {
  const FanqieBookDetail({
    required this.bookId,
    required this.title,
    required this.author,
    required this.cover,
  });

  final String bookId;
  final String title;
  final String author;
  final String cover;

  static FanqieBookDetail? tryParse(Map<dynamic, dynamic> raw) {
    final bookId = (raw['book_id_str'] ?? raw['book_id'])?.toString() ?? '';
    if (!FanqieSyncApi.isValidId(bookId)) return null;
    String text(List<String> keys) {
      for (final key in keys) {
        final value = raw[key];
        if (value is String && value.isNotEmpty && value.length <= 1024) {
          return value;
        }
      }
      return '';
    }

    return FanqieBookDetail(
      bookId: bookId,
      title: text(['book_name', 'title', 'name']),
      author: text(['author', 'author_name']),
      cover: stableCover(text(['thumb_url', 'thumb_uri', 'cover_uri'])),
    );
  }

  /// Signed `x-expires` cover URLs die the next day; rewrite to the unsigned
  /// mobile CDN path, as fanqie.koplugin does.
  static String stableCover(String thumb) {
    if (thumb.isEmpty) return '';
    final path = RegExp(
      r'(novel-(?:pic|static)/[^~?#]+)',
    ).firstMatch(thumb)?.group(1);
    if (path == null) {
      return thumb.startsWith('https://') || thumb.startsWith('http://')
          ? thumb
          : '';
    }
    return 'https://p6-novel.byteimg.com/$path~tplv-shrink:320:0.image';
  }
}
