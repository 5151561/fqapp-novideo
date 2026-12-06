/// Chapter content data shapes: blocks, paragraphs, images.
///
/// Kept apart from the parser so the markup pipeline reads as one concern.
library;

sealed class ChapterBlock {
  const ChapterBlock();
}

class ChapterParagraph extends ChapterBlock {
  final String text;

  /// Upstream paragraph id from the `<p idx="N">` attribute.
  ///
  /// Chapter ideas (段评) are keyed by this id, so it is the only way to line a
  /// paragraph up with its comment count. Null for plain-text sources and for
  /// markup that carries no attribute.
  final int? paraIndex;

  /// True for the `<img alt="...">` caption emitted when an image URL is
  /// unusable. It is real rendered text, but it must never be mistaken for the
  /// leading chapter title when the title is stripped.
  final bool isImageCaption;

  const ChapterParagraph(
    this.text, {
    this.paraIndex,
    this.isImageCaption = false,
  });
}

class ChapterImage extends ChapterBlock {
  final String url;
  final String alt;
  final double? width;
  final double? height;

  const ChapterImage({
    required this.url,
    this.alt = '',
    this.width,
    this.height,
  });

  double? get aspectRatio =>
      width != null && height != null ? width! / height! : null;
}
