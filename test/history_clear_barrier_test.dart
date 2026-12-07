import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/media_history_store.dart';
import 'package:fqapp/services/reader_history.dart';
import 'package:hive_ce/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final store = LibraryStore.instance;
  late Directory directory;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('fqapp-history-clear-');
    Hive.init(directory.path);
    await store.init();
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  for (final kind in ['book', 'manga']) {
    test('$kind save initiated before clear cannot restore history', () async {
      final saved = _save(store, kind, 'old');
      final cleared = store.clearHistory();
      await Future.wait([saved, cleared]);

      expect(store.historySnapshot(), isEmpty);
    });

    test('$kind queued saves stay cleared and a newer save survives', () async {
      final first = _save(store, kind, 'old-a');
      final second = _save(store, kind, 'old-b');
      final cleared = store.clearHistory();
      final newest = _save(store, kind, 'new');
      await Future.wait([first, second, cleared, newest]);

      final history = store.historySnapshot();
      expect(history, hasLength(1));
      expect(historyContentId(history.single), 'new');
      expect(history.single['kind'], kind);

      // Clearing history intentionally keeps the reading-time statistics.
      if (_hasPlaybackTime(kind)) {
        expect(_totalSeconds(store), 6);
      }
    });
  }

  for (final kind in ['manga']) {
    test(
      '$kind legacy progress copy cannot cross the clear boundary',
      () async {
        await Hive.box<dynamic>(
          'history',
        ).put('old', {'id': 'old', 'kind': kind, 'position': 12, 'time': 1});
        final pending = scopedHistoryStore(
          store,
          kind,
        ).updateProgress('old', 1, 0.5, position: 24);
        final cleared = store.clearHistory();
        await Future.wait([pending, cleared]);
        expect(store.historySnapshot(), isEmpty);
      },
    );
  }

  test('direct reading time started after clearing remains recorded', () async {
    await store.accumulateReadTime('old', 'book', 10);
    final cleared = store.clearReadingData();
    final newer = store.accumulateReadTime('new', 'book', 7);
    await Future.wait([cleared, newer]);

    expect(store.readTimeSnapshot().keys, ['new']);
    expect(_totalSeconds(store), 7);
  });
}

bool _hasPlaybackTime(String kind) =>
    kind == 'audio' || kind == 'video' || kind == 'manju';

Future<void> _save(LibraryStore store, String kind, String id) {
  final entry = <String, dynamic>{
    'id': id,
    'kind': kind,
    'chapterId': 'chapter',
    'episode': 0,
    'position': 12.0,
    'time': 3,
  };
  return ReaderHistory(
    kind == 'manga' ? scopedHistoryStore(store, kind) : store,
  ).save(entry);
}

double _totalSeconds(LibraryStore store) =>
    store.readTimeSnapshot().values.fold(
      0.0,
      (total, days) =>
          total + days.values.fold(0.0, (sum, seconds) => sum + seconds),
    );
