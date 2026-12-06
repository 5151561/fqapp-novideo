import 'dart:isolate';

import '../../../models/author_profile.dart';
import '../../../models/book_detail.dart';
import '../../../models/category_front.dart';
import '../../../models/home_cell.dart';
import '../../../models/homepage_page.dart';
import '../../../models/media_item.dart';
import '../../../models/rank.dart';
import '../../../models/ugc_story.dart';
import '../../../services/api_response_decoder.dart';
import 'api_transport_client.dart';

/// Stateless API service for bookstore homepage, ranks, categories, book
/// detail, author profile, UGC short stories, and Shuqi book/TOC/chapter routes.
class CatalogApiService {
  const CatalogApiService(this._transport);

  final ApiTransportClient _transport;

  /// Book detail, addressed through the v1 route.
  ///
  /// Kept as a plain envelope accessor (unlike [bookDetail], which parses a
  /// model) for callers and tests that only need the raw payload.
  Future<Map<String, dynamic>> detail(
    String bookId, {
    String tab = '小说',
  }) async {
    final r = await _transport.send(
      _transport.buildUrl(
        '/api/v1/books/${Uri.encodeComponent(bookId)}/detail',
      ),
    );
    return _transport.decodeAsync(r);
  }

  /// Rich book metadata (category, word count, rating, tags, author level…).
  /// Returns an empty model when the backend has no detail record.
  Future<BookDetail> bookDetail(String bookId) async {
    final response = await _transport.send(
      _transport.buildUrl(
        '/api/v1/books/${Uri.encodeComponent(bookId)}/detail',
      ),
    );
    final status = response.statusCode;
    final bytes = response.bodyBytes;
    return Isolate.run(
      () => BookDetail.fromPayload(decodeApiEnvelope(status, bytes)),
    );
  }

  /// The category front page (left-rail channels + tiles).
  ///
  /// Returns [CategoryFront.empty] on failure: the category entry then shows
  /// its error state instead of blocking the home page.
  Future<CategoryFront> categoryFront({int tab = 1}) async {
    try {
      final response = await _transport.send(
        _transport.buildUrl('/api/v1/category', {'category_tab': '$tab'}),
        timeout: const Duration(seconds: 15),
      );
      final status = response.statusCode;
      final bytes = response.bodyBytes;
      return await Isolate.run(
        () => CategoryFront.fromPayload(decodeApiEnvelope(status, bytes)),
      );
    } on Exception {
      return CategoryFront.empty;
    }
  }

  /// Author profile plus their catalogue.
  Future<AuthorProfile> authorProfile(String authorId) async {
    final response = await _transport.send(
      _transport.buildUrl('/api/v1/authors/${Uri.encodeComponent(authorId)}'),
    );
    final status = response.statusCode;
    final bytes = response.bodyBytes;
    return Isolate.run(
      () => AuthorProfile.fromPayload(decodeApiEnvelope(status, bytes)),
    );
  }

  /// The rank catalogue, which the upstream ships inside the novel homepage
  /// payload rather than on an endpoint of its own.
  Future<RankCatalog> rankCatalog() async {
    try {
      final response = await _transport.send(_homepageUrl(2, 0, null));
      final status = response.statusCode;
      final bytes = response.bodyBytes;
      return await Isolate.run(
        () => RankCatalog.fromHomepagePayload(decodeApiEnvelope(status, bytes)),
      );
    } on Exception {
      return RankCatalog.empty;
    }
  }

  /// One page of a rank. [algo] is the catalogue's `rank_algo`, [categoryId] its
  /// `info_id` (0 = 全部).
  Future<RankBoard> rankBoard({
    required String rankId,
    required int algo,
    int categoryId = 0,
    int offset = 0,
    int startAt = 1,
  }) async {
    final response = await _transport.send(
      _transport.buildUrl('/api/v1/rank/${Uri.encodeComponent(rankId)}', {
        'algo_type': '$algo',
        'rank_sub_info_id': '$categoryId',
        if (offset > 0) 'offset': '$offset',
      }),
    );
    final status = response.statusCode;
    final bytes = response.bodyBytes;
    return Isolate.run(
      () => RankCatalog.parsePage(
        decodeApiEnvelope(status, bytes),
        startAt: startAt,
      ),
    );
  }

  /// Homepage variant that combines envelope decoding, recursive card
  /// extraction and cursor scanning in a single isolate hop.
  Future<HomepagePage> homepagePage({
    int tabType = 2,
    int offset = 0,
    String? sessionId,
    int? tabIndex,
    int? lastTabIndex,
  }) async {
    final r = await _transport.send(
      _homepageUrl(
        tabType,
        offset,
        sessionId,
        tabIndex: tabIndex,
        lastTabIndex: lastTabIndex,
      ),
    );
    final statusCode = r.statusCode;
    final bodyBytes = r.bodyBytes;
    return Isolate.run(() {
      final payload = decodeApiEnvelope(statusCode, bodyBytes);
      int? nextOffset;
      String? nextSessionId;
      var selectedPayload = payload;
      final tabs = <HomeTabItem>[];
      var tabScoped = false;
      int? answeredTabType;
      final data = payload['data'];
      if (data is Map) {
        final tabItems = data['tab_item'];
        if (tabItems is List) {
          tabScoped = true;
          selectedPayload = <String, dynamic>{};
          for (final raw in tabItems) {
            if (raw is! Map) continue;
            // 顶栏分类：官方用服务端 title 当名字、tab_type 当身份，这里照抄。
            final rawType = raw['tab_type'];
            final rawTitle = raw['title'];
            if (rawType is num && rawTitle is String && rawTitle.isNotEmpty) {
              tabs.add(HomeTabItem(type: rawType.toInt(), title: rawTitle));
            }
            if (raw['tab_type']?.toString() != '$tabType') {
              continue;
            }
            selectedPayload = Map<String, dynamic>.from(raw);
            answeredTabType = rawType is num ? rawType.toInt() : tabType;
            final candidate = raw['next_offset'];
            if (candidate is num &&
                candidate.toInt() > offset &&
                (nextOffset == null || candidate.toInt() > nextOffset)) {
              nextOffset = candidate.toInt();
            }
            final candidateSession = raw['session_id'];
            if (candidateSession is String && candidateSession.isNotEmpty) {
              nextSessionId = candidateSession;
            }
          }
        }
      }
      return HomepagePage(
        items: parseMediaItems(selectedPayload),
        cells: parseHomeCells(selectedPayload),
        tabs: tabs,
        nextOffset: nextOffset,
        sessionId: nextSessionId,
        answeredTabType: answeredTabType,
        tabScoped: tabScoped,
      );
    });
  }

  /// One page of the official short-story feed.
  ///
  /// The next request must use the returned [UgcStoryPage.sessionId] and
  /// [UgcStoryPage.nextOffset]; callers do not synthesize either cursor.
  Future<UgcStoryPage> ugcStories({int offset = 0, String? sessionId}) async {
    if (offset < 0) {
      throw ArgumentError.value(offset, 'offset', '不能小于 0');
    }
    final response = await _transport.send(
      _transport.buildUrl('/api/v1/recommend/ugc-stories', {
        'offset': '$offset',
        if (sessionId != null && sessionId.trim().isNotEmpty)
          'session_id': sessionId.trim(),
      }),
    );
    final status = response.statusCode;
    final bytes = response.bodyBytes;
    return decodeResponseBody(bytes.length, () {
      try {
        return UgcStoryPage.fromPayload(decodeApiEnvelope(status, bytes));
      } on FormatException catch (error) {
        throw ApiException(error.message);
      }
    });
  }

  /// Scope metadata for one UGC post.
  ///
  /// The response's truncation fields remain authoritative; a long detail body
  /// is not automatically a complete article. The model deliberately does not
  /// expose or cache that body.
  Future<UgcStoryDetail> ugcStoryDetail(String postId) async {
    final id = postId.trim();
    if (id.isEmpty || !id.codeUnits.every((unit) => unit >= 48 && unit <= 57)) {
      throw ArgumentError.value(postId, 'postId', '必须是 UGC 帖子 ID');
    }
    final response = await _transport.send(
      _transport.buildUrl('/api/v1/novels/${Uri.encodeComponent(id)}'),
    );
    final status = response.statusCode;
    final bytes = response.bodyBytes;
    return decodeResponseBody(bytes.length, () {
      try {
        return UgcStoryDetail.fromPayload(decodeApiEnvelope(status, bytes));
      } on FormatException catch (error) {
        throw ApiException(error.message);
      }
    });
  }

  /// 书旗数据源：书籍详情（含总章数）。
  Future<Map<String, dynamic>> shuqiBook(String bookId) async {
    final r = await _transport.send(
      _transport.buildUrl('/api/v1/shuqi/book', {'book_id': bookId}),
    );
    return _transport.decodeAsync(r);
  }

  /// 书旗数据源：目录。
  ///
  /// 主路返回真章名（`data.path == 'h5'`）；回退路径的章名是「第N章」占位，
  /// 调用方可用 `data.path` 区分。
  Future<Map<String, dynamic>> shuqiToc(String bookId) async {
    final r = await _transport.send(
      _transport.buildUrl('/api/v1/shuqi/toc', {'book_id': bookId}),
    );
    return _transport.decodeAsync(r);
  }

  /// 书旗数据源：正文。
  ///
  /// `data.path == 'cdn'` 是免签 CDN 直出的明文；`'chapterinfo'` 是加密口兜底
  /// 解码后的结果，两者正文都已归一（`<br>` 已转换行）。
  Future<Map<String, dynamic>> shuqiChapter(
    String bookId,
    String chapterId,
  ) async {
    final r = await _transport.send(
      _transport.buildUrl('/api/v1/shuqi/chapter', {
        'book_id': bookId,
        'chapter_id': chapterId,
      }),
    );
    return _transport.decodeAsync(r);
  }

  String _homepageUrl(
    int tabType,
    int offset,
    String? sessionId, {
    int? tabIndex,
    int? lastTabIndex,
  }) => _transport.buildUrl('/api/v1/recommend/homepage', {
    'tab_type': '$tabType',
    'offset': '$offset',
    // 上游按 `tab_index` 决定回哪个 tab 的 `cell_data`；只带 `tab_type` 时
    // 后端补 0，等于永远要推荐流的区块。官方请求
    // 模型里 `tabIndex`/`lastTabIndex` 都是正式字段
    // （J:rpc/model/BookstoreTabRequest.java:130,182）。
    if (tabIndex != null) 'tab_index': '$tabIndex',
    if (lastTabIndex != null) 'last_tab_index': '$lastTabIndex',
    if (sessionId != null && sessionId.isNotEmpty) 'session_id': sessionId,
  });
}
