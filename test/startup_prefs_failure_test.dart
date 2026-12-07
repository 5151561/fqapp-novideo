// #421: SharedPreferences is a required item on the local-data startup gate.
// A failed read must reach the retryable failure page instead of silently
// degrading like the optional preferences do.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/main.dart' as app;
import 'package:fqapp/services/ai_reading/ai_controller.dart';
import 'package:fqapp/services/app_log.dart';
import 'package:fqapp/services/shelf_group_store.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:fqapp/services/startup_failure.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

void main() {
  testWidgets(
    'a prefs read failure reaches the retryable gate and the retry reopens '
    'local data',
    (tester) async {
      final tempRoot = Directory.systemTemp.absolute;
      late Directory directory;
      await tester.runAsync(() async {
        directory = await tempRoot.createTemp('fqapp-prefs-failure-');
        Hive.init(directory.path);
        // Pre-open every box the real bootstrap opens. On the widget test's
        // fake-async path an unopened openBox never completes, which would hang
        // the gate instead of failing it.
        await Hive.openBox<dynamic>('history');
        await Hive.openBox<dynamic>('read_time');
        await ShelfStore.instance.init();
        await ShelfGroupStore.instance.init();
        await Hive.openBox<dynamic>('home_feed_cache_v1');
        await Hive.openBox<dynamic>('rank_cache_v1');
        await AiReadingController.instance.init();
      });
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => directory.path);

      final original = SharedPreferencesStorePlatform.instance;
      final platform = _FailingReads();
      SharedPreferencesStorePlatform.instance = platform;
      SharedPreferences.resetStatic();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        messenger.setMockMethodCallHandler(channel, null);
        SharedPreferences.resetStatic();
        SharedPreferencesStorePlatform.instance = original;
        await tester.runAsync(() async {
          await Hive.close();
          if (directory.absolute.parent.path != tempRoot.path) {
            throw StateError('Temporary directory escaped its parent');
          }
          await directory.delete(recursive: true);
        });
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: app.AppBootstrap(child: Text('local data ready')),
        ),
      );
      await tester.pumpAndSettle();

      // Prefs reads failed, and prefs is not optional: the gate stops on the
      // failure page instead of continuing with defaults.
      expect(platform.reads, greaterThan(0));
      expect(find.text('无法读取本地数据'), findsOneWidget);
      expect(find.text(StartupStage.sharedPreferences.hint), findsOneWidget);
      expect(
        AppLog.instance.entries.lastWhere((e) => e.tag == 'startup').message,
        allOf(contains('SharedPreferences'), contains('read-failed')),
      );
      expect(find.text('local data ready'), findsNothing);

      // Recover the store, then prove the retry entry re-runs the whole chain.
      platform.fail = false;
      await tester.tap(find.text('重试'));
      // 加载态是静态的墨水屏骨架，没有动画在排帧：`pumpAndSettle` 一帧就
      // 返回，而初始化链要推进一两秒假时钟才走完（实测；其中有靠定时器
      // 兜底的步骤）。这里按假时钟有界推进到闸门放行。
      final ready = find.text('local data ready');
      for (var i = 0; i < 100 && ready.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(platform.reads, greaterThan(1));
      expect(find.text('local data ready'), findsOneWidget);
      expect(find.text('无法读取本地数据'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

/// Fails every `getAll()` until [fail] is cleared, so the failing phase is
/// independent of how many consumers re-request SharedPreferences.
class _FailingReads extends InMemorySharedPreferencesStore {
  _FailingReads() : super.withData(const <String, Object>{});

  bool fail = true;
  int reads = 0;

  @override
  Future<Map<String, Object>> getAll() async {
    reads++;
    if (fail) {
      throw PlatformException(code: 'read-failed', message: 'cannot read');
    }
    return super.getAll();
  }
}
