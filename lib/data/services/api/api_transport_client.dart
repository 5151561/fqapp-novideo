import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../../models/backend_resource_url.dart';
import '../../../models/chapter_ideas.dart';
import '../../../services/api_response_decoder.dart';
import '../../../services/app_log.dart';
import '../../../services/backend_service.dart';
import '../../../services/backend_transport.dart';
import '../../../services/request_gate.dart';

/// Shared low-level transport core used by all domain API services.
///
/// Owns backend transport binding, [RequestGate] in-flight GET coalescing and
/// concurrency limiting, Zone-scoped [BackendRequest] cancellation, timeout
/// propagation, route-safe logging, resource URL resolution, and response
/// envelope decoding.
class ApiTransportClient {
  ApiTransportClient({
    http.Client? client,
    BackendTransport? transport,
    String? baseUrl,
    this.timeout = const Duration(seconds: 20),
    this.comicTimeout = const Duration(seconds: 90),
  }) : _transport =
           transport ??
           (client != null || baseUrl != null
               ? HttpBackendTransport(
                   client: client,
                   baseUrl: baseUrl ?? BackendService.instance.baseUrl,
                 )
               : BackendService.instance.transport);

  /// Per-instance gate: coalescing must not reach across test instances, and
  /// a restarted backend service gets a fresh flight table.
  final RequestGate _gate = RequestGate();

  /// Zone key carrying the [BackendRequest] a call belongs to.
  static final Object _requestZoneKey = Object();

  /// Business calls go through the Rust core by default. Tests and loopback
  /// callers inject an [http.Client]/base URL and get the loopback HTTP
  /// adapter, which shares the same Rust dispatcher.
  final BackendTransport _transport;

  /// Default timeout applied to every backend request.
  final Duration timeout;

  /// Separate finite timeout for encrypted comic chapters downloaded and
  /// decrypted by the backend before its JSON response is ready.
  final Duration comicTimeout;

  /// Base URL used for JSON API routes and to resolve backend-relative
  /// resources (`/src/...`). Read from the transport so a backend restart
  /// cannot leave a stale port.
  String get baseUrl => _transport.baseUrl;

  /// Base URL for resources an HTTP client will fetch.
  ///
  /// Unlike [baseUrl] it carries the loopback capability in its path and ends
  /// in `/`, which lets [resolveBackendResource] re-anchor a root-relative
  /// `/src/...` under it. JSON API paths keep using [baseUrl]: they travel over
  /// FFI, which never crosses the socket and so needs no capability.
  String get resourceBase =>
      backendResourceBase(_transport.baseUrl, _transport.capability);

  /// Binds every backend request started inside [body] to [request].
  ///
  /// The binding travels in the current Zone, so existing call sites keep their
  /// signatures while the request owner (a page, a feed loader) still controls
  /// cancellation: cancelling [request] aborts the in-flight Rust dispatch and
  /// the awaiting upstream call.
  Future<T> withCancellation<T>(
    BackendRequest request,
    Future<T> Function() body,
  ) {
    if (request.isCancelled) {
      return Future<T>.error(BackendRequestAborted('请求已取消'));
    }
    return runZoned(body, zoneValues: {_requestZoneKey: request});
  }

  /// Converts a backend-relative resource (`/src/foo.mp4`) into a URL the
  /// Flutter networking plugins can consume. JSON API paths stay untouched.
  String absoluteUrl(String value) {
    final raw = value.trim();
    if (raw.isEmpty) return raw;
    final parsed = Uri.tryParse(raw);
    if (parsed != null && parsed.hasScheme) {
      if ((parsed.scheme != 'http' && parsed.scheme != 'https') ||
          parsed.host.isEmpty) {
        return '';
      }
      return raw;
    }
    return resolveBackendResource(resourceBase, raw);
  }

  /// Resolves a backend API [path] with optional [query] parameters against
  /// [baseUrl].
  String buildUrl(String path, [Map<String, String> query = const {}]) =>
      Uri.parse(baseUrl).resolve(path).replace(queryParameters: query).toString();

  /// Decodes and envelope-checks a response body.
  ///
  /// Small envelopes stay on the calling isolate — an isolate hop costs more
  /// than the decode — while large payloads move off the UI thread.
  Future<Map<String, dynamic>> decodeAsync(http.Response response) {
    final statusCode = response.statusCode;
    final bodyBytes = response.bodyBytes;
    return decodeResponseBody(
      bodyBytes.length,
      () => decodeApiEnvelope(statusCode, bodyBytes),
    );
  }

  /// Sends a request to the local backend with timeout, cancellation, and
  /// [RequestGate] coalescing.
  ///
  /// [method] exists for the few bridge endpoints that are POST-only upstream
  /// (comment replies, account reads); callers pass arguments via query or body.
  Future<http.Response> send(
    String url, {
    Duration? timeout,
    String method = 'GET',
    Uint8List? body,
  }) {
    final request = Zone.current[_requestZoneKey];
    final effectiveTimeout = timeout ?? this.timeout;
    // 日志只记方法与路由模板（数值/长十六进制段打码），不记 query、参数与请求体
    // —— 隐私纪律：never URLs, keys or API bodies。
    final route = '$method ${logRoute(url)}';
    final watch = Stopwatch()..start();
    Duration? queueTime;
    final future = _gate.run(
      '$method $url ${effectiveTimeout.inMilliseconds}',
      request: request is BackendRequest ? request : null,
      share: method == 'GET' && body == null,
      timeout: effectiveTimeout,
      send: () async {
        queueTime = watch.elapsed;
        final remaining = effectiveTimeout - watch.elapsed;
        // FRB uses integer milliseconds; zero there means no deadline.
        if (remaining.inMilliseconds <= 0) {
          throw BackendRequestAborted('请求超时', timedOut: true);
        }
        final response = await _transport.send(
          method,
          Uri.parse(url),
          body: body,
          timeout: remaining,
          request: request is BackendRequest ? request : null,
        );
        return http.Response.bytes(
          response.body,
          response.statusCode,
          headers: response.contentType.isEmpty
              ? const {}
              : {'content-type': response.contentType},
        );
      },
    );
    // 只观察，不改变返回语义：错误照常传播给调用方。
    future.then(
      (response) {
        watch.stop();
        AppLog.d(
          'api',
          '$route ${response.statusCode} ${watch.elapsedMilliseconds}ms '
              'queue=${queueTime?.inMilliseconds ?? 'shared'}',
        );
      },
      onError: (Object error) {
        watch.stop();
        // Transport exceptions often include a complete URL, including query
        // parameters. Keep the failure observable without logging that detail.
        AppLog.w(
          'api',
          '$route 失败 ${watch.elapsedMilliseconds}ms (${error.runtimeType}) '
              'queue=${queueTime?.inMilliseconds ?? 'waiting/shared'}',
        );
      },
    );
    return future;
  }

  /// Health check.
  Future<bool> health() async {
    try {
      final r = await send(
        '$baseUrl/health',
        timeout: const Duration(seconds: 3),
      );
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static final RegExp _hexSegment = RegExp(r'^[0-9a-fA-F]+$');

  /// 从请求 URL 提取可安全记录的路由模板：丢弃 query/fragment，把纯数字段与
  /// 长十六进制段替换为 `{id}`，最多保留前 5 段。
  static String logRoute(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return '(invalid-url)';
    final masked = uri.pathSegments
        .where((s) => s.isNotEmpty)
        .map((s) {
          final numeric = int.tryParse(s) != null;
          final hexish = s.length >= 8 && _hexSegment.hasMatch(s);
          return numeric || hexish ? '{id}' : s;
        })
        .take(5);
    return '/${masked.join('/')}';
  }
}

String? _errorMessageFromBody(List<int> bodyBytes) {
  if (bodyBytes.isEmpty) return null;
  try {
    final decoded = jsonDecode(utf8.decode(bodyBytes));
    if (decoded is Map) {
      final payload = Map<String, dynamic>.from(decoded);
      for (final key in ['error', 'message']) {
        final value = payload[key];
        if (value is String && value.trim().isNotEmpty) return value.trim();
      }
    }
  } catch (_) {
    // Not a JSON error envelope; keep the HTTP status as the message.
  }
  return null;
}

/// Top-level JSON envelope decoder safe to call inside [Isolate.run].
Map<String, dynamic> decodeApiEnvelope(int statusCode, List<int> bodyBytes) {
  if (statusCode != 200) {
    throw ApiException(
      _errorMessageFromBody(bodyBytes) ?? 'HTTP $statusCode',
      statusCode: statusCode,
    );
  }
  final decoded = jsonDecode(utf8.decode(bodyBytes));
  if (decoded is! Map) throw const ApiException('响应格式错误');
  final payload = Map<String, dynamic>.from(decoded);
  // The web bridge uses code=200; REST upstream-compatible endpoints use
  // code=0. Both are successful envelopes.
  //
  // The "unavailable" idea codes are exempted rather than thrown: they mean
  // "this item has no paragraph comments", which the chapter-idea callers
  // answer with an empty result.
  if (payload['code'] != null &&
      payload['code'] != 200 &&
      payload['code'] != 0 &&
      !isUnavailableIdeaCode(payload['code'])) {
    final code = payload['code'];
    throw ApiException(
      '${payload['message'] ?? '请求失败'}',
      upstreamCode: code is int ? code : int.tryParse('$code'),
    );
  }
  if (payload['success'] == false) {
    throw ApiException('${payload['error'] ?? payload['message'] ?? '请求失败'}');
  }
  return payload;
}

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final int? upstreamCode;

  const ApiException(this.message, {this.statusCode, this.upstreamCode});

  @override
  String toString() => message;
}
