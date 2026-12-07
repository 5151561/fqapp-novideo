import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/services/cached_library.dart';
import 'package:fqapp/services/chapter_cache_store.dart';
import 'package:hive_ce/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late ChapterCacheStore novels;
  late CachedLibrary library;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cached-library-');
    Hive.init(root.path);
    novels = ChapterCacheStore();
    library = CachedLibrary(novels: novels);
  });

  tearDown(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  Future<void> novel() async {
    await novels.saveBook(
      CachedBook(
        id: 'same',
        title: '小说',
        chapters: [Chapter(itemId: 'n', title: '正文', volumeName: '')],
      ),
    );
    await novels.write(
      bookId: 'same',
      chapterId: 'n',
      title: '正文',
      text: '正文',
      pinned: true,
    );
  }

  test(
    'a catalogue with a deleted body box cannot advertise readable chapters',
    () async {
      await novel();
      await Hive.close();
      await Hive.deleteBoxFromDisk('chapter_cache_v1');
      expect((await library.load()).entries, isEmpty);
      expect((await novels.stats()).chapterCount, 0);
      expect(await novels.cachedChapterIds('same'), isEmpty);
      expect(await novels.savedCatalogue('same'), isNotNull);
    },
  );

  test(
    'lazy reconciliation reads persisted bodies and repairs a same-count wrong index',
    () async {
      await novel();
      final catalog = Hive.box<dynamic>('chapter_cache_catalog_v1');
      final raw = Map<String, dynamic>.from(catalog.get('book:same') as Map);
      raw['cachedChapterIds'] = ['wrong'];
      raw['cachedByteCount'] = 1000;
      await catalog.put('book:same', raw);
      await Hive.close();
      final snapshot = await library.load();
      expect(snapshot.entries.single.cachedIds, {'n'});
      expect(snapshot.bytes, 6);
      expect(Hive.isBoxOpen('chapter_cache_v1'), isFalse);
    },
  );
}
