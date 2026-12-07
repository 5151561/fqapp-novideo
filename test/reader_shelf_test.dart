import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/chapter_media.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/pages/comic_reader_page.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:fqapp/widgets/comic/comic_chrome_button.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';
import 'support/routed_app.dart';

/// 阅读器内「加入书架」（issue #103）：小说阅读器与漫画阅读器都不再依赖详情页。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'reader_page_mode': 'scroll'});
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    directory = await Directory.systemTemp.createTemp('fqapp-reader-shelf-');
    Hive.init(directory.path);
    await LibraryStore.instance.init();
    await ShelfStore.instance.init();
  });

  tearDown(() async {
    // 仍挂着的页面会留着 box 监听，Hive.close() 可能永远等不到；设个上限兜底。
    await Hive.close().timeout(
      const Duration(seconds: 10),
      onTimeout: () => const <void>[],
    );
    try {
      await directory.delete(recursive: true);
    } catch (_) {
      // 临时目录清了就清了，失败只是噪音。
    }
  });

  testWidgets('漫画阅读器里可以直接加入书架', (tester) async {
    await tester.pumpWidget(
      RoutedTestApp(
        home: ComicReaderPage(
          bookId: 'comic-shelf',
          title: '漫画测试书',
          chapters: _chapters,
          startIndex: 0,
          readerStore: MemoryReaderStore(),
          cache: MemoryChapterCache(),
          chapterLoader: (chapter) async => const [
            ComicImage(url: 'memory://page-1'),
          ],
          imageProviderFactory: (_) => MemoryImage(_transparentPng),
        ),
      ),
    );
    await tester.pump();
    // 图片解码走真实异步，fake-async 的 pumpAndSettle 等不到它。
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();

    final button = find.byKey(const Key('comic_reader_shelf_button'));
    expect(button, findsOneWidget);
    // 漫画顶栏改用项目自有 chrome（HomePressable + Lucide），书架键位挂在
    // ComicChromeButton 上，tooltip 不再是 Material IconButton 的属性。
    expect(tester.widget<ComicChromeButton>(button).tooltip, '加入书架');

    await _tapShelf(tester, button);

    expect(ShelfStore.instance.contains('manga', 'comic-shelf'), isTrue);
    expect(find.text('已加入书架'), findsOneWidget);
    expect(tester.widget<ComicChromeButton>(button).tooltip, '已在书架');
  });
}

/// 入架的界面反馈不等落盘，点完推一帧就能断言。
///
/// 点击放进 `runAsync` 只为让 Hive 的文件写入跑在真实事件循环里：留在 fake-async
/// 里它永远走不完，`tearDown` 的 `Hive.close()` 会一直等到超时。
Future<void> _tapShelf(WidgetTester tester, Finder button) async {
  await tester.runAsync(() => tester.tap(button));
  await tester.pump();
}

final _chapters = [
  Chapter(itemId: 'chapter-1', title: '第一章', volumeName: '正文'),
];

/// 1×1 透明 PNG：漫画占位图不必真的联网。
final _transparentPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/'
  'q842iQAAAABJRU5ErkJggg==',
);
