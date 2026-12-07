import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/pages/about_page.dart';
import 'package:fqapp/pages/api_service_page.dart';
import 'package:fqapp/pages/settings_page.dart';
import 'package:fqapp/ui/core/theme/app_theme.dart';
import 'package:fqapp/widgets/settings/settings_archive_page.dart';
import 'package:fqapp/widgets/settings/settings_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/routed_app.dart';

/// 设置与「我的」的 Wenku8 档案化收敛：首页是 ArchiveMasthead + 分类
/// FeatureEntry，分类页是 ArchiveFeaturePage + ContentPanel，控制件走
/// GlassSettingMenu / AppGlassSwitch；墨水屏仍退化为纯黑白。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
  });

  Future<void> pumpSettings(WidgetTester tester) async {
    await tester.pumpWidget(
      RoutedTestApp(
        theme: AppTheme.createTheme(Brightness.light),
        home: const SettingsPage(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('设置首页可滚动到「关于」并打开关于页', (tester) async {
    await pumpSettings(tester);
    await tester.scrollUntilVisible(
      find.text('关于').hitTestable(),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('关于'), findsOneWidget);
    await tester.tap(find.text('关于'));
    await tester.pumpAndSettle();
    expect(find.byType(AboutPage), findsOneWidget);
  });

  testWidgets('清空历史使用破坏性确认框，确认键不再是红色文字按钮', (tester) async {
    await pumpSettings(tester);
    await tester.tap(find.text('数据'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空历史'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '清空'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '清空'), findsNothing);
    final confirm = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '清空'),
    );
    expect(
      confirm.style?.foregroundColor?.resolve(<WidgetState>{}),
      Colors.black,
    );
    expect(
      confirm.style?.side?.resolve(<WidgetState>{}),
      const BorderSide(color: Colors.black, width: 1),
    );
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('本地接口状态点走主题前景色，局域网开关带语义标签', (tester) async {
    await tester.pumpWidget(
      RoutedTestApp(
        theme: AppTheme.createTheme(Brightness.light),
        home: const ApiServicePage(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SettingsArchivePage), findsOneWidget);
    expect(find.text('已停止'), findsOneWidget);
    final dotFinder = find.byKey(const ValueKey('api-status-dot'));
    final dot = tester.widget<Container>(dotFinder);
    // 页面在 WenkuScope 之上构建，颜色取自页面自身的 colorScheme。
    final scheme = Theme.of(
      tester.element(find.byType(ApiServicePage)),
    ).colorScheme;
    final dotColor = (dot.decoration! as BoxDecoration).color;
    expect(dotColor, scheme.onSurfaceVariant);
    expect(dotColor, Colors.black);
    expect(dotColor, isNot(Colors.green), reason: '停止状态不再使用 Material 绿');
    expect(
      find.byWidgetPredicate(
        (widget) => widget is SettingsSwitch && widget.semanticLabel == '局域网共享',
      ),
      findsOneWidget,
    );
    // 作为根页面时没有可返回的路由，不渲染返回键。
    expect(find.byTooltip('返回'), findsNothing);
  });

  testWidgets('设置主页被 push 时提供返回键', (tester) async {
    await tester.pumpWidget(
      RoutedTestApp(
        theme: AppTheme.createTheme(Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
                ),
                child: const Text('打开设置'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开设置'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回'), findsOneWidget);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('打开设置'), findsOneWidget);
    expect(find.byType(SettingsPage), findsNothing);
  });

  testWidgets('局域网共享在确认前不乐观打开', (tester) async {
    await tester.pumpWidget(
      RoutedTestApp(
        theme: AppTheme.createTheme(Brightness.light),
        home: const ApiServicePage(),
      ),
    );
    await tester.pumpAndSettle();
    final switchFinder = find.byWidgetPredicate(
      (widget) => widget is SettingsSwitch && widget.semanticLabel == '局域网共享',
    );
    expect(tester.widget<SettingsSwitch>(switchFinder).value, isFalse);

    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    expect(find.text('开启局域网共享'), findsOneWidget);
    expect(
      tester
          .widget<Switch>(
            find.descendant(of: switchFinder, matching: find.byType(Switch)),
          )
          .value,
      isFalse,
    );

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(tester.widget<SettingsSwitch>(switchFinder).value, isFalse);
    expect(
      tester
          .widget<Switch>(
            find.descendant(of: switchFinder, matching: find.byType(Switch)),
          )
          .value,
      isFalse,
    );
  });
}
