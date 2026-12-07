// 核心链路冒烟：冷启动 → 书城 → 详情 → 阅读器翻页 → 书架。
//
// 跑的是生产的 `FqApp`（真实路由、启动门、页面、仓库、解析），只换掉两样：
// 后端换成 [FakeBackend]（HTTP 层的假数据），Rust 核心不启动。
//
// 上设备：`FQAPP_DEBUG_APPLICATION_ID_SUFFIX=.debug flutter test integration_test/app_smoke_test.dart -d <device>`
//   （必须带后缀：跑完会卸载测试包，不带后缀卸掉的就是设备上的正式版，见 DEVELOPMENT.md）
// 宿主机：`flutter test test/e2e/app_smoke_host_test.dart`（同一份流程）

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/app/app.dart';
import 'package:fqapp/app/providers.dart';
import 'package:fqapp/pages/home_page.dart';
import 'package:fqapp/pages/reader_page.dart';
import 'package:fqapp/services/api_client.dart';
import 'package:fqapp/services/chapter_cache_store.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:fqapp/ui/features/book_detail/book_detail.dart';
import 'package:fqapp/ui/features/shelf/shelf.dart';
import 'package:fqapp/widgets/reader/reader_paged_view.dart';
import 'package:fqapp/widgets/shell_dock.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_backend.dart';

void main() => smokeMain();

/// [initializer] 为 null 时走生产的本地数据初始化（设备上就该如此）；宿主机没有
/// path_provider，由宿主入口传入一个把 Hive 指到临时目录的初始化。
///
/// [singletonRequests] 是宿主入口给 `ApiClient.instance` 接的记录器：链路上哪个
/// 页面绕过 provider 直接用了单例，请求路径就会落在这里。设备上单例走 Rust
/// 核心，没有地方可接，传 null。
void smokeMain({
  Future<void> Function()? initializer,
  List<String>? singletonRequests,
}) {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('冷启动 → 书城 → 详情 → 阅读器翻页 → 书架', (tester) async {
    final backend = FakeBackend();
    final api = ApiClient(
      client: backend.client,
      baseUrl: 'http://fake-backend.test',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: FqApp(backendStarter: () async {}, initializer: initializer),
      ),
    );

    // —— 冷启动：启动门放行，壳层与书城出现，推荐流里有假后端的那本书。
    await _pumpUntil(tester, find.byType(HomePage));
    expect(find.byType(ShellDock), findsOneWidget);
    // 设备上用的是应用的真实数据目录：上一轮跑剩下的条目会让断言失真，这一轮
    // 写进去的书架、历史、章节缓存也要在结束时清掉。
    await _removeFakeBook();
    addTearDown(_removeFakeBook);
    final card = find.text(FakeBackend.bookTitle);
    await _pumpUntil(tester, card, settled: true);

    // —— 书城 → 详情：详情页盖住底部 dock，目录来自假后端。
    await tester.tap(card.first);
    await _pumpUntil(tester, find.byType(BookDetailPage));
    await _pumpUntil(tester, find.textContaining('第1章'));
    expect(find.byType(ShellDock).hitTestable(), findsNothing);

    // —— 加入书架。
    await tester.tap(find.byKey(const Key('detail_shelf_button')));
    await _pumpUntil(tester, find.text('✓ 书架'));

    // —— 详情 → 阅读器：正文排版完成后停在第 1 页。
    await tester.tap(find.byKey(const Key('detail_read_button')));
    await _pumpUntil(tester, find.byType(ReaderPagedView));
    expect(find.byType(ReaderPage), findsOneWidget);
    int page() =>
        tester.widget<ReaderPagedView>(find.byType(ReaderPagedView)).pageIndex;
    final firstPage = page();

    // —— 翻页：点右侧区域往后翻一页，点左侧区域翻回来。
    final surface = tester.getRect(
      find.byKey(const ValueKey('reader-page-surface')),
    );
    await tester.tapAt(Offset(surface.right - 24, surface.center.dy));
    await _pumpUntil(
      tester,
      find.byType(ReaderPagedView),
      until: () {
        return page() == firstPage + 1;
      },
    );
    await tester.tapAt(Offset(surface.left + 24, surface.center.dy));
    await _pumpUntil(
      tester,
      find.byType(ReaderPagedView),
      until: () {
        return page() == firstPage;
      },
    );
    // 书城、热搜词、详情、目录、书评、正文都落在了假后端上。
    expect(
      backend.paths,
      containsAll(<String>[
        '/api/v1/recommend/homepage',
        '/api/v1/search/cue',
        '/api/v1/books/${FakeBackend.bookId}/detail',
        '/api/v1/books/${FakeBackend.bookId}/directory',
        '/api/v1/books/${FakeBackend.bookId}/comments',
        '/api/v1/chapters/${FakeBackend.chapterId(0)}/novel',
      ]),
    );

    // —— 返回：阅读器 → 详情 → 书城，dock 回来。
    await _back(tester);
    await _pumpUntil(tester, find.byType(BookDetailPage));
    expect(find.byType(ReaderPage), findsNothing);
    await _back(tester);
    await _pumpUntil(tester, find.byType(ShellDock).hitTestable());
    expect(find.byType(BookDetailPage), findsNothing);

    // —— 书架：刚才加入的书在书架里。
    await tester.tap(
      find.descendant(of: find.byType(ShellDock), matching: find.text('书架')),
    );
    await _pumpUntil(tester, find.byType(LibraryPage));
    await _pumpUntil(
      tester,
      find.descendant(
        of: find.byType(LibraryPage),
        matching: find.text(FakeBackend.bookTitle),
      ),
    );

    // —— 整条链路没有一个请求绕过 provider 走了单例（只在宿主机上查得到）。
    if (singletonRequests != null) {
      expect(singletonRequests, isEmpty, reason: '这些请求绕过了 apiClientProvider');
    }
  });
}

/// 逐帧泵到 [finder] 命中（且 [until] 成立）为止。
///
/// 不用 `pumpAndSettle`：书城的热搜词轮换、墨水屏全刷计时都会一直排帧，
/// 「等到没有帧」等不到头。
///
/// [settled] 为 true 时要求连续半秒都命中：推荐流的卡片刚出现的头几帧里还会
/// 重建一次（实测卡片一命中就点会落空），等它稳住再点。
Future<void> _pumpUntil(
  WidgetTester tester,
  Finder finder, {
  bool Function()? until,
  bool settled = false,
  Duration timeout = const Duration(seconds: 20),
}) async {
  const step = Duration(milliseconds: 50);
  final needed = settled ? 10 : 1;
  final deadline = DateTime.now().add(timeout);
  var hits = 0;
  while (true) {
    await tester.pump(step);
    final hit = finder.evaluate().isNotEmpty && (until == null || until());
    hits = hit ? hits + 1 : 0;
    if (hits >= needed) return;
    if (DateTime.now().isAfter(deadline)) {
      fail('等待超时：$finder${until == null ? '' : '（附加条件未成立）'}');
    }
  }
}

/// 把假书从书架、阅读历史和章节缓存里清掉。各库没开（启动失败）时什么都不做。
Future<void> _removeFakeBook() async {
  try {
    final shelf = ShelfStore.instance;
    await shelf.removeKeys([
      for (final record in shelf.records())
        if (record.item.id == FakeBackend.bookId) ShelfStore.keyOf(record.item),
    ]);
    await LibraryStore.instance.removeHistoryEntry(FakeBackend.bookId, 'book');
    await ChapterCacheStore.instance.clear(bookId: FakeBackend.bookId);
  } catch (_) {
    // 清理是尽力而为：不能让它盖住用例本身的失败。
  }
}

/// 系统返回键。
Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pump();
}
