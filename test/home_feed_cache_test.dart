import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/home_cell.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/services/home_feed_cache.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';

MediaItem _item(String id, {String kind = 'book'}) => MediaItem(
  id: id,
  title: '书 $id',
  cover: 'https://example.com/$id.jpg',
  author: '作者',
  badge: '12集',
  ep: '',
  kind: kind,
  tag: const MediaTag(text: '爆款', lightColors: ['#FF0000']),
  intro: '简介 $id',
  categories: const ['都市'],
);

void main() {
  setUpAll(() async {
    final directory = await Directory.systemTemp.createTemp(
      'fqapp-home-feed-cache-test-',
    );
    Hive.init(directory.path);
  });

  tearDown(() async {
    await Hive.close();
    HomeFeedCache.hiveReady = false;
  });

  test('media item JSON round trip preserves every rendered field', () {
    final item = _item('a1');
    final restored = MediaItemJson.fromJson(item.toJson());
    expect(restored, isNotNull);
    expect(restored!.id, item.id);
    expect(restored.title, item.title);
    expect(restored.cover, item.cover);
    expect(restored.author, item.author);
    expect(restored.badge, item.badge);
    expect(restored.kind, item.kind);
    expect(restored.tag?.text, '爆款');
    expect(restored.tag!.colorsFor(dark: false), item.tag!.lightColors);
    expect(restored.tag?.hasColors, isTrue);
    expect(restored.intro, item.intro);
    expect(restored.categories, item.categories);
  });

  test('a truncated record cannot resurrect an item', () {
    expect(MediaItemJson.fromJson({'id': 'x', 'tag': 3}), isNull);
  });

  test('save then load returns the stored snapshot', () async {
    HomeFeedCache.hiveReady = true;
    final cache = HomeFeedCache();
    await cache.save(2, [_item('a'), _item('b')], hasMore: true);
    final snapshot = cache.load(2);
    expect(snapshot, isNotNull);
    expect(snapshot!.items.map((item) => item.id), ['a', 'b']);
    expect(snapshot.hasMore, isTrue);
    await cache.close();
  });

  test('cells round trip and old stream layouts fall back', () async {
    HomeFeedCache.hiveReady = true;
    final cache = HomeFeedCache();
    const rankCell = HomeCell(
      showType: 511,
      name: '排行榜',
      id: 'rank-1',
      style: {'cover_size': 2},
      items: [],
      children: [
        HomeCell(
          showType: 512,
          name: '',
          id: '',
          style: {},
          items: [],
          children: [],
        ),
      ],
      url: 'dragon1967://rank',
      extra: {
        'rank_with_category_data': {'boards': 3},
      },
    );
    final gridCell = HomeCell(
      showType: 384,
      name: '猜你喜欢',
      id: '',
      style: const {},
      items: [_item('c1'), _item('c2')],
      children: const [],
    );
    await cache.save(
      4,
      [_item('c1'), _item('c2')],
      hasMore: true,
      cells: [rankCell, gridCell],
    );

    final snapshot = cache.load(4)!;
    expect(snapshot.cells, hasLength(2));

    final restoredRank = snapshot.cells.first;
    expect(restoredRank.showType, 511);
    expect(restoredRank.name, '排行榜');
    expect(restoredRank.id, 'rank-1');
    expect(restoredRank.url, 'dragon1967://rank');
    expect(restoredRank.style['cover_size'], 2);
    expect(restoredRank.extra['rank_with_category_data'], {'boards': 3});
    // Children recurse, so nested blocks survive the round trip too.
    expect(restoredRank.children, hasLength(1));
    expect(restoredRank.children.single.showType, 512);

    final restoredGrid = snapshot.cells.last;
    expect(restoredGrid.name, '猜你喜欢');
    expect(restoredGrid.items.map((item) => item.id), ['c1', 'c2']);
    // The card keeps its rendered fields, badge included.
    expect(restoredGrid.items.first.tag?.text, '爆款');

    // v1.0.205 wrote v2 cells before streamLayout existed. Their 385 order may
    // be corrupted, but the flat items and video position are still valid.
    final box = await Hive.openBox<dynamic>('home_feed_cache_v1');
    final raw = Map<String, dynamic>.from(box.get('4') as Map);
    expect(raw['streamLayout'], 1);
    raw.remove('streamLayout');
    await box.put('4', raw);
    final migrated = cache.load(4)!;
    expect(migrated.items.map((item) => item.id), ['c1', 'c2']);
    expect(migrated.cells, isEmpty);

    // The migration is scoped to stream layouts: a drama cell and a rank-only
    // record predate this marker too and must stay usable.
    final videoCell = HomeCell(
      showType: 407,
      name: '视频流',
      id: 'video-1',
      style: const {},
      items: [_item('video')],
      children: const [],
    );
    await cache.save(
      4,
      [_item('video')],
      hasMore: true,
      cells: [rankCell, videoCell],
    );
    final preservedRaw = Map<String, dynamic>.from(box.get('4') as Map);
    preservedRaw.remove('streamLayout');
    await box.put('4', preservedRaw);
    final preserved = cache.load(4)!;
    expect(preserved.cells.map((cell) => cell.showType), [511, 407]);
    expect(preserved.cells.first.name, '排行榜');
    expect(preserved.cells.last.name, '视频流');
    await cache.close();
  });

  test(
    'a snapshot without a cells field degrades to an empty cell list',
    () async {
      HomeFeedCache.hiveReady = true;
      final cache = HomeFeedCache();
      // save() without cells writes exactly the pre-cells record shape.
      await cache.save(7, [_item('a')], hasMore: true);

      // Pin the old format: the record on disk carries no `cells` key.
      final box = await Hive.openBox<dynamic>('home_feed_cache_v1');
      final raw = Map<String, dynamic>.from(box.get('7') as Map);
      expect(raw.containsKey('cells'), isFalse);

      final snapshot = cache.load(7)!;
      expect(snapshot.items.map((item) => item.id), ['a']);
      expect(snapshot.cells, isEmpty);
      await cache.close();
    },
  );

  test('load returns null before the box exists and after the TTL', () async {
    final cache = HomeFeedCache();
    expect(cache.load(0), isNull);

    HomeFeedCache.hiveReady = true;
    await cache.save(0, [_item('a')], hasMore: false);
    expect(cache.load(0), isNotNull);

    // Rewrite savedAt far into the past through the same box. Hive returns
    // the box singleton the cache already holds, so no reopen is needed.
    final box = await Hive.openBox<dynamic>('home_feed_cache_v1');
    final raw = Map<String, dynamic>.from(box.get('0') as Map);
    raw['savedAt'] =
        DateTime.now().millisecondsSinceEpoch -
        const Duration(days: 4).inMilliseconds;
    await box.put('0', raw);
    expect(cache.load(0), isNull);
    await cache.close();
  });

  // The book grid has no visible-card reporter. Its saved first id is not a
  // video-style resume point, so page one must replace the snapshot wholesale.
}
