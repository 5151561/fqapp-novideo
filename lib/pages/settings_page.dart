// Settings home.
//
// Layout ported from Wenku8_Flutter (revision ebcd7f1) `lib/pages.dart`
// SettingsPage: archive masthead + `FeatureEntry` section cards opening
// `ArchiveFeaturePage` option lists.
//
// Mechanical substitutions:
// - Upstream `LibraryState` settings are replaced by fqapp's preference
//   services; every fqapp setting, preference key and immediate-effect
//   behaviour is preserved (theme mode / e-ink / OLED, reading entry points,
//   listening, short drama playback, data and service pages).
// - `GlassSettingMenu` and the glass switch come from fqapp's vendored
//   `setting_menu.dart` / `glass_controls.dart`.
// - Upstream items fqapp does not have (force portrait, start page, combined
//   shelf, language, fonts, dictionaries, lane sync, widgets, frame rate,
//   low-performance mode) are intentionally absent, per the product
//   boundary: "do not add upstream settings fqapp lacks".
// - Haptics use fqapp's app-wide preference, shared by both UI styles (#303).
// - Windows keeps the existing two-pane `DesktopSettingsBody` inside the
//   archive shell so the desktop settings workflow is unchanged.

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:material_ui/material_ui.dart';

import '../services/book_open_preferences.dart';
import '../services/haptic_preferences.dart';
import '../services/library_store.dart';
import '../services/tablet_preferences.dart';
import '../widgets/settings/classic_settings_icons.dart';
import '../widgets/settings/settings_archive_rows.dart';
import '../widgets/settings/settings_widgets.dart';
import 'about_page.dart';
import 'ai_reading/settings/ai_settings_page.dart';
import 'api_service_page.dart';
import 'cached_books_page.dart';
import 'core_library_page.dart';
import 'library_backup_page.dart';
import 'multi_device_sync_page.dart';
import 'reader_preferences_page.dart';
import 'settings_category_page.dart';
import 'text_replacement_page.dart';

/// Settings home: a list of category entries (PiliPlus multi-level
/// navigation). Each category opens its own archive option page.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 开关读的是 ValueNotifier：先把持久化的值读出来，读到后自动重绘。
    unawaited(BookOpenPreferences.instance.load());
    return _buildContent(context);
  }

  Widget _buildContent(BuildContext context) {
    final categories = <SettingsCategory>[
      SettingsCategory(
        icon: SettingsCategoryIcons.appearance,
        title: '外观',
        subtitle: HapticPreferences.supported ? '平板模式、振动反馈' : '平板模式',
        items: [
          _tabletModeItem(),
          if (HapticPreferences.supported) _hapticsItem(),
        ],
      ),
      SettingsCategory(
        icon: SettingsCategoryIcons.reading,
        title: '阅读',
        subtitle: '阅读入口、正文替换、AI 阅读优化',
        items: [
          SettingsItem(
            icon: LucideIcons.book_open_check,
            title: '小说阅读器',
            subtitle: '阅读背景、翻页、字体与版面',
            onTap: (context, _) => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const ReaderPreferencesPage()),
            ),
          ),
          _shelfDirectReaderItem(),
          _discoverDirectReaderItem(),
          SettingsItem(
            icon: CupertinoIcons.textformat,
            title: '正文替换',
            subtitle: '自定义普通文本或正则替换规则',
            onTap: (context, _) => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const TextReplacementPage()),
            ),
          ),
          SettingsItem(
            icon: LucideIcons.sparkles,
            title: 'AI 阅读优化',
            subtitle: '校对、反馈保护、预校对与预算',
            onTap: (context, _) => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const AiSettingsPage()),
            ),
          ),
        ],
      ),
      SettingsCategory(
        icon: SettingsCategoryIcons.data,
        title: '数据',
        subtitle: '多端同步、备份与恢复、缓存与历史',
        itemsBuilder: (context) => [
          SettingsItem(
            icon: Icons.sync,
            title: '多端同步',
            subtitle: '仅同步番茄收藏和阅读记录',
            onTap: (context, _) => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const MultiDeviceSyncPage()),
            ),
          ),
          SettingsItem(
            icon: CupertinoIcons.folder,
            title: '备份与导入',
            subtitle: '本机备份、恢复与番茄书架导入',
            onTap: (context, _) => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const LibraryBackupPage()),
            ),
          ),
          SettingsItem(
            icon: CupertinoIcons.book,
            title: '小说离线缓存',
            subtitle: '离线续读、查看占用和清理缓存',
            onTap: (context, _) => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const CachedBooksPage()),
            ),
          ),
          _clearHistItem(),
        ],
      ),
      SettingsCategory(
        icon: CupertinoIcons.square_stack_3d_up,
        title: '核心库',
        subtitle: '查看、导入或恢复本机核心库',
        pageBuilder: (_) => const CoreLibraryPage(),
        items: const [],
      ),
      SettingsCategory(
        icon: SettingsCategoryIcons.service,
        title: '服务',
        subtitle: '本地接口地址与可用端点',
        pageBuilder: (_) => const ApiServicePage(),
        items: const [],
      ),
      SettingsCategory(
        icon: SettingsCategoryIcons.about,
        title: '关于',
        subtitle: '版本与应用信息',
        pageBuilder: (_) => const AboutPage(),
        items: const [],
      ),
    ];

    final classicCategories = [
      for (final category in categories) _classicCategory(category),
    ];
    return SettingsScaffold(
      title: '设置',
      body: ListView(
        key: const PageStorageKey('settings-classic'),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          SettingsGroupCard(
            children: [
              for (final category in classicCategories)
                SettingsRow(
                  key: ValueKey('settings-entry-${category.title}'),
                  icon: category.icon,
                  iconTile: true,
                  title: category.title,
                  subtitle: category.subtitle,
                  value: category.value,
                  onTap: () => _openCategory(context, category),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static SettingsCategory _classicCategory(SettingsCategory category) =>
      SettingsCategory(
        icon: classicSettingsIcon(category.title, category.icon),
        title: category.title,
        subtitle: category.subtitle,
        value: category.value,
        items: category.items,
        itemsBuilder: category.itemsBuilder,
        pageBuilder: category.pageBuilder,
      );

  static void _openCategory(BuildContext context, SettingsCategory cat) {
    final pageBuilder = cat.pageBuilder;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder:
            pageBuilder ??
            (_) => SettingsCategoryPage(
              title: cat.title,
              items: cat.items,
              itemsBuilder: cat.itemsBuilder,
            ),
      ),
    );
  }

  // ── 外观 ──────────────────────────────────────────────────────────────

  SettingsItem _tabletModeItem() => SettingsItem(
    icon: Icons.tablet_mac_outlined,
    title: '平板模式',
    rowBuilder: (context) => ValueListenableBuilder<bool>(
      valueListenable: TabletPreferences.instance.enabled,
      builder: (context, enabled, _) => SettingsToggleRow(
        icon: Icons.tablet_mac_outlined,
        title: '平板模式',
        description: '宽屏使用侧边导航和宽屏布局，窄窗口自动恢复紧凑布局',
        optimistic: false,
        value: enabled,
        onChanged: (value) async {
          try {
            await TabletPreferences.instance.setEnabled(value);
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('平板模式保存失败，请重试')));
            }
          }
        },
      ),
    ),
  );

  SettingsItem _hapticsItem() => SettingsItem(
    icon: CupertinoIcons.waveform,
    title: '振动反馈',
    rowBuilder: (context) => ValueListenableBuilder<bool>(
      valueListenable: HapticPreferences.instance,
      builder: (context, value, _) => SettingsToggleRow(
        key: const ValueKey('settings-haptics'),
        icon: CupertinoIcons.waveform,
        title: '振动反馈',
        description: '控制按钮与书架操作的振动，不影响系统键盘',
        value: value,
        onChanged: (enabled) async {
          final saved = await HapticPreferences.instance.setEnabled(enabled);
          if (!saved && context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('未能完整应用或保存振动设置，请重试')));
          }
        },
      ),
    ),
  );

  // ── 阅读 ──────────────────────────────────────────────────────────────

  /// 默认关＝现有行为（先进详情页）。听书/短剧与加载失败时仍停留在详情页。
  ///
  /// 书架的「我的书」和发现入口分成两条（issue #103）：书架里的书点开多半是
  /// 接着读，首页/搜索里的书往往还要先看简介，一条全局开关会让两边互相干扰。
  SettingsItem _shelfDirectReaderItem() => SettingsItem(
    icon: CupertinoIcons.book,
    title: '书架点书直接进入阅读',
    rowBuilder: (context) => ValueListenableBuilder<bool>(
      valueListenable: BookOpenPreferences.instance.shelfDirectReader,
      builder: (context, value, _) => SettingsToggleRow(
        icon: CupertinoIcons.book,
        title: '书架点书直接进入阅读',
        description: '在书架、阅读历史里点书时跳过详情页，接着上次进度读',
        value: value,
        onChanged: (v) => BookOpenPreferences.instance.setShelfDirectReader(v),
      ),
    ),
  );

  SettingsItem _discoverDirectReaderItem() => SettingsItem(
    icon: CupertinoIcons.search,
    title: '首页与搜索点书直接进入阅读',
    rowBuilder: (context) => ValueListenableBuilder<bool>(
      valueListenable: BookOpenPreferences.instance.discoverDirectReader,
      builder: (context, value, _) => SettingsToggleRow(
        icon: CupertinoIcons.search,
        title: '首页与搜索点书直接进入阅读',
        description: '在首页、搜索、榜单、作者页等入口点书时跳过详情页',
        value: value,
        onChanged: (v) =>
            BookOpenPreferences.instance.setDiscoverDirectReader(v),
      ),
    ),
  );

  // ── 数据 ──────────────────────────────────────────────────────────────

  SettingsItem _clearHistItem() => SettingsItem(
    icon: CupertinoIcons.trash,
    title: '清空历史',
    subtitle: '删除全部阅读历史与累计时长',
    onTap: (context, setState) => _confirmClear(
      context,
      '清空历史',
      '确定清空全部阅读历史与累计时长吗？',
      LibraryStore.instance.clearReadingData,
    ),
  );

  Future<void> _confirmClear(
    BuildContext context,
    String title,
    String message,
    Future<void> Function() action,
  ) async {
    final ok = await showSettingsConfirmDialog(
      context: context,
      title: title,
      message: message,
      confirmLabel: '清空',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await action();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('已清空')));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('清空失败，请重试')));
      }
    }
  }
}
