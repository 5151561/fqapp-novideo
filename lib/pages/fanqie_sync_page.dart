import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/fanqie_sync_api.dart';
import '../services/fanqie_sync_service.dart';
import '../widgets/home/home_design.dart';

void _snackOf(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(message)));
}

/// 打开番茄官方登录；成功后同步服务自行关联账号并开始首次同步。
/// 「我的」页卡片与本页共用。
Future<void> fanqieLogin(BuildContext context) async {
  try {
    final ok = await FanqieSync.instance.login(
      dark: Theme.of(context).brightness == Brightness.dark,
      eink: HomePalette.of(context).eink,
    );
    if (context.mounted) {
      _snackOf(context, ok ? '已登录番茄账号，正在同步书架和进度' : '未完成登录');
    }
  } catch (error) {
    if (context.mounted) _snackOf(context, '登录失败：$error');
  }
}

String describeFanqiePull(FanqiePullResult result) {
  if (result.isEmpty) return '已同步，番茄上没有新变化';
  return [
    if (result.shelfAdded > 0) '书架新增 ${result.shelfAdded} 本',
    if (result.shelfRemoved > 0) '移出 ${result.shelfRemoved} 本',
    if (result.progressUpdated > 0) '更新 ${result.progressUpdated} 本进度',
  ].join('，');
}

/// 先上传排队的改动，再强制拉取一次番茄书架与进度。
Future<void> fanqieSyncNow(BuildContext context) async {
  final sync = FanqieSync.instance;
  String message;
  try {
    await sync.flush();
    final result = await sync.pull(force: true);
    final status = sync.status.value;
    if (status.lastError != null) {
      message = status.lastError!;
    } else if (result == null) {
      message = sync.linked ? '同步已关闭' : '未登录番茄账号';
    } else {
      message = describeFanqiePull(result);
    }
  } on FanqieAuthExpired catch (error) {
    message = error.message;
  } catch (error) {
    message = '同步失败：$error';
  }
  if (context.mounted) _snackOf(context, message);
}

/// 番茄账号：登录状态、同步开关、立即同步与退出。从「我的」页账号卡片进入。
class FanqieSyncPage extends StatefulWidget {
  const FanqieSyncPage({super.key});

  @override
  State<FanqieSyncPage> createState() => _FanqieSyncPageState();
}

class _FanqieSyncPageState extends State<FanqieSyncPage> {
  final _sync = FanqieSync.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_sync.refreshLoginState());
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _login() => fanqieLogin(context);

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('退出番茄登录？'),
        content: const Text('会清除本机保存的番茄网页登录，书架和进度不再同步；本机书架和阅读记录保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _sync.logout();
      _snack('已退出番茄登录');
    } catch (error) {
      _snack('退出失败：$error');
    }
  }

  Future<void> _syncNow() => fanqieSyncNow(context);

  Future<void> _pullAfterEnable() async {
    try {
      final result = await _sync.pull(force: true);
      if (result != null) _snack(describeFanqiePull(result));
    } on FanqieSyncException catch (error) {
      _snack(error.message);
    } catch (_) {
      // The status row shows the failure.
    }
  }

  String _time(DateTime? time) {
    if (time == null) return '—';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${time.month}/${time.day} ${two(time.hour)}:${two(time.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('番茄账号')),
      body: ValueListenableBuilder<FanqieSyncStatus>(
        valueListenable: _sync.status,
        builder: (context, status, _) {
          final loggedIn = status.loggedIn == true;
          return ListView(
            children: [
              ListTile(
                leading: Icon(
                  loggedIn ? Icons.check_circle : Icons.account_circle_outlined,
                ),
                title: Text(
                  status.loggedIn == null
                      ? '正在检查登录…'
                      : status.needsLogin
                      ? '登录已失效，请重新登录'
                      : loggedIn
                      ? '已登录番茄账号'
                      : '未登录',
                ),
                subtitle: const Text('使用番茄官方网页登录，Cookie 只保存在本机'),
                trailing: loggedIn && !status.needsLogin
                    ? TextButton(onPressed: _logout, child: const Text('退出'))
                    : FilledButton(onPressed: _login, child: const Text('登录')),
              ),
              const Divider(),
              SwitchListTile(
                title: const Text('同步阅读进度'),
                subtitle: const Text('退出书籍后在后台上传一次（阅读中不发请求）；拉取时把番茄上更新的进度带回本机'),
                value: _sync.progressEnabled,
                onChanged: (value) async {
                  await _sync.setProgressEnabled(value);
                  if (mounted) setState(() {});
                  if (value) unawaited(_pullAfterEnable());
                },
              ),
              SwitchListTile(
                title: const Text('同步书架'),
                subtitle: const Text(
                  '番茄书架上的小说直接出现在本机书架，番茄上移出的也会移出；'
                  '在本应用加入 / 移出时同步回番茄',
                ),
                value: _sync.shelfEnabled,
                onChanged: (value) async {
                  await _sync.setShelfEnabled(value);
                  if (mounted) setState(() {});
                  if (value) unawaited(_pullAfterEnable());
                },
              ),
              const Divider(),
              ListTile(
                title: const Text('立即同步'),
                subtitle: Text(
                  '待上传：进度 ${status.pendingProgress} 本，书架 ${status.pendingShelf} 项\n'
                  '上次上传 ${_time(status.lastUpload)} · 上次拉取 ${_time(status.lastPull)}'
                  '${status.lastPull == null ? '' : '（书架 +${status.lastShelfAdded} −${status.lastShelfRemoved}，进度 ${status.lastPullApplied} 本）'}',
                ),
                isThreeLine: true,
                trailing: status.busy
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : IconButton(
                        icon: const Icon(Icons.sync),
                        onPressed: _sync.active ? _syncNow : null,
                      ),
              ),
              if (status.lastError != null)
                ListTile(
                  leading: const Icon(Icons.error_outline),
                  title: Text(status.lastError!),
                ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Text(
                  '说明：只同步番茄来源的小说；书旗、本地导入、漫画、听书、短剧不参与。'
                  '番茄只按章节记录进度，从番茄拉回的进度会从该章开头续读。'
                  '登录后默认开启书架和进度同步；启动、回到前台（最多 10 分钟一次）和点「立即同步」时读取番茄书架。'
                  '本地「清空书架」、备份恢复、多设备同步不会改动番茄书架。',
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
