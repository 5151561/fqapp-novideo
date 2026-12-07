import 'dart:async';

import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../pages/fanqie_sync_page.dart';
import '../../services/fanqie_sync_service.dart';
import '../../ui/core/eink/eink_loading.dart';
import '../home/home_design.dart';
import '../home/home_shelf.dart';
import '../wenku/wenku_ui.dart';

/// 「我的」页顶部的番茄账号卡片：未登录时直接登录，登录后显示同步状态。
///
/// 登录即关联账号，书架与阅读进度同步默认开启；点卡片进入番茄账号页调整
/// 开关或退出。Linux 没有官方登录能力，[supported] 为 false，调用方不放卡片。
class FanqieAccountCard extends StatefulWidget {
  const FanqieAccountCard({super.key, required this.classic, this.sync});

  /// 经典风格用平铺圆角卡，档案风格用 [ContentPanel]。
  final bool classic;

  /// 测试注入；生产用 [FanqieSync.instance]。
  final FanqieSync? sync;

  static bool get supported => true;

  @override
  State<FanqieAccountCard> createState() => _FanqieAccountCardState();
}

class _FanqieAccountCardState extends State<FanqieAccountCard> {
  FanqieSync get _sync => widget.sync ?? FanqieSync.instance;

  @override
  void initState() {
    super.initState();
    // 首次进入「我的」时读一次已保存的登录态（也会关联在别处登录过的账号）。
    if (_sync.status.value.loggedIn == null) {
      unawaited(_sync.refreshLoginState().catchError((_) => false));
    }
  }

  void _open() => context.push<void>(AppRoutes.fanqieSync);

  static String _time(DateTime time) {
    String two(int v) => v.toString().padLeft(2, '0');
    final now = DateTime.now();
    final sameDay =
        now.year == time.year && now.month == time.month && now.day == time.day;
    final clock = '${two(time.hour)}:${two(time.minute)}';
    return sameDay ? '今天 $clock' : '${time.month}/${time.day} $clock';
  }

  ({String title, String subtitle, bool loggedIn}) _describe(
    FanqieSyncStatus status,
  ) {
    if (status.loggedIn == null) {
      return (title: '番茄账号', subtitle: '正在检查登录…', loggedIn: false);
    }
    if (status.needsLogin) {
      return (title: '番茄登录已失效', subtitle: '重新登录后继续同步书架和进度', loggedIn: false);
    }
    if (status.loggedIn != true) {
      return (title: '登录番茄账号', subtitle: '登录后书架和阅读进度自动与番茄同步', loggedIn: false);
    }
    final String subtitle;
    if (status.busy) {
      subtitle = '正在同步…';
    } else if (!_sync.enabled) {
      subtitle = '同步已关闭，点此开启';
    } else if (status.lastError != null) {
      subtitle = status.lastError!;
    } else if (status.lastPull != null) {
      subtitle = '书架与进度已同步 · ${_time(status.lastPull!)}';
    } else {
      subtitle = '书架与进度同步已开启';
    }
    return (title: '番茄账号已登录', subtitle: subtitle, loggedIn: true);
  }

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final ink = widget.classic ? palette.ink : scheme.onSurface;
    final muted = widget.classic ? palette.muted : scheme.onSurfaceVariant;
    return ValueListenableBuilder<FanqieSyncStatus>(
      valueListenable: _sync.status,
      builder: (context, status, _) {
        final view = _describe(status);
        final checking = status.loggedIn == null;
        final Widget trailing;
        if (view.loggedIn) {
          trailing = status.busy
              ? const Padding(
                  padding: EdgeInsets.all(8),
                  child: EinkLoadingIndicator(label: '同步中', compact: true),
                )
              : IconButton(
                  key: const ValueKey('mine-fanqie-sync-now'),
                  tooltip: '立即同步',
                  icon: Icon(LucideIcons.refresh_cw, size: 19, color: ink),
                  onPressed: _sync.active ? () => fanqieSyncNow(context) : null,
                );
        } else {
          final label = status.needsLogin ? '重新登录' : '登录';
          trailing = widget.classic
              ? FilledButton(
                  key: const ValueKey('mine-fanqie-login'),
                  onPressed: checking ? null : () => fanqieLogin(context),
                  // 画出来仍是 40dp 高的紧凑按钮，触控热区 48dp——和已登录时的
                  // 同步图标按钮同高，两种状态下卡片一样高。
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.black,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(64, 40),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  child: Text(label),
                )
              : GlassTextButton(
                  key: const ValueKey('mine-fanqie-login'),
                  compact: true,
                  onPressed: checking ? null : () => fanqieLogin(context),
                  child: Text(label),
                );
        }
        final row = Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.black, width: 1.0),
              ),
              child: Icon(
                view.loggedIn ? LucideIcons.user_check : LucideIcons.user,
                size: 21,
                color: Colors.black,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    view.title,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    view.subtitle,
                    key: const ValueKey('mine-fanqie-status'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, height: 1.4, color: muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            trailing,
          ],
        );
        final semantics = Semantics(
          container: true,
          label: '${view.title}，${view.subtitle}',
          child: row,
        );
        if (!widget.classic) {
          return ContentPanel(
            key: const ValueKey('mine-fanqie-account'),
            onTap: _open,
            child: semantics,
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(homeGutter, 8, homeGutter, 12),
          child: HomePressable(
            key: const ValueKey('mine-fanqie-account'),
            onTap: _open,
            semanticLabel: '番茄账号',
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: palette.line, width: 0.6),
              ),
              child: semantics,
            ),
          ),
        );
      },
    );
  }
}
