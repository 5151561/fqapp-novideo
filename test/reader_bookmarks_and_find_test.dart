import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/reader_bookmark_store.dart';
import 'package:fqapp/services/reader_preferences.dart';
import 'package:fqapp/widgets/reader/reader_bookmarks_panel.dart';
import 'package:fqapp/widgets/wenku/src/performance_preferences.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

const _mark = ReaderBookmark(
  bookId: 'book',
  chapterId: 'chapter',
  title: '第一章',
  text: '保存位置的摘录',
  sourceOffset: 17,
  createdAt: 123,
);

ReaderBookmark _at(int offset, {String bookId = 'book'}) => ReaderBookmark(
  bookId: bookId,
  chapterId: 'chapter',
  title: '第一章',
  text: '摘录 $offset',
  sourceOffset: offset,
  createdAt: offset,
);

Widget _host(Widget child) => MaterialApp(
  builder: (context, child) => PerformanceScope(
    preferences: const PerformancePreferences(enabled: true),
    child: MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(disableAnimations: true, highContrast: true),
      child: child!,
    ),
  ),
  home: Scaffold(body: child),
);

void main() {
  group('bookmark serialization', () {
    test('stable tuple identity is delimiter-safe and round trips', () {
      final copy = ReaderBookmark.fromMap(
        jsonDecode(jsonEncode(_mark.toMap())),
      )!;
      expect(copy.toMap(), _mark.toMap());
      expect(jsonDecode(copy.key), ['book', 'chapter', 17]);
      expect(_at(17).key, _mark.key);
      expect(_at(18).key, isNot(_mark.key));
      expect(
        ReaderBookmark.fromMap({..._mark.toMap(), 'text': '', 'title': ''}),
        isNotNull,
      );
    });

    test(
      'rejects malformed fields, non-finite/fractional/negative numbers',
      () {
        expect(ReaderBookmark.fromMap(null), isNull);
        expect(ReaderBookmark.fromMap(<dynamic>[]), isNull);
        for (final field in [
          'bookId',
          'chapterId',
          'title',
          'text',
          'sourceOffset',
          'createdAt',
        ]) {
          expect(
            ReaderBookmark.fromMap({..._mark.toMap()}..remove(field)),
            isNull,
          );
          expect(
            ReaderBookmark.fromMap({..._mark.toMap(), field: null}),
            isNull,
          );
        }
        for (final field in ['bookId', 'chapterId']) {
          expect(
            ReaderBookmark.fromMap({..._mark.toMap(), field: '  '}),
            isNull,
          );
        }
        for (final field in ['sourceOffset', 'createdAt']) {
          for (final invalid in [
            -1,
            .5,
            double.nan,
            double.infinity,
            double.negativeInfinity,
            '1',
          ]) {
            expect(
              ReaderBookmark.fromMap({..._mark.toMap(), field: invalid}),
              isNull,
            );
          }
          expect(
            ReaderBookmark.fromMap({..._mark.toMap(), field: 0.0}),
            isNotNull,
          );
        }
      },
    );
  });

  group('local plaintext bookmark storage', () {
    late Directory dir;
    late Box<dynamic> box;
    late ReaderBookmarkStore store;
    late bool wasReady;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('fqapp-reader-bookmarks-');
      Hive.init(dir.path);
      box = await Hive.openBox<dynamic>('reader_bookmarks_v1');
      wasReady = ReaderBookmarkStore.hiveReady;
      ReaderBookmarkStore.hiveReady = true;
      store = ReaderBookmarkStore(hive: Hive);
    });

    tearDown(() async {
      store.changes.dispose();
      ReaderBookmarkStore.hiveReady = wasReady;
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test(
      'serialized add/remove, book isolation, plaintext reopen and notification',
      () async {
        await Future.wait([
          store.add(_at(2)),
          store.add(_at(1)),
          store.add(_at(3, bookId: 'other')),
        ]);
        expect((await store.loadBook('book')).map((m) => m.sourceOffset), [
          2,
          1,
        ]);
        expect(store.changes.value, 3);
        await store.remove(_at(1).key);
        expect(store.changes.value, 4);
        await box.close();
        // Reopen through the original plaintext box without a platform key channel.
        box = await Hive.openBox<dynamic>('reader_bookmarks_v1');
        expect((await store.loadBook('book')).single.sourceOffset, 2);
        final reopened = ReaderBookmarkStore(hive: Hive);
        addTearDown(reopened.changes.dispose);
        expect((await reopened.loadBook('other')).single.sourceOffset, 3);
        expect(await Hive.boxExists('reader_bookmarks_v1'), isTrue);
        expect(await Hive.boxExists('reader_bookmarks_v1_enc'), isFalse);
      },
    );

    test(
      'cap refuses new records but permits same-anchor update; never evicts',
      () async {
        final limited = ReaderBookmarkStore(hive: Hive, maxEntries: 1);
        addTearDown(limited.changes.dispose);
        await limited.add(_mark);
        await expectLater(limited.add(_at(18)), throwsStateError);
        expect((await limited.loadBook('book')).single.toMap(), _mark.toMap());
        expect(limited.changes.value, 1);
        await limited.add(_at(17));
        expect((await limited.loadBook('book')).single.text, '摘录 17');
        await limited.remove(_mark.key);
        await limited.add(_at(18));
        expect((await limited.loadBook('book')).single.sourceOffset, 18);
        expect(() => ReaderBookmarkStore(maxEntries: 0), throwsArgumentError);
      },
    );

    test(
      'not-ready and open failures surface; retry is not poisoned',
      () async {
        ReaderBookmarkStore.hiveReady = false;
        await expectLater(store.loadBook('book'), throwsStateError);
        await expectLater(store.add(_mark), throwsStateError);
        await expectLater(store.remove(_mark.key), throwsStateError);
        ReaderBookmarkStore.hiveReady = true;
        final faulty = _FaultyHive(_FaultyBox(box))..failOpen = true;
        final failed = ReaderBookmarkStore(hive: faulty);
        addTearDown(failed.changes.dispose);
        await expectLater(failed.loadBook('book'), throwsStateError);
        expect(failed.changes.value, 0);
        faulty.failOpen = false;
        await failed.add(_mark);
        expect((await failed.loadBook('book')).single.key, _mark.key);
      },
    );

    test(
      'read, save and delete failures surface without false notifications',
      () async {
        final faultyBox = _FaultyBox(box);
        final failed = ReaderBookmarkStore(hive: _FaultyHive(faultyBox));
        addTearDown(failed.changes.dispose);
        faultyBox.failWrite = true;
        await expectLater(failed.add(_mark), throwsStateError);
        expect(failed.changes.value, 0);
        faultyBox.failWrite = false;
        await failed.add(_mark);
        faultyBox.failRead = true;
        await expectLater(failed.loadBook('book'), throwsStateError);
        faultyBox.failRead = false;
        faultyBox.failWrite = true;
        await expectLater(failed.remove(_mark.key), throwsStateError);
        expect(failed.changes.value, 1);
        expect((await failed.loadBook('book')).single.key, _mark.key);
        faultyBox.failWrite = false;
        await failed.remove(_mark.key);
        expect(await failed.loadBook('book'), isEmpty);
      },
    );

    test(
      'corrupt persisted records fail visibly and are not discarded',
      () async {
        await store.add(_mark);
        await box.put('broken', {'sourceOffset': -1});
        await expectLater(store.loadBook('book'), throwsFormatException);
        expect(box.length, 2);
        await box.delete('broken');
        expect((await store.loadBook('book')).single.key, _mark.key);
      },
    );
  });

  group('bookmark panel', () {
    testWidgets(
      'read errors preserve list; save errors retry and changes reload',
      (tester) async {
        final store = _PanelStore([_mark]);
        addTearDown(store.changes.dispose);
        var attempts = 0;
        await tester.pumpWidget(
          _host(
            ReaderBookmarksPanel(
              bookId: 'book',
              preset: ReaderThemePreset.light,
              store: store,
              onAdd: () async {
                if (++attempts == 1) throw StateError('save failed');
                final mark = _at(18);
                await store.add(mark);
                return mark;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('本书 1 条记录'), findsOneWidget);
        store.failRead = true;
        store.changes.value++;
        await tester.pumpAndSettle();
        expect(find.text('书签读取失败，请重试'), findsOneWidget);
        expect(find.text(_mark.text), findsOneWidget);
        store.failRead = false;
        await tester.tap(
          find.byKey(const ValueKey('reader-bookmarks-retry-read')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('reader-add-bookmark')));
        await tester.pumpAndSettle();
        expect(find.text('书签保存失败，请重试'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('reader-bookmarks-retry-action')),
        );
        await tester.pumpAndSettle();
        expect(attempts, 2);
        expect(find.text('本书 2 条记录'), findsOneWidget);
        expect(
          store.saves,
          1,
          reason: 'onAdd saves; panel must not double-save',
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets('initial failure is not an empty book and retry recovers', (
      tester,
    ) async {
      final store = _PanelStore([])..failRead = true;
      addTearDown(store.changes.dispose);
      await tester.pumpWidget(
        _host(
          ReaderBookmarksPanel(
            bookId: 'book',
            preset: ReaderThemePreset.light,
            store: store,
            onAdd: () async => null,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('本书 0 条记录'), findsNothing);
      expect(find.text('书签读取失败，请重试'), findsOneWidget);
      store.failRead = false;
      await tester.tap(
        find.byKey(const ValueKey('reader-bookmarks-retry-read')),
      );
      await tester.pumpAndSettle();
      expect(find.text('本书 0 条记录'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
      'delete always confirms; failure preserves bookmark and retry confirms again',
      (tester) async {
        final store = _PanelStore([_mark]);
        addTearDown(store.changes.dispose);
        await tester.pumpWidget(
          _host(
            ReaderBookmarksPanel(
              bookId: 'book',
              preset: ReaderThemePreset.light,
              store: store,
              onAdd: () async => null,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final delete = find.byKey(
          ValueKey('reader-bookmark-delete-${_mark.key}'),
        );
        await tester.tap(delete);
        await tester.pumpAndSettle();
        expect(store.deletes, 0);
        expect(find.byKey(const ValueKey('archive-confirm')), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('reader-bookmark-cancel-delete')),
        );
        await tester.pumpAndSettle();
        expect(store.records, hasLength(1));
        store.failDelete = true;
        await tester.tap(delete);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('reader-bookmark-confirm-delete')),
        );
        await tester.pumpAndSettle();
        expect(find.text('书签删除失败，请重试'), findsOneWidget);
        expect(store.records, hasLength(1));
        store.failDelete = false;
        await tester.tap(
          find.byKey(const ValueKey('reader-bookmarks-retry-action')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('archive-confirm')), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('reader-bookmark-confirm-delete')),
        );
        await tester.pumpAndSettle();
        expect(store.deletes, 2);
        expect(find.text('本书 0 条记录'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  });
}

/// Fault injection around a real plaintext Hive box, without a platform channel.
class _FaultyHive implements HiveInterface {
  _FaultyHive(this.wrapped);
  final _FaultyBox wrapped;
  bool failOpen = false;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (failOpen) throw StateError('open failed');
    if (invocation.memberName == #openBox) {
      return Future<Box<dynamic>>.value(wrapped);
    }
    if (invocation.memberName == #isBoxOpen) return true;
    if (invocation.memberName == #box) return wrapped;
    return super.noSuchMethod(invocation);
  }
}

class _FaultyBox implements Box<dynamic> {
  _FaultyBox(this.delegate);
  final Box<dynamic> delegate;
  bool failRead = false;
  bool failWrite = false;

  @override
  bool get isOpen => delegate.isOpen;
  @override
  int get length => delegate.length;
  @override
  Iterable<dynamic> get values {
    if (failRead) throw StateError('read failed');
    return delegate.values;
  }

  @override
  bool containsKey(dynamic key) => delegate.containsKey(key);
  @override
  Future<void> put(dynamic key, dynamic value) {
    if (failWrite) throw StateError('write failed');
    return delegate.put(key, value);
  }

  @override
  Future<void> delete(dynamic key) {
    if (failWrite) throw StateError('delete failed');
    return delegate.delete(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PanelStore extends ReaderBookmarkStore {
  _PanelStore(List<ReaderBookmark> records) : records = List.of(records);
  final List<ReaderBookmark> records;
  bool failRead = false;
  bool failDelete = false;
  int saves = 0;
  int deletes = 0;

  @override
  Future<List<ReaderBookmark>> loadBook(String bookId) async {
    if (failRead) throw StateError('read failed');
    return records.where((m) => m.bookId == bookId).toList();
  }

  @override
  Future<void> add(ReaderBookmark record) async {
    saves++;
    records.add(record);
    changes.value++;
  }

  @override
  Future<void> remove(String key) async {
    deletes++;
    if (failDelete) throw StateError('delete failed');
    records.removeWhere((m) => m.key == key);
    changes.value++;
  }
}
