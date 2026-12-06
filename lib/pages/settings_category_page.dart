import 'package:cupertino_ui/cupertino_ui.dart';

import '../widgets/settings/classic_settings_icons.dart';
import '../widgets/settings/settings_widgets.dart';

/// Settings category entry (shown on the settings home page).
class SettingsCategory {
  final IconData icon;
  final String title;
  final String subtitle;
  final List<SettingsItem> items;

  /// 行会随全局偏好增删的分类用 builder：分类页每次重建都重新生成行。
  final List<SettingsItem> Function(BuildContext context)? itemsBuilder;

  /// When set, tapping the category opens [pageBuilder] directly instead of
  /// the generic category page.
  final WidgetBuilder? pageBuilder;

  final String? value;

  const SettingsCategory({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.items = const [],
    this.itemsBuilder,
    this.pageBuilder,
    this.value,
  });
}

/// One row inside a settings category page.
class SettingsItem {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget Function(BuildContext context)? trailingBuilder;
  final void Function(BuildContext context, StateSetter setState)? onTap;
  final Widget Function(BuildContext context)? rowBuilder;

  const SettingsItem({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.trailingBuilder,
    this.onTap,
    this.rowBuilder,
  });
}

/// Section code retained for compatibility with secondary settings pages.
String settingsCategoryCode(String title) => switch (title) {
  '外观' => 'SYSTEM / APPEARANCE',
  '阅读' => 'SYSTEM / READING',
  '核心库' => 'SYSTEM / CORE LIBRARY',
  '数据' => 'SYSTEM / STORAGE',
  '服务' => 'SYSTEM / SERVICE',
  '关于' => 'SYSTEM / ABOUT',
  _ => 'SYSTEM / SETTINGS',
};

/// The per-category settings page.
class SettingsCategoryPage extends StatefulWidget {
  final String title;
  final List<SettingsItem> items;
  final List<SettingsItem> Function(BuildContext context)? itemsBuilder;
  final String? code;

  const SettingsCategoryPage({
    super.key,
    required this.title,
    this.items = const [],
    this.itemsBuilder,
    this.code,
  });

  @override
  State<SettingsCategoryPage> createState() => _SettingsCategoryPageState();
}

class _SettingsCategoryPageState extends State<SettingsCategoryPage> {
  @override
  Widget build(BuildContext context) {
    final items = widget.itemsBuilder?.call(context) ?? widget.items;
    return SettingsScaffold(
      title: widget.title,
      showBack: Navigator.of(context).canPop(),
      body: ListView(
        key: PageStorageKey('settings-category-classic-${widget.title}'),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          SettingsGroupCard(
            children: [for (final item in items) _buildItem(item)],
          ),
        ],
      ),
    );
  }

  Widget _buildItem(SettingsItem item) {
    final rowBuilder = item.rowBuilder;
    if (rowBuilder != null) return rowBuilder(context);
    final trailing = item.trailingBuilder?.call(context) ?? item.trailing;
    return SettingsRow(
      icon: classicSettingsIcon(item.title, item.icon),
      iconTile: true,
      title: item.title,
      subtitle: item.subtitle,
      trailing: trailing,
      onTap: item.onTap == null ? null : () => item.onTap!(context, setState),
    );
  }
}

abstract final class SettingsCategoryIcons {
  static const appearance = CupertinoIcons.paintbrush;
  static const reading = CupertinoIcons.book;
  static const data = CupertinoIcons.folder;
  static const service = CupertinoIcons.wifi;
  static const about = CupertinoIcons.info;
}
