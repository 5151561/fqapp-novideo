import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/services/fanqie_sync_service.dart';
import 'package:fqapp/widgets/mine/fanqie_account_card.dart';

void main() {
  Future<FanqieSync> create({String? cookie, bool linked = false}) async {
    SharedPreferences.setMockInitialValues({FanqieSync.linkedKey: linked});
    final sync = FanqieSync(
      sessionCookie: () async => cookie,
      historyEntry: (_) async => null,
      mergeHistory: (_) async => 0,
      directory: (_) async => const [],
    );
    await sync.init(observeLifecycle: false);
    return sync;
  }

  Future<void> pump(WidgetTester tester, FanqieSync sync, bool classic) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FanqieAccountCard(classic: classic, sync: sync),
          ),
        ),
      );

  for (final classic in [true, false]) {
    final label = classic ? 'classic' : 'archive';

    testWidgets('$label: no saved session offers login', (tester) async {
      final sync = await create();
      await pump(tester, sync, classic);
      await tester.pump();
      expect(find.text('登录番茄账号'), findsOneWidget);
      expect(find.byKey(const ValueKey('mine-fanqie-login')), findsOneWidget);
      expect(find.byKey(const ValueKey('mine-fanqie-sync-now')), findsNothing);
      expect(sync.linked, isFalse);
    });

    testWidgets('$label: expired login asks to log in again', (tester) async {
      final sync = await create(cookie: 'sessionid=x', linked: true);
      sync.status.value = sync.status.value.copyWith(
        loggedIn: false,
        needsLogin: true,
      );
      await pump(tester, sync, classic);
      expect(find.text('番茄登录已失效'), findsOneWidget);
      expect(find.text('重新登录'), findsOneWidget);
    });
  }

  testWidgets('a logged-in account shows sync state and a sync button', (
    tester,
  ) async {
    final sync = await create(cookie: 'sessionid=x', linked: true);
    sync.status.value = sync.status.value.copyWith(loggedIn: true);
    await pump(tester, sync, true);
    expect(find.text('番茄账号已登录'), findsOneWidget);
    expect(find.text('书架与进度同步已开启'), findsOneWidget);
    expect(find.byKey(const ValueKey('mine-fanqie-sync-now')), findsOneWidget);
    expect(find.byKey(const ValueKey('mine-fanqie-login')), findsNothing);
  });

  testWidgets('turned-off switches say so on the card', (tester) async {
    final sync = await create(cookie: 'sessionid=x', linked: true);
    await sync.setProgressEnabled(false);
    await sync.setShelfEnabled(false);
    sync.status.value = sync.status.value.copyWith(loggedIn: true);
    await pump(tester, sync, false);
    expect(find.text('同步已关闭，点此开启'), findsOneWidget);
  });
}
