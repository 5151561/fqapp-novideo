import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/pages/settings_page.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:fqapp/services/shelf_view_store.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'support/routed_app.dart';

void main() {
  late Directory directory;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ShelfViewStore.instance.resetForTest();
    directory = await Directory.systemTemp.createTemp('fqapp-ui-preferences-');
    Hive.init(directory.path);
    final history = await Hive.openBox<dynamic>('history');
    await history.put('preserved-book', {
      'id': 'preserved-book',
      'kind': 'book',
      'title': '保留的阅读记录',
      'episode': 0,
      'progress': 0.25,
      'time': DateTime.now().millisecondsSinceEpoch,
    });
    await LibraryStore.instance.init();
    // 书架 tab 的数据来自本地收藏库，这里放一条与历史不同的作品。
    await ShelfStore.instance.init();
    await ShelfStore.instance.add(_shelfItem);
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  testWidgets('D02 failed history clear is reported without success feedback', (
    tester,
  ) async {
    _failPreferenceWrites(failClear: true);
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpWidget(const RoutedTestApp(home: SettingsPage()));
    await tester.tap(find.text('数据'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空历史'));
    await tester.pumpAndSettle();
    // 清空确认统一走 showSettingsConfirmDialog：破坏性确认键是 FilledButton，
    // 不再是旧的红色 TextButton。
    await tester.tap(find.widgetWithText(FilledButton, '清空'));
    for (var frame = 0; frame < 4; frame++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('清空失败，请重试'), findsOneWidget);
    expect(find.text('已清空'), findsNothing);
    expect(
      LibraryStore.instance.historySnapshot().single['id'],
      'preserved-book',
    );
  });
}

void _failPreferenceWrites({
  bool throws = false,
  bool failLoad = false,
  bool failClear = false,
}) {
  final original = SharedPreferencesStorePlatform.instance;
  SharedPreferences.resetStatic();
  SharedPreferencesStorePlatform.instance = _FailingWriteStore(
    throws: throws,
    failLoad: failLoad,
    failClear: failClear,
  );
  addTearDown(() {
    SharedPreferences.resetStatic();
    SharedPreferencesStorePlatform.instance = original;
  });
}

class _FailingWriteStore extends InMemorySharedPreferencesStore {
  _FailingWriteStore({
    required this.throws,
    required this.failLoad,
    required this.failClear,
  }) : super.withData({});

  final bool throws;
  final bool failLoad;
  final bool failClear;

  @override
  Future<bool> remove(String key) async =>
      failClear ? false : super.remove(key);

  @override
  Future<Map<String, Object>> getAll() async {
    if (failLoad) throw PlatformException(code: 'cannot-read-preferences');
    return super.getAll();
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (throws) throw PlatformException(code: 'cannot-save-preference');
    return false;
  }
}

/// 书架页宫格里的保留作品。
final _shelfItem = MediaItem(
  id: 'shelf-book',
  title: '书架保留的书',
  cover: '',
  author: '测试作者',
  badge: '',
  ep: '120',
  kind: 'book',
);
