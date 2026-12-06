import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fqapp/data/repositories/eink_hardware_repository.dart';
import 'package:fqapp/models/chapter_media.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/pages/comic_reader_page.dart';
import 'package:fqapp/services/app_theme.dart';
import 'package:fqapp/services/eink_refresh.dart';
import 'package:fqapp/services/reader_device.dart';
import 'package:fqapp/widgets/comic/comic_image_tile.dart';
import 'package:fqapp/widgets/home/home_sheet.dart';
import 'package:fqapp/widgets/reader/eink_image_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

/// 漫画阅读器的视觉对齐：顶栏 / 底栏 / 目录走项目自有设计语言，
/// 墨水屏下图片灰度化、chrome 与占位纯黑白。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ui.Image pageImage;

  setUpAll(() async {
    pageImage = await createTestImage(width: 2, height: 2, cache: false);
  });
  tearDownAll(() => pageImage.dispose());
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
  });
  tearDown(() {
    einkModeNotifier.value = true;
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  testWidgets('墨水屏开关会重新包裹漫画图片并转灰度', (tester) async {
    einkModeNotifier.value = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 120,
              height: 160,
              child: ComicImageTile(
                image: const ComicImage(url: 'memory://comic-page-1'),
                pageNumber: 1,
                providerFactory: (_) => MemoryImage(_onePixelPng),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    Image tile() => tester.widget<Image>(find.byType(Image));
    expect(tile().image, isA<MemoryImage>());

    einkModeNotifier.value = true;
    await tester.pump();
    expect(tile().image, isA<EinkImageProvider>());

    einkModeNotifier.value = false;
    await tester.pump();
    expect(tile().image, isA<MemoryImage>());
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('墨水屏下漫画 chrome 与占位只用黑白且不转圈', (tester) async {
    einkModeNotifier.value = true;
    final pending = Completer<ui.Image>();
    await tester.pumpWidget(
      _app(
        chapterLoader: (_) async => _images(count: 1),
        provider: (_) => _PendingImageProvider(pending.future),
      ),
    );
    await tester.pump();
    await tester.pump();

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, Colors.white);
    final bar = tester.widget<Material>(
      find.byKey(const Key('comic_chapter_bar')),
    );
    expect(bar.color, Colors.white);
    expect(
      tester.widget<Icon>(find.byIcon(LucideIcons.list)).color,
      Colors.black,
    );
    expect(
      tester.widget<Icon>(find.byIcon(LucideIcons.refresh_cw)).color,
      Colors.black,
    );
    expect(
      tester.widget<Text>(find.text('第 1 / 1 页')).style!.color,
      Colors.black,
    );
    // 墨水屏占位：白底、静态图标，不能有持续转动的加载圈。
    final placeholder = tester.widget<ColoredBox>(
      find.byKey(const ValueKey('comic-image-placeholder-1')),
    );
    expect(placeholder.color, Colors.white);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('目录使用统一 HomeSheetFrame 并标出当前章', (tester) async {
    await tester.pumpWidget(
      _app(
        chapterLoader: (_) async => _images(),
        provider: (_) => _TestImageProvider(Future.value(pageImage)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('目录'));
    await tester.pumpAndSettle();

    expect(find.byType(HomeSheetFrame), findsOneWidget);
    expect(find.text('目录 · 共 3 章'), findsOneWidget);
    expect(find.byIcon(LucideIcons.check), findsOneWidget);

    await tester.tap(find.text('第三章'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeSheetFrame), findsNothing);
    expect(find.text('第三章'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('墨水屏下目录当前章仍有描边和勾选', (tester) async {
    einkModeNotifier.value = true;
    final pending = Completer<ui.Image>();
    await tester.pumpWidget(
      _app(
        chapterLoader: (_) async => _images(),
        provider: (_) => _PendingImageProvider(pending.future),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byTooltip('目录'));
    await tester.pumpAndSettle();

    final current = tester.widget<Container>(
      find.byKey(const Key('comic-directory-current')),
    );
    final decoration = current.decoration! as BoxDecoration;
    expect(decoration.color, Colors.white);
    final border = decoration.border! as Border;
    expect(border.top.color, Colors.black);
    expect(border.top.width, 1);
    expect(
      tester.widget<Icon>(find.byIcon(LucideIcons.check)).color,
      Colors.black,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('漫画阅读器默认离散翻页模式，支持全刷按钮、硬件键与边缘点按无动画直跳', (
    tester,
  ) async {
    einkModeNotifier.value = true;
    SharedPreferences.setMockInitialValues({
      'reader_eink_refresh_interval': 2,
      'reader_volume_key_turn': true,
    });
    final hardware = _FakeComicEinkHardware();
    addTearDown(hardware.close);

    await tester.pumpWidget(
      _app(
        chapterLoader: (_) async => _images(count: 4),
        provider: (_) => _TestImageProvider(Future.value(pageImage)),
        hardware: hardware,
      ),
    );
    await tester.pumpAndSettle();

    // 默认开启单页翻页模式，而非长条漫连续滚动。
    expect(find.byKey(const ValueKey('comic-reader-paged-view')), findsOneWidget);
    expect(find.byKey(const ValueKey('comic-reader-pages')), findsNothing);
    expect(find.text('第 1 / 4 页'), findsOneWidget);

    // 顶栏提供一键全刷按钮。
    final refreshBtn = find.byKey(const Key('comic-eink-refresh'));
    expect(refreshBtn, findsOneWidget);
    expect(find.byTooltip('全刷屏幕'), findsOneWidget);
    expect(find.text('全刷'), findsOneWidget);

    await tester.tap(refreshBtn);
    await tester.pump();
    expect(hardware.fullRefreshCalls, 1);

    // 物理翻页键直跳下一页与上一页，且每 2 页触发一次周期全刷。
    expect(hardware.volumeKeyEnabled, isTrue);
    hardware.emitVolumeKey(1);
    await tester.pump();
    await tester.pump();
    expect(find.text('第 2 / 4 页'), findsOneWidget);
    expect(hardware.fullRefreshCalls, 1);

    hardware.emitVolumeKey(1);
    await tester.pump();
    await tester.pump();
    expect(find.text('第 3 / 4 页'), findsOneWidget);
    expect(hardware.fullRefreshCalls, 2);

    hardware.emitVolumeKey(-1);
    await tester.pump();
    await tester.pump();
    expect(find.text('第 2 / 4 页'), findsOneWidget);

    // 点按右边缘无动画直跳下一页（单帧生效，无需等待动画 settle）。
    final viewportRect = tester.getRect(
      find.byKey(const ValueKey('comic-reader-paged-view')),
    );
    await tester.tapAt(
      Offset(viewportRect.right - 20, viewportRect.center.dy),
    );
    await tester.pump();
    expect(find.text('第 3 / 4 页'), findsOneWidget);
    expect(hardware.fullRefreshCalls, 3);

    // 切章触发整屏全刷。
    await tester.tap(find.byTooltip('下一章'));
    await tester.pumpAndSettle();
    expect(find.text('第二章'), findsOneWidget);
    expect(hardware.fullRefreshCalls, 4);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('漫画全刷按钮默认调用 EinkRefreshService.instance.requestRefresh', (
    tester,
  ) async {
    const channel = MethodChannel('fqapp/eink-refresh');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isSupported') return false;
      return null;
    });
    EinkRefreshService.instance.resetCacheForTesting();
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      EinkRefreshService.instance.resetCacheForTesting();
    });
    final before = EinkRefreshService.instance.flashRequest.value;

    await tester.pumpWidget(
      _app(
        chapterLoader: (_) async => _images(count: 2),
        provider: (_) => _TestImageProvider(Future.value(pageImage)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('comic-eink-refresh')));
    await tester.pump();
    await tester.pump();
    expect(EinkRefreshService.instance.flashRequest.value, before + 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

final _chapters = [
  Chapter(itemId: 'chapter-1', title: '第一章', volumeName: ''),
  Chapter(itemId: 'chapter-2', title: '第二章', volumeName: ''),
  Chapter(itemId: 'chapter-3', title: '第三章', volumeName: ''),
];

List<ComicImage> _images({int count = 6}) => List.generate(
  count,
  (index) => ComicImage(url: 'memory://comic/$index', width: 100, height: 200),
);

Widget _app({
  required ComicChapterLoader chapterLoader,
  required ComicImageProviderFactory provider,
  ThemeData? theme,
  EinkHardwareRepository? hardware,
}) => MaterialApp(
  theme:
      theme ??
      AppTheme.createTheme(Brightness.light, einkMode: einkModeNotifier.value),
  home: ComicReaderPage(
    bookId: 'comic-design',
    title: '漫画',
    chapters: _chapters,
    startIndex: 0,
    readerStore: MemoryReaderStore(),
    // 目录缓存走内存实现：默认 ChapterCacheStore 会打开 Hive，测试结束时
    // 留下它还等在安全存储上的超时计时器。
    cache: MemoryChapterCache(),
    chapterLoader: chapterLoader,
    imageProviderFactory: provider,
    einkHardwareRepository: hardware,
  ),
);

class _FakeComicEinkHardware implements EinkHardwareRepository {
  final ValueNotifier<int> _flash = ValueNotifier<int>(0);
  final StreamController<int> _volume = StreamController<int>.broadcast();
  int fullRefreshCalls = 0;
  int hardwareRefreshCalls = 0;
  bool volumeKeyEnabled = false;

  void emitVolumeKey(int direction) {
    if (!_volume.isClosed) _volume.add(direction);
  }

  void close() {
    _flash.dispose();
    if (!_volume.isClosed) unawaited(_volume.close());
  }

  @override
  Future<bool> isHardwareRefreshSupported() async => true;

  @override
  Future<String> vendorName() async => 'fake';

  @override
  Future<bool> refreshHardwareIfSupported() async {
    hardwareRefreshCalls++;
    return true;
  }

  @override
  Future<void> requestFullRefresh() async {
    fullRefreshCalls++;
    _flash.value++;
  }

  @override
  ValueListenable<int> get flashRequestListenable => _flash;

  @override
  Stream<int> get volumeKeyDirections => _volume.stream;

  @override
  void setOnVolumeKey(void Function(int direction)? callback) {}

  @override
  Future<void> setVolumeKeyEnabled(bool enabled) async {
    volumeKeyEnabled = enabled;
  }

  @override
  ReaderDevice createDeviceSession() => ReaderDevice();

  @override
  Future<void> keepScreenOn(bool on) async {}
}

class _TestImageProvider extends ImageProvider<_TestImageProvider> {
  final Future<ui.Image> future;
  _TestImageProvider(this.future);

  @override
  Future<_TestImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _TestImageProvider key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(
    future.then((image) => ImageInfo(image: image.clone())),
  );
}

class _PendingImageProvider extends ImageProvider<_PendingImageProvider> {
  final Future<ui.Image> future;
  _PendingImageProvider(this.future);

  @override
  Future<_PendingImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _PendingImageProvider key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(
    future.then((image) => ImageInfo(image: image.clone())),
  );
}

/// A valid 1x1 transparent PNG.
final _onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);
