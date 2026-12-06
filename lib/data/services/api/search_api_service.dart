import 'dart:isolate';

import '../../../models/media_id.dart';
import '../../../models/media_item.dart';
import '../../../models/search_discovery.dart';
import 'api_transport_client.dart';

/// Stateless API service for search, suggestions, hot search, search cues,
/// exact ID lookup, and Shuqi search.
class SearchApiService {
  const SearchApiService(this._transport);

  final ApiTransportClient _transport;

  /// Search across content types (raw envelope).
  Future<Map<String, dynamic>> search(String query, {int page = 1}) async {
    final offset = (page > 1 ? page - 1 : 0) * 10;
    final r = await _transport.send(
      _transport.buildUrl('/api/v1/search', {
        'query': query,
        'offset': '$offset',
        'count': '10',
      }),
    );
    return _transport.decodeAsync(r);
  }

  /// 书旗数据源：搜索。
  ///
  /// 书旗搜索是单次返回，服务端不支持分页（`page` 参数在源协议里是模块名常量，
  /// 不是页码），所以这里不接收 page。
  Future<Map<String, dynamic>> shuqiSearch(String key) async {
    final r = await _transport.send(
      _transport.buildUrl('/api/v1/shuqi/search', {'key': key}),
    );
    return _transport.decodeAsync(r);
  }

  /// Search with JSON decoding and model parsing combined into one isolate
  /// hop. This avoids decoding a large response in one isolate and then
  /// copying the resulting map into a second isolate for normalization.
  Future<List<SearchTab>> searchTabs(
    String query, {
    int page = 1,
    int? tabType,
    int? offset,
  }) async {
    final searchOffset = offset ?? (page > 1 ? page - 1 : 0) * 10;
    final url = _transport.buildUrl('/api/v1/search', {
      'query': query,
      if (tabType != null) 'tab_type': '$tabType',
      'offset': '${searchOffset < 0 ? 0 : searchOffset}',
      'count': '10',
    });
    final r = await _transport.send(url);
    final statusCode = r.statusCode;
    final bodyBytes = r.bodyBytes;
    return Isolate.run(
      () => parseSearchTabs(
        decodeApiEnvelope(statusCode, bodyBytes),
        tabType: tabType,
      ),
    );
  }

  // Note: ID 识别、精确匹配与目录回退见 .agents/notes/implemented/feature/2026-09-10-id-search.md
  Future<MediaItem?> lookupMediaById(String input) async {
    final id = input.trim();
    if (!isValidMediaId(id)) {
      throw const ApiException('作品 ID 需为 1 至 20 位数字，且不能全为 0');
    }
    Exception? failure;
    StackTrace? failureStack;
    for (final endpoint in ['detail', 'directory']) {
      try {
        final response = await _transport.send(
          _transport.buildUrl('/api/v1/books/$id/$endpoint'),
        );
        final status = response.statusCode;
        final bytes = response.bodyBytes;
        final item = await Isolate.run(
          () => parseMediaIdResult(decodeApiEnvelope(status, bytes), id),
        );
        if (item != null) return item;
      } on Exception catch (error, stack) {
        if (error is ApiException) {
          // BOOK_NOT_EXIST_ERROR is a definitive lookup result. Requesting
          // a directory for it adds delay and can obscure it with a timeout.
          if (error.upstreamCode == 101104) break;
          if (error.statusCode == 404) continue;
        }
        failure = error;
        failureStack = stack;
      }
    }
    // An unavailable source is retryable; it must not become "no results".
    if (failure != null) Error.throwWithStackTrace(failure, failureStack!);
    return null;
  }

  /// Query suggestions for the text being typed. Returns an empty list on
  /// failure: the field is an aid, never a blocker to searching.
  Future<List<SearchSuggestion>> searchSuggestions(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    try {
      final response = await _transport.send(
        _transport.buildUrl('/api/v1/search/suggest', {'q': trimmed}),
        timeout: const Duration(seconds: 10),
      );
      final status = response.statusCode;
      final bytes = response.bodyBytes;
      return await Isolate.run(
        () => SearchSuggestion.fromPayload(decodeApiEnvelope(status, bytes)),
      );
    } on Exception {
      return const [];
    }
  }

  /// The hot search board, used to fill the empty search screen.
  Future<HotSearch> hotSearch() async {
    try {
      final response = await _transport.send(
        _transport.buildUrl('/api/v1/search/hot'),
      );
      final status = response.statusCode;
      final bytes = response.bodyBytes;
      return await Isolate.run(
        () => HotSearch.fromPayload(decodeApiEnvelope(status, bytes)),
      );
    } on Exception {
      return HotSearch.empty;
    }
  }

  /// The bookstore search-bar cue words, rotated in the home search box.
  /// Returns [SearchCue.empty] on failure: the box then keeps its static hint.
  Future<SearchCue> searchCue({int tabType = 2, String tabName = ''}) async {
    try {
      final response = await _transport.send(
        _transport.buildUrl('/api/v1/search/cue', {
          'tab_type': '$tabType',
          if (tabName.isNotEmpty) 'tab_name': tabName,
        }),
      );
      final status = response.statusCode;
      final bytes = response.bodyBytes;
      return await Isolate.run(
        () => SearchCue.fromPayload(decodeApiEnvelope(status, bytes)),
      );
    } on Exception {
      return SearchCue.empty;
    }
  }
}
