import 'dart:convert';
import 'dart:isolate';

import '../../../models/book_comment.dart';
import '../../../models/chapter_ideas.dart';
import '../../../models/chapter_media.dart';
import '../../../models/chapter_summary.dart';
import '../../../models/comment_reply.dart';
import '../../../models/media_item.dart';
import '../../../services/app_log.dart';
import '../../../services/chapter_text_formatter.dart';
import 'api_transport_client.dart';

/// API service for reading workflows: directory, chapter text/illustrated
/// content, comic images, chapter summaries, book comments, paragraph comments,
/// comment replies, and chapter ideas.
class ReaderApiService {
  ReaderApiService(this._transport);

  final ApiTransportClient _transport;

  int _replyRequestSequence = 0;

  // Prefer the namespace that worked for the last book, never another book's.
  String? _bookWithReviewReplies;

  /// Directory route for [bookId].
  ///
  /// The old `/api/directory` Web bridge is gone; `/api/v1/books/<id>/directory`
  /// reaches the same `directory` endpoint. It returns the upstream payload, so
  /// the chapter list arrives as `data.item_data_list` instead of the bridge's
  /// pre-flattened `data.data.chapterListWithVolume` - [parseDirectory] accepts
  /// both.
  String _directoryUrl(String bookId, String tab) => _transport.buildUrl(
    '/api/v1/books/${Uri.encodeComponent(bookId)}/directory',
  );

  /// Chapter content route, by content type.
  ///
  /// The old `/api/content?tab=` Web bridge dispatched to a different endpoint
  /// per tab; the v1 routes are addressed directly instead.
  String _contentUrl(String itemId, {required String tab, String? bookId}) {
    final id = Uri.encodeComponent(itemId);
    return switch (tab) {
      '漫画' => _transport.buildUrl('/api/v1/manga/$id', {'book_id': ?bookId}),
      _ => _transport.buildUrl('/api/v1/chapters/$id'),
    };
  }

  /// Book directory — returns data.data.chapterListWithVolume or item_data_list.
  Future<Map<String, dynamic>> directory(
    String bookId, {
    String tab = '小说',
  }) async {
    final r = await _transport.send(_directoryUrl(bookId, tab));
    return _transport.decodeAsync(r);
  }

  /// Directory variant that performs decode + chapter normalization in the
  /// same background isolate.
  Future<List<List<Chapter>>> directoryChapters(
    String bookId, {
    String tab = '小说',
  }) async {
    final r = await _transport.send(_directoryUrl(bookId, tab));
    final statusCode = r.statusCode;
    final bodyBytes = r.bodyBytes;
    return Isolate.run(
      () => parseDirectory(decodeApiEnvelope(statusCode, bodyBytes)),
    );
  }

  /// Book reviews plus the counters shown above them.
  Future<BookCommentPage> bookComments(
    String bookId, {
    int count = 10,
    int offset = 0,
  }) async {
    final response = await _transport.send(
      _transport.buildUrl(
        '/api/v1/books/${Uri.encodeComponent(bookId)}/comments',
        {'count': '$count', 'offset': '$offset'},
      ),
    );
    final status = response.statusCode;
    final bytes = response.bodyBytes;
    return Isolate.run(
      () => BookCommentPage.fromPayload(decodeApiEnvelope(status, bytes)),
    );
  }

  /// Chapter ideas (段评 / 章评): per-paragraph counts and comment ids.
  /// These come from the item-ideas service, not the book review list — the
  /// latter rejects the item and paragraph comment types outright. The payload
  /// carries counts and comment ids only; comment bodies need a second call
  /// through [paragraphComments] or [commentsByIds].
  Future<ChapterIdeas> chapterIdeas(
    String itemId, {
    String? itemVersion,
    int commentSource = 3,
  }) async {
    try {
      final response = await _transport.send(
        _transport.buildUrl(
          '/api/v1/chapters/${Uri.encodeComponent(itemId)}/reviews',
          {
            'comment_source': '$commentSource',
            if (itemVersion != null && itemVersion.isNotEmpty)
              'item_version': itemVersion,
          },
        ),
      );
      final status = response.statusCode;
      final bytes = response.bodyBytes;
      return await Isolate.run(() {
        final payload = decodeApiEnvelope(status, bytes);
        if (isUnavailableIdeaCode(payload['code'])) return ChapterIdeas.empty;
        return ChapterIdeas.fromPayload(payload);
      });
    } on Exception {
      // Ideas are decoration; a failure must not break chapter loading.
      return ChapterIdeas.empty;
    }
  }

  /// Comment bodies for one paragraph.
  ///
  /// Note: `server_channel` must be **38**, not the 43 the official presenter
  /// assigns — see
  /// .agents/notes/implemented/feature/2026-09-11-reader-paragraph-bubble.md
  Future<BookCommentPage> paragraphComments(
    String bookId,
    String itemId, {
    required String itemVersion,
    required int paraIndex,
    int count = 20,
    String? cursor,
  }) async {
    // Old saved catalogues have no version. Refresh it on demand instead of
    // turning a paragraph with a nonzero bubble count into an empty page.
    var version = itemVersion.trim();
    if (version.isEmpty) {
      final volumes = await directoryChapters(bookId);
      for (final chapter in volumes.expand((volume) => volume)) {
        if (chapter.itemId == itemId) {
          version = chapter.version.trim();
          break;
        }
      }
      if (version.isEmpty) {
        throw const ApiException('章节信息暂时无法加载');
      }
    }
    final response = await _transport.send(
      _transport.buildUrl(
        '/api/v1/books/${Uri.encodeComponent(bookId)}/reviews',
        {
          'book_id': bookId,
          'group_id': itemId,
          'group_type': '15',
          'comment_source': '2',
          'comment_type': '1',
          // 38 is the paragraph-comment channel that matches the idea count on
          // every book tested. 43 (the official presenter's value) is accepted
          // but always yields an empty list; 39 matched only some books.
          'server_channel': '38',
          'para_index': '$paraIndex',
          'item_version': version,
          'count': '$count',
          // Pagination token: the numeric `common_list_info.cursor` of the
          // previous page. Omitted on the first request so it stays byte for
          // byte identical with the verified recipe.
          if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
        },
      ),
    );
    final status = response.statusCode;
    final bytes = response.bodyBytes;
    return Isolate.run(
      () => parseParagraphComments(decodeApiEnvelope(status, bytes)),
    );
  }

  /// Replies to one review. All three ids are required by the backend.
  ///
  /// 上游按 `(comment_source, comment_type, group_type[, server_channel])` 四元组
  /// 切分评论数据空间：
  /// - 书评列表 `(1, 2, 1, 7)`、段评列表 `(2, 1, 15, 38)`
  /// - 书评回复 `(501, 2, 1, 7)`、段评回复 `(503, 1, 1, 38)`
  Future<CommentReplyPage> commentReplies(
    String bookId,
    String commentId, {
    required String groupId,
    int commentSource = 501,
    int count = 20,
    int? commentType,
    int? groupType,
    int? serverChannel,
    String? itemId,
    int? paraIndex,
    String? itemVersion,
  }) async {
    final query = {
      'comment_id': commentId,
      'group_id': groupId,
      'book_id': bookId,
      'comment_source': '$commentSource',
      'count': '$count',
      // 上游按 (comment_source, comment_type, group_type[, server_channel])
      // 四元组切数据空间，书评回复是 (501, 2, 1)，段评回复是 (503, 1, 1, 38)。
      if (commentType != null) 'comment_type': '$commentType',
      if (groupType != null) 'group_type': '$groupType',
      if (serverChannel != null) 'server_channel': '$serverChannel',
      if (itemId != null && itemId.isNotEmpty) 'item_id': itemId,
      if (paraIndex != null) 'para_index': '$paraIndex',
      if (itemVersion != null && itemVersion.isNotEmpty)
        'item_version': itemVersion,
    };
    final request = ++_replyRequestSequence;
    final watch = Stopwatch()..start();
    // Only the request recipe and counts: never reply text, users or bodies.
    AppLog.d(
      'comment-replies',
      'request=$request event=request params=${jsonEncode(query)}',
    );
    int? status;
    try {
      final response = await _transport.send(
        _transport.buildUrl(
          '/api/v1/comments/${Uri.encodeComponent(commentId)}/replies',
          query,
        ),
        method: 'POST',
      );
      final responseStatus = response.statusCode;
      status = responseStatus;
      final bytes = response.bodyBytes;
      AppLog.d(
        'comment-replies',
        'request=$request event=received comment=$commentId http=$status '
            'elapsed_ms=${watch.elapsedMilliseconds}',
      );
      final result = await Isolate.run(() {
        final payload = decodeApiEnvelope(responseStatus, bytes);
        final envelope = payload['data'];
        final data = envelope is Map && envelope['data'] is Map
            ? envelope['data']
            : envelope;
        final raw = data is Map
            ? data['reply_list'] ?? data['data_list']
            : null;
        return (
          page: CommentReplyPage.fromPayload(payload),
          code: '${payload['code']}',
          rawCount: raw is List ? raw.length : null,
        );
      });
      AppLog.d(
        'comment-replies',
        'request=$request event=response comment=$commentId http=$status '
            'code=${result.code} raw=${result.rawCount ?? 'missing'} '
            'parsed=${result.page.replies.length} total=${result.page.totalCount} '
            'elapsed_ms=${watch.elapsedMilliseconds}',
      );
      return result.page;
    } catch (error) {
      AppLog.w(
        'comment-replies',
        'request=$request event=error comment=$commentId http=${status ?? 'none'} '
            'code=${error is ApiException ? error.upstreamCode : null} '
            'type=${error.runtimeType} elapsed_ms=${watch.elapsedMilliseconds}',
      );
      rethrow;
    }
  }

  Future<CommentReplyPage> paragraphCommentReplies(
    String bookId,
    String chapterId,
    BookComment comment, {
    int? paraIndex,
    String? itemVersion,
  }) async {
    final paragraphGroups = {
      if (comment.groupId.isNotEmpty) comment.groupId,
      if (chapterId.isNotEmpty) chapterId,
      bookId,
    };
    final bookReview = (paragraph: false, group: bookId);
    final preferReview = _bookWithReviewReplies == bookId;
    final attempts = [
      if (preferReview) bookReview,
      for (final group in paragraphGroups) (paragraph: true, group: group),
      if (!preferReview) bookReview,
    ];
    Exception? failure;
    for (final attempt in attempts) {
      final paragraph = attempt.paragraph;
      try {
        final page = await commentReplies(
          bookId,
          comment.id,
          groupId: attempt.group,
          commentSource: paragraph ? 503 : 501,
          commentType: paragraph ? 1 : 2,
          groupType: 1,
          serverChannel: paragraph ? 38 : null,
          itemId: paragraph ? chapterId : null,
          paraIndex: paragraph ? paraIndex : null,
          itemVersion: paragraph ? itemVersion : null,
        );
        if (page.isNotEmpty) {
          if (!paragraph) {
            _bookWithReviewReplies = bookId;
          } else if (_bookWithReviewReplies == bookId) {
            _bookWithReviewReplies = null;
          }
          return page;
        }
      } on Exception catch (error) {
        // Another namespace may still have replies. A failed lookup isn't
        // evidence that the comment is empty if no other lookup finds them.
        failure ??= error;
      }
    }
    if (failure != null) throw failure;
    return CommentReplyPage.empty;
  }

  /// Chapter previews for the given chapter item ids.
  Future<ChapterSummary> chapterSummaries(
    String bookId,
    List<String> itemIds,
  ) async {
    if (itemIds.isEmpty) return ChapterSummary.empty;
    try {
      final response = await _transport.send(
        _transport.buildUrl(
          '/api/v1/books/${Uri.encodeComponent(bookId)}/chapters/summary',
          {'item_ids': itemIds.join(',')},
        ),
      );
      final status = response.statusCode;
      final bytes = response.bodyBytes;
      return await Isolate.run(
        () => ChapterSummary.fromPayload(decodeApiEnvelope(status, bytes)),
      );
    } on Exception {
      return ChapterSummary.empty;
    }
  }

  /// Resolves specific comment bodies by id.
  ///
  /// The idea list returns comment ids without bodies, so this is the second
  /// hop of the chapter-ideas chain: `insert_comment_ids` asks the comment list
  /// for exactly those entries. The container stays the chapter item id, which
  /// is what the upstream expects for comments anchored to a chapter.
  Future<BookCommentPage> commentsByIds(
    String bookId,
    String itemId,
    List<String> commentIds,
  ) async {
    if (commentIds.isEmpty) return const BookCommentPage();
    final response = await _transport.send(
      _transport.buildUrl(
        '/api/v1/books/${Uri.encodeComponent(bookId)}/reviews',
        {
          'book_id': bookId,
          'group_id': itemId,
          'insert_comment_ids': commentIds.join(','),
          'count': '${commentIds.length}',
        },
      ),
    );
    final status = response.statusCode;
    final bytes = response.bodyBytes;
    return Isolate.run(
      () => parseParagraphComments(decodeApiEnvelope(status, bytes)),
    );
  }

  /// Returns comic pages in backend order with absolute HTTP(S) URLs.
  Future<List<ComicImage>> comicImages(String itemId, {String? bookId}) async {
    final response = await _transport.send(
      _contentUrl(itemId, tab: '漫画', bookId: bookId),
      timeout: _transport.comicTimeout,
    );
    final statusCode = response.statusCode;
    final bodyBytes = response.bodyBytes;
    final baseUrl = _transport.resourceBase;
    return Isolate.run(() {
      try {
        return parseComicImages(
          decodeApiEnvelope(statusCode, bodyBytes),
          baseUrl: baseUrl,
        );
      } on FormatException catch (error) {
        throw ApiException(error.message);
      }
    });
  }

  /// Text-reader variant that combines JSON decode, nested content lookup and
  /// HTML cleanup in one background-isolate pass.
  Future<String> contentText(
    String itemId, {
    String tab = '小说',
    Duration? timeout,
  }) async {
    final r = await _transport.send(
      _contentUrl(itemId, tab: tab),
      timeout: timeout,
    );
    final statusCode = r.statusCode;
    final bodyBytes = r.bodyBytes;
    return Isolate.run(() {
      final payload = decodeApiEnvelope(statusCode, bodyBytes);
      return _extractChapterText(payload);
    });
  }

  // Note: 图文接口的解密标记与旧缓存升级见
  // .agents/notes/implemented/bug-fix/2026-09-10-reader-illustrations.md
  Future<ChapterContent> chapterContent(String itemId) async {
    final stopwatch = Stopwatch()..start();
    try {
      final response = await _transport.send(
        _transport.buildUrl(
          '/api/v1/chapters/${Uri.encodeComponent(itemId)}/novel',
        ),
      );
      final status = response.statusCode;
      final bytes = response.bodyBytes;
      final baseUrl = _transport.resourceBase;
      return await Isolate.run(() {
        final payload = decodeApiEnvelope(status, bytes);
        final data = payload['data'];
        // Older backends return code=0 with ciphertext still in content.
        // Only consume a chapter the backend explicitly decrypted successfully.
        if (data is! Map ||
            data['content_decrypted'] != true ||
            data['content'] is! String) {
          throw const ApiException('图文正文尚未解密');
        }
        final content = parseChapterContent(
          data['content'] as String,
          baseUrl: baseUrl,
        );
        if (content.isEmpty) throw const ApiException('正文为空');
        return content;
      });
    } on Exception {
      // Keep text available if the illustrated source is temporarily down.
      // The cache records this as incomplete, allowing a later visit to retry.
      // A slow illustrated answer must not stack a second full timeout on top:
      // the fallback inherits the remaining budget (floored so a fast failure
      // still gets a real attempt), keeping the worst case near one timeout
      // instead of two.
      final remaining = _transport.timeout - stopwatch.elapsed;
      final text = await contentText(
        itemId,
        timeout: remaining > const Duration(seconds: 5)
            ? remaining
            : const Duration(seconds: 5),
      );
      if (text.trim().isEmpty) throw const ApiException('正文为空');
      return ChapterContent.fromPlainText(text);
    }
  }
}

String _extractChapterText(Map<String, dynamic> payload) {
  String visit(dynamic value, [int depth = 0]) {
    if (depth > 7 || value == null) return '';
    if (value is Map) {
      for (final key in ['content', 'text', 'article_content', 'body']) {
        final candidate = value[key];
        if (candidate is String && candidate.trim().isNotEmpty) {
          return normalizeChapterText(candidate);
        }
      }
      for (final nested in value.values) {
        final result = visit(nested, depth + 1);
        if (result.isNotEmpty) return result;
      }
    } else if (value is List) {
      for (final nested in value) {
        final result = visit(nested, depth + 1);
        if (result.isNotEmpty) return result;
      }
    }
    return '';
  }

  return visit(payload);
}
