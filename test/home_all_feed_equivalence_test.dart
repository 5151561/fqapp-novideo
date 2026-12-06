import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/pages/home_provider.dart';
import 'package:fqapp/services/api_client.dart';

/// 「全部」页的来源基线：推荐流为主，漫画搜索是降级与翻页时的补充来源。
/// 首次页（推荐流不可用）与翻页共用同一份组装实现，这组测试锁定结果
/// 顺序、跨页去重、分页游标与错误透传，并确认不再请求短剧/漫剧/听书。
void main() {
  test('首屏与翻页都不再请求短剧、漫剧、听书', () async {
    final queries = <String>[];
    final removedLoaders = <String>[];
    final tabTypes = <int>{};
    final provider = NotifierProvider<HomeNotifier, HomeState>(
      () => HomeNotifier(
        homepageLoader:
            ({int tabType = 2, int offset = 0, String? sessionId}) async {
              tabTypes.add(tabType);
              return HomepagePage(
                items: [_item('b$offset')],
                nextOffset: offset == 0 ? 5 : null,
                sessionId: 's',
              );
            },
        searchLoader: (query, {int page = 1}) async {
          queries.add(query);
          return const <SearchTab>[];
        },
        audioSearchLoader: ({int offset = 0}) async {
          removedLoaders.add('听书');
          return const <SearchTab>[];
        },
        manjuSearchLoader: ({int offset = 0}) async {
          removedLoaders.add('漫剧');
          return const <SearchTab>[];
        },
      ),
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(provider.notifier);

    await notifier.load();
    await notifier.loadMore();
    await notifier.loadMore();

    expect(container.read(provider).items.map((item) => item.id), ['b0', 'b5']);
    expect(removedLoaders, isEmpty);
    expect(queries.toSet().difference({'小说', '漫画'}), isEmpty);
    expect(tabTypes, {2});
    expect(container.read(provider).hasMore, isFalse);
  });

  test('降级首屏只用漫画搜索兜底', () async {
    final provider = _provider(
      homepageLoader: _failingHomepage('推荐流不可用'),
      searchLoader: (query, {int page = 1}) async => switch (query) {
        // 已下线的类型即使上游还有结果，也不会被请求或混入。
        '短剧' => [
          SearchTab(
            title: '短剧',
            items: [_item('v1', kind: 'video')],
          ),
        ],
        '听书' => [
          SearchTab(
            title: '听书',
            items: [_item('a1', kind: 'audio')],
          ),
        ],
        _ => const <SearchTab>[],
      },
      mangaSearchLoader: ({int offset = 0}) async => [
        SearchTab(
          title: '漫画',
          items: [
            _item('g1', kind: 'manga'),
            _item('g2', kind: 'manga'),
          ],
          hasMore: true,
          nextOffset: 17,
        ),
      ],
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(provider.notifier).load();

    final state = container.read(provider);
    expect(state.error, isNull);
    expect(state.items.map((item) => item.id), ['g1', 'g2']);
    expect(state.hasMore, isTrue);
  });

  test('翻页沿用首屏游标并追加第二页（跨页去重），到底后停止', () async {
    final mangaOffsets = <int>[];
    final provider = _provider(
      homepageLoader: _failingHomepage('推荐流不可用'),
      searchLoader: (query, {int page = 1}) async => const <SearchTab>[],
      mangaSearchLoader: ({int offset = 0}) async {
        mangaOffsets.add(offset);
        return [
          SearchTab(
            title: '漫画',
            items: offset == 0
                ? [_item('g1', kind: 'manga')]
                // 第二页重复 g1：跨页去重必须只保留第一张。
                : [_item('g2', kind: 'manga'), _item('g1', kind: 'manga')],
            hasMore: offset == 0,
            nextOffset: offset == 0 ? 17 : null,
          ),
        ];
      },
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(provider.notifier);

    await notifier.load();
    expect(container.read(provider).items.map((item) => item.id), ['g1']);

    await notifier.loadMore();

    // 漫画沿用首屏的 next_offset。
    expect(mangaOffsets, [0, 17]);
    expect(container.read(provider).items.map((item) => item.id), ['g1', 'g2']);

    await notifier.loadMore();
    expect(container.read(provider).items.map((item) => item.id), ['g1', 'g2']);
    expect(mangaOffsets, [0, 17], reason: 'has_more=false 后不得重复拉漫画旧页');
    expect(container.read(provider).hasMore, isFalse);
  });

  test('翻页把推荐源放在首位，并用上一页的 offset 续拉', () async {
    final homepageOffsets = <int>[];
    final provider = _provider(
      homepageLoader:
          ({int tabType = 2, int offset = 0, String? sessionId}) async {
            if (tabType != 2) {
              return _emptyPage();
            }
            homepageOffsets.add(offset);
            return offset == 0
                ? HomepagePage(
                    items: [_item('b1')],
                    nextOffset: 5,
                    sessionId: 'session-0',
                  )
                : HomepagePage(
                    items: [_item('b2')],
                    nextOffset: null,
                    sessionId: 'session-5',
                  );
          },
      searchLoader: (query, {int page = 1}) async => const <SearchTab>[],
      mangaSearchLoader: ({int offset = 0}) async => [
        SearchTab(
          title: '漫画',
          items: [_item('g1', kind: 'manga')],
        ),
      ],
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(provider.notifier);

    await notifier.load();
    // 推荐流可用时首屏只显示自己的区块，不混排。
    expect(container.read(provider).items.map((item) => item.id), ['b1']);

    await notifier.loadMore();

    expect(homepageOffsets, [0, 5]);
    // 翻页路径把推荐源排在漫画之前。
    expect(container.read(provider).items.map((item) => item.id), [
      'b1',
      'b2',
      'g1',
    ]);
  });

  test('推荐流返回空页时仍占用首组，且小说搜索页从第 2 页续拉', () async {
    final novelPages = <int>[];
    final provider = _provider(
      // 推荐流成功回答，但这一页没有任何卡片/区块。
      homepageLoader:
          ({int tabType = 2, int offset = 0, String? sessionId}) async =>
              _emptyPage(),
      searchLoader: (query, {int page = 1}) async {
        if (query == '小说') novelPages.add(page);
        return const <SearchTab>[];
      },
      mangaSearchLoader: ({int offset = 0}) async => [
        SearchTab(
          title: '漫画',
          items: [_item('g1', kind: 'manga')],
          hasMore: true,
          nextOffset: 17,
        ),
      ],
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(provider.notifier);

    await notifier.load();
    expect(container.read(provider).items.map((item) => item.id), ['g1']);
    expect(novelPages, [1]);

    await notifier.loadMore();

    // 首屏的搜索兜底已经消费了小说搜索第 1 页，翻页必须从第 2 页开始。
    expect(novelPages, [1, 2]);
  });

  test('所有来源都失败时首屏报错，而不是交出空页', () async {
    final provider = _provider(
      homepageLoader: _failingHomepage('推荐流不可用'),
      searchLoader: (query, {int page = 1}) async =>
          throw StateError('$query 搜索失败'),
      mangaSearchLoader: ({int offset = 0}) async => throw StateError('漫画搜索失败'),
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(provider.notifier).load();

    final state = container.read(provider);
    expect(state.items, isEmpty);
    expect(state.error, isNotNull);
    expect(state.hasMore, isFalse);
  });

  test('推荐源失败不影响漫画兜底', () async {
    final provider = _provider(
      homepageLoader: _failingHomepage('推荐流不可用'),
      searchLoader: (query, {int page = 1}) async =>
          throw StateError('$query 搜索失败'),
      mangaSearchLoader: ({int offset = 0}) async => [
        SearchTab(
          title: '漫画',
          items: [_item('g1', kind: 'manga')],
        ),
      ],
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(provider.notifier).load();

    final state = container.read(provider);
    expect(state.error, isNull);
    expect(state.items.map((item) => item.id), ['g1']);
  });

  test('首屏各源都成功但都没结果时接受空页（与翻页的判定不同）', () async {
    final provider = _provider(
      homepageLoader: _failingHomepage('推荐流不可用'),
      searchLoader: (query, {int page = 1}) async => const <SearchTab>[],
      mangaSearchLoader: ({int offset = 0}) async => const <SearchTab>[],
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(provider.notifier).load();

    final state = container.read(provider);
    expect(state.error, isNull);
    expect(state.items, isEmpty);
    expect(state.hasMore, isFalse);
  });

  test('翻页时推荐源失败且漫画为空要报错，不能谎报已到底', () async {
    final provider = _provider(
      homepageLoader:
          ({int tabType = 2, int offset = 0, String? sessionId}) async =>
              HomepagePage(
                items: [_item('b1')],
                nextOffset: null,
                sessionId: null,
              ),
      searchLoader: (query, {int page = 1}) async {
        if (query == '小说') throw StateError('小说搜索失败');
        return const <SearchTab>[];
      },
      mangaSearchLoader: ({int offset = 0}) async => const <SearchTab>[],
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(provider.notifier);

    await notifier.load();
    expect(container.read(provider).hasMore, isTrue);

    await notifier.loadMore();

    final state = container.read(provider);
    // 已有内容保留，错误交给流尾重试；hasMore 不能停在 true 让页面自动重试。
    expect(state.items.map((item) => item.id), ['b1']);
    expect(state.error, isNotNull);
    expect(state.hasMore, isFalse);
  });
}

NotifierProvider<HomeNotifier, HomeState> _provider({
  required HomepageLoader homepageLoader,
  required SearchTabsLoader searchLoader,
  required CategorySearchLoader mangaSearchLoader,
}) => NotifierProvider<HomeNotifier, HomeState>(
  () => HomeNotifier(
    homepageLoader: homepageLoader,
    searchLoader: searchLoader,
    mangaSearchLoader: mangaSearchLoader,
  ),
);

/// 推荐流（tab_type=2）失败，其余 tab_type 一律返回空页。
HomepageLoader _failingHomepage(String recommendationError) =>
    ({int tabType = 2, int offset = 0, String? sessionId}) async {
      if (tabType == 2) throw StateError(recommendationError);
      return _emptyPage();
    };

HomepagePage _emptyPage() =>
    const HomepagePage(items: [], nextOffset: null, sessionId: null);

MediaItem _item(String id, {String kind = 'book'}) => MediaItem(
  id: id,
  title: id,
  cover: '',
  author: '',
  badge: '',
  ep: '',
  kind: kind,
);
