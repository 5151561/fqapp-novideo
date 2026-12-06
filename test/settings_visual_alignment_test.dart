import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/pages/about_page.dart';
import 'package:fqapp/pages/api_service_page.dart';
import 'package:fqapp/pages/library_backup_page.dart';
import 'package:fqapp/pages/settings_page.dart';
import 'package:fqapp/services/app_theme.dart';
import 'package:fqapp/widgets/settings/settings_archive_page.dart';
import 'package:fqapp/widgets/settings/settings_widgets.dart';
import 'package:fqapp/widgets/wenku/wenku_ui.dart';

/// 设置与「我的」的 Wenku8 档案化收敛：首页是 ArchiveMasthead + 分类
/// FeatureEntry，分类页是 ArchiveFeaturePage + ContentPanel，控制件走
/// GlassSettingMenu / AppGlassSwitch；墨水屏仍退化为纯黑白。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    einkModeNotifier.value = true;
  });

  tearDown(() {
    einkModeNotifier.value = true;
  });

  Future<void> pumpSettings(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.createTheme(Brightness.light),
        home: const SettingsPage(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('设置首页使用档案刊头与分类 FeatureEntry', (tester) async {
    await pumpSettings(tester);

    expect(find.byType(ArchiveMasthead), findsOneWidget);
    expect(find.byType(FeatureEntry), findsWidgets);
    expect(find.text('设置'), findsOneWidget);
    // 听书 / 短剧分类已随功能移除。
    for (final title in ['听书', '短剧']) {
      expect(find.text(title, skipOffstage: false), findsNothing);
    }
    for (final title in ['外观', '主题', '阅读', '数据', '服务']) {
      await tester.scrollUntilVisible(
        find.text(title).hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(title), findsOneWidget);
    }

    await tester.scrollUntilVisible(
      find.text('外观').hitTestable(),
      -150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsArchivePage), findsOneWidget);
    expect(find.text('平板模式'), findsOneWidget);
    expect(find.text('主题模式'), findsNothing);
    expect(find.text('主题切换动画'), findsNothing);
    expect(find.text('OLED 纯黑'), findsNothing);
  });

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

  testWidgets('墨水屏下设置首页与分类页保持纯黑白可读', (tester) async {
    einkModeNotifier.value = true;
    await pumpSettings(tester);

    expect(find.byType(ArchiveMasthead), findsOneWidget);
    // 分类卡片白底；图标没有调色板着色，落到纯黑。
    final entry = find
        .ancestor(of: find.text('外观'), matching: find.byType(ContentPanel))
        .first;
    final panelMaterial = tester.widget<Material>(
      find.descendant(of: entry, matching: find.byType(Material)).first,
    );
    expect(panelMaterial.color, Colors.white);
    final icon = find
        .descendant(of: entry, matching: find.byType(ArchiveIcon))
        .first;
    expect(tester.widget<ArchiveIcon>(icon).color, isNull);
    final iconColor = IconTheme.of(tester.element(icon)).color!;
    expect([iconColor.r, iconColor.g, iconColor.b], [0, 0, 0]);
    expect(iconColor.a, greaterThan(.8));

    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();

    expect(find.text('平板模式'), findsOneWidget);
    final label = find.text('平板模式');
    final rendered = tester.widget<RichText>(
      find.descendant(of: label, matching: find.byType(RichText)).first,
    );
    expect((rendered.text as TextSpan).style?.color, Colors.black);
    expect(tester.takeException(), isNull);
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

  testWidgets('本地接口状态点走主题前景色，局域网开关走玻璃开关', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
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
        (widget) => widget is AppGlassSwitch && widget.semanticLabel == '局域网共享',
      ),
      findsOneWidget,
    );
    // 作为根页面时没有可返回的路由，不渲染返回键。
    expect(find.byTooltip('返回'), findsNothing);
  });

  testWidgets('设置主页被 push 时提供返回键', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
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
      MaterialApp(
        theme: AppTheme.createTheme(Brightness.light),
        home: const ApiServicePage(),
      ),
    );
    await tester.pumpAndSettle();
    final switchFinder = find.byWidgetPredicate(
      (widget) => widget is AppGlassSwitch && widget.semanticLabel == '局域网共享',
    );
    expect(tester.widget<AppGlassSwitch>(switchFinder).value, isFalse);

    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    expect(find.text('开启局域网共享'), findsOneWidget);
    expect(
      tester
          .widget<Semantics>(
            find
                .descendant(
                  of: switchFinder,
                  matching: find.byType(Semantics),
                )
                .first,
          )
          .properties
          .toggled,
      isFalse,
    );

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(tester.widget<AppGlassSwitch>(switchFinder).value, isFalse);
    expect(
      tester
          .widget<Semantics>(
            find
                .descendant(
                  of: switchFinder,
                  matching: find.byType(Semantics),
                )
                .first,
          )
          .properties
          .toggled,
      isFalse,
    );
  });

  testWidgets('备份与导入页改用档案分区与面板', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.createTheme(Brightness.light),
        home: const LibraryBackupPage(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ArchiveSection), findsNWidgets(3));
    expect(find.byType(ContentPanel), findsWidgets);
    // Backup and cloud sync entry points remain individually pinned.
    expect(find.byKey(const ValueKey('backup-export')), findsOneWidget);
    expect(find.byKey(const ValueKey('backup-import')), findsOneWidget);
    expect(find.byKey(const ValueKey('backup-webdav')), findsOneWidget);
    expect(find.byType(FeatureEntry), findsOneWidget);
    expect(find.text('导出备份'), findsOneWidget);
    expect(find.text('从备份文件恢复'), findsOneWidget);
    expect(find.text('WebDAV 同步'), findsOneWidget);
    expect(find.text('书架随你走'), findsOneWidget);
    expect(find.byType(SettingsSectionHeader), findsNothing);
    expect(find.byType(SettingsGroupCard), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('backup-fanqie')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('backup-fanqie')), findsOneWidget);
    expect(find.text('导入番茄书架'), findsOneWidget);
  });
}
