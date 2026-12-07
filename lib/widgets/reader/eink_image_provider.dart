import 'dart:async';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'eink_reading.dart';

/// 墨水屏图片包装器：把任意 [ImageProvider] 解出的图转灰度 + 抖动后显示。
///
/// 只在墨水屏模式下由 ReaderIllustration 包一层；普通模式走原 provider，
/// 缓存 key 不同，开关墨水屏不会互相串图。
/// 处理失败时退回原图，不让一张插图拖垮整页。
/// 超大图（像素数超过 2048×8192）跳过处理，与漫画最大解码尺寸对齐，避免一次拷过多内存。
class EinkImageProvider extends ImageProvider<EinkImageKey> {
  /// Maximum pixel count eligible for 16-level E-Ink dithering (matches
  /// `defaultComicImageProvider`'s 2048×8192 decode cap).
  static const int maxDitherPixels = 2048 * 8192;

  final ImageProvider<Object> inner;

  const EinkImageProvider(this.inner);

  /// 缓存键取**内层 provider 的键**，不带整份 [ImageConfiguration]。
  ///
  /// configuration 里和这张图无关的字段（尤其是 `size`）每个调用方给的都不一样：
  /// 漫画页自己监听尺寸时不带 size，同一页上的 `Image` 带的是它的布局尺寸。把
  /// configuration 放进键里，两边就各解一遍——各下载一次、各抖动一次。内层的键
  /// 已经包含了 configuration 里真正影响取图的部分（比如资源图的像素密度）。
  ///
  /// 写法照搬 [ResizeImage.obtainKey]：内层同步给键时这里也同步给，保住同步命中
  /// 缓存的那一帧。
  @override
  Future<EinkImageKey> obtainKey(ImageConfiguration configuration) {
    Completer<EinkImageKey>? completer;
    SynchronousFuture<EinkImageKey>? result;
    inner.obtainKey(configuration).then((Object key) {
      if (completer == null) {
        result = SynchronousFuture<EinkImageKey>(EinkImageKey(key));
      } else {
        completer.complete(EinkImageKey(key));
      }
    });
    if (result != null) return result!;
    completer = Completer<EinkImageKey>();
    return completer.future;
  }

  @override
  ImageStreamCompleter loadImage(
    EinkImageKey key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(_load(key, decode));
  }

  Future<ImageInfo> _load(EinkImageKey key, ImageDecoderCallback decode) async {
    final ImageInfo info;
    try {
      info = await _firstImage(inner.loadImage(key.innerKey, decode));
    } catch (_) {
      // 失败的加载不能留在缓存里：[ImageCache] 不会自己清掉出错的在途条目，而键
      // 现在跟着内层图片走，下一个要同一张图的地方会直接拿到这次的错误，再也不
      // 重新取。和 [NetworkImage] 对自己的键做的是同一件事。
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
    try {
      final processed = await _process(info.image);
      // 监听器收到的是 completer 复制出来的 clone，换成新图后由我们释放；
      // `_process` 跳过处理时也会先 clone，所以这里可以无条件 dispose。
      info.dispose();
      return ImageInfo(
        image: processed,
        scale: info.scale,
        debugLabel: 'EinkImageProvider(${info.debugLabel})',
      );
    } catch (_) {
      // 处理失败退回原图：插图是装饰，绝不能因此报错。info 的所有权随之转交。
      return info;
    }
  }

  Future<ImageInfo> _firstImage(ImageStreamCompleter completer) {
    final result = Completer<ImageInfo>();
    late ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        if (!result.isCompleted) result.complete(info);
        completer.removeListener(listener);
      },
      onError: (Object error, StackTrace? stack) {
        if (!result.isCompleted) result.completeError(error, stack);
        completer.removeListener(listener);
      },
    );
    completer.addListener(listener);
    return result.future;
  }

  Future<ui.Image> _process(ui.Image image) async {
    // 调用方（[_load]）成功后统一释放原始 clone，所以跳过处理的路径
    // 必须交回独立句柄，不能把传入的 image 原样返回。
    if (image.width * image.height > maxDitherPixels) return image.clone();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bytes == null) return image.clone();
    final rgba = bytes.buffer.asUint8List(
      bytes.offsetInBytes,
      bytes.lengthInBytes,
    );
    // `ui.Image` 不能跨 isolate 传递：宽高先在当前 isolate 取成 int，
    // 否则 Isolate.run 会在发送闭包时抛 unsendable，整条处理链退化成原图。
    final width = image.width;
    final height = image.height;
    final processed = await Isolate.run(
      () => einkDitherPixels(rgba, width, height),
    );
    final result = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      processed,
      width,
      height,
      ui.PixelFormat.rgba8888,
      result.complete,
    );
    return result.future;
  }
}

/// [EinkImageProvider] 的缓存键：内层 provider 的键再套一层类型，让处理过的图
/// 和原图在 [ImageCache] 里各占一格。
class EinkImageKey {
  final Object innerKey;

  const EinkImageKey(this.innerKey);

  @override
  bool operator ==(Object other) =>
      other is EinkImageKey && other.innerKey == innerKey;

  @override
  int get hashCode => Object.hash(EinkImageKey, innerKey);
}
