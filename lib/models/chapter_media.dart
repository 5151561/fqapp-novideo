import 'package:html/parser.dart' show parseFragment;

import 'backend_resource_url.dart';

/// A comic page in reading order. URL-only responses leave dimensions unset.
class ComicImage {
  const ComicImage({
    required this.url,
    this.width,
    this.height,
    this.headers = const {},
  });

  final String url;
  final int? width;
  final int? height;
  final Map<String, String> headers;
}

/// The committed backend returns an ordered URL array. Some content fallback
/// responses carry HTML instead; extract its image sources without rendering
/// markup. Repeated URLs remain separate pages in the original reading order.
List<ComicImage> parseComicImages(
  Map<String, dynamic> payload, {
  required String baseUrl,
}) {
  final objects = _checkedMediaObjects(payload);
  for (final object in objects) {
    final images = object['images'];
    if (images is! List) continue;
    final pages = <ComicImage>[];
    for (final value in images) {
      final url = _mediaUrl(value, baseUrl);
      if (url != null) pages.add(ComicImage(url: url));
    }
    if (pages.isNotEmpty) return List.unmodifiable(pages);
  }
  for (final object in objects) {
    for (final key in ['content', 'images']) {
      final html = object[key];
      if (html is! String || !html.toLowerCase().contains('<img')) continue;
      final pages = <ComicImage>[];
      for (final element in parseFragment(html).querySelectorAll('img')) {
        final url = _mediaUrl(element.attributes['src'], baseUrl);
        if (url != null) pages.add(ComicImage(url: url));
      }
      if (pages.isNotEmpty) return List.unmodifiable(pages);
    }
  }
  throw const FormatException('未获取到漫画图片');
}

/// A web `code=200` envelope can contain an upstream business error. Check
/// every known `data` wrapper before accepting even an apparently valid URL.
List<Map<dynamic, dynamic>> _checkedMediaObjects(Map<String, dynamic> payload) {
  final objects = <Map<dynamic, dynamic>>[];
  Map<dynamic, dynamic> current = payload;
  for (var depth = 0; depth < 8; depth++) {
    final code = current['code'];
    if ((code != null && code != 0 && code != 200) ||
        current['success'] == false) {
      final message = current['message'] ?? current['error'];
      throw FormatException(
        message is String && message.trim().isNotEmpty ? message : '媒体请求失败',
      );
    }
    objects.add(current);
    final next = current['data'];
    if (next is! Map) return objects;
    current = next;
  }
  throw const FormatException('媒体响应嵌套过深');
}

String? _mediaUrl(dynamic value, String baseUrl) {
  if (value is! String || value.trim().isEmpty) return null;
  final raw = value.trim();
  try {
    final parsed = Uri.parse(raw);
    final resolved = parsed.hasScheme
        ? parsed
        : Uri.parse(resolveBackendResource(baseUrl, raw));
    if ((resolved.scheme != 'http' && resolved.scheme != 'https') ||
        resolved.host.isEmpty) {
      return null;
    }
    // Avoid rewriting the query of an absolute signed CDN URL.
    return parsed.hasScheme ? raw : resolved.toString();
  } on FormatException {
    return null;
  }
}
