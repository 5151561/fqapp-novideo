// 本地接口服务台（fqapp 专有功能，上游没有对应页面）。
//
// Two presentations, one console. Classic restores the pre-#291
// `SettingsScaffold` layout from fqapp-backup@f329399 (Material rows, stock
// `TextButton` probe, `SettingsSwitch`); archive keeps the ported Wenku8
// `ArchiveFeaturePage` surfaces (`ContentPanel`, `GlassTextButton`,
// `GlassControls.toggle`). The backend probe, LAN sharing, copy behaviour and
// `SettingsArchivePage` shell (which also drops the back affordance in the
// Windows right pane) are shared by both.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app/providers.dart';
import '../app/routes.dart';
import '../services/backend_service.dart';
import '../services/lan_share_preferences.dart';
import '../widgets/home/home_design.dart';
import '../widgets/settings/settings_adaptive.dart';
import '../widgets/settings/settings_archive_page.dart';
import '../widgets/settings/settings_widgets.dart';
import '../widgets/wenku/wenku_ui.dart';

/// Local API service console.
///
/// The backend exposes a read-only HTTP API on loopback so external readers
/// (Legado book sources, local tooling) can consume it. There is no built-in
/// Web UI any more: this page is the only place the interface is described.
///
/// Deliberately short. Three things matter here — is it running, what address
/// do I paste elsewhere, and let me check that address actually answers. The
/// endpoint list is a reference, so it stays collapsed until asked for.
class ApiServicePage extends ConsumerStatefulWidget {
  const ApiServicePage({super.key});

  @override
  ConsumerState<ApiServicePage> createState() => _ApiServicePageState();
}

class _ApiServicePageState extends ConsumerState<ApiServicePage> {
  // Dependencies are resolved once, while the element is mounted: `ref` must
  // not be touched from dispose() or after an await that outlives the page.
  late final LanSharePreferences _lanSharePreferences;
  late final BackendService _backendService;

  String _status = '';
  bool _checking = false;
  bool _switching = false;
  bool _lanShare = false;
  bool _showEndpoints = false;

  /// Device-pool size reported by `/health`; null until the first answer.
  int? _devices;

  /// Result of the manual connectivity check, null when never run.
  String? _probeResult;
  bool _probeOk = false;

  /// LAN addresses of this device, most likely WiFi first. Empty while sharing
  /// is off or the lookup failed.
  List<String> _lanAddresses = const [];

  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _lanSharePreferences = ref.read(lanSharePreferencesProvider);
    _backendService = ref.read(backendServiceProvider);
    _loadShareState();
    _refresh();
  }

  Future<void> _loadShareState() async {
    await _lanSharePreferences.load();
    final enabled = _lanSharePreferences.enabled.value;
    final addresses = enabled ? await _detectLanAddresses() : const <String>[];
    if (!mounted) return;
    setState(() {
      _lanShare = enabled;
      _lanAddresses = addresses;
    });
  }

  /// IPv4 addresses of up-link interfaces.
  ///
  /// `NetworkInterface.list` enumerates every interface, including loopback and
  /// (on Android) cellular/tunnel ones. Only usable LAN addresses are useful to
  /// show, so link-local and loopback are filtered out and the result is
  /// ordered with private ranges first.
  static Future<List<String>> _detectLanAddresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      final found = <String>[];
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (!address.isLoopback) found.add(address.address);
        }
      }
      found.sort((a, b) {
        int rank(String ip) => ip.startsWith('192.168.')
            ? 0
            : ip.startsWith('10.')
            ? 1
            : ip.startsWith('172.')
            ? 2
            : 3;
        return rank(a).compareTo(rank(b));
      });
      return found;
    } catch (_) {
      return const [];
    }
  }

  String get _base {
    final base = _backendService.baseUrl;
    return base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  }

  /// Port the core is bound to, taken from [baseUrl] so the LAN rows and the
  /// loopback row cannot disagree.
  String get _listenPort {
    final parts = Uri.tryParse(_base);
    if (parts == null || parts.port == 0) return '';
    return '${parts.port}';
  }

  /// Reads `/health` once and keeps both the verdict and the device count.
  ///
  /// The count is the only real signal `/health` carries, so showing「运行中」
  /// alone threw it away. It does not touch upstream or the device pool's
  /// rotating budget, which is why the probe uses it instead of a search.
  Future<void> _refresh() async {
    if (_checking) return;
    setState(() => _checking = true);
    int? devices;
    var ok = false;
    try {
      final base = _backendService.baseUrl;
      final response = await _backendService.transport.send(
        'GET',
        Uri.parse('$base/health'),
        timeout: const Duration(seconds: 3),
      );
      if (response.statusCode == 200) {
        ok = true;
        try {
          final decoded = jsonDecode(utf8.decode(response.body));
          if (decoded is Map && decoded['devices'] is num) {
            devices = (decoded['devices'] as num).toInt();
          }
        } catch (_) {
          // A body we cannot parse still proves the listener answered.
        }
      }
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      _status = ok ? '运行中' : '已停止';
      _devices = devices;
      _checking = false;
    });
  }

  /// Explicit self-test: reports what the client actually got back.
  ///
  /// [refresh] keeps the row's own state quiet; this one is a deliberate action
  /// so it is allowed to say "通了 / 不通" out loud.
  Future<void> _probe() async {
    if (_checking) return;
    setState(() => _checking = true);
    String result;
    var ok = false;
    try {
      final base = _backendService.baseUrl;
      final response = await _backendService.transport.send(
        'GET',
        Uri.parse('$base/health'),
        timeout: const Duration(seconds: 5),
      );
      ok = response.statusCode == 200;
      result = ok ? '通了 · HTTP 200' : '返回 HTTP ${response.statusCode}';
      if (ok) {
        try {
          final decoded = jsonDecode(utf8.decode(response.body));
          if (decoded is Map && decoded['devices'] is num) {
            result =
                '通了 · HTTP 200 · ${(decoded['devices'] as num).toInt()} 个设备';
          }
        } on FormatException {
          // /health 允许返回非 JSON 文本，此时仅展示 HTTP 200 状态。
        }
      }
    } catch (error) {
      result = '不通 · $error';
    }
    if (!mounted) return;
    setState(() {
      _probeOk = ok;
      _probeResult = result;
      _checking = false;
    });
    await _refresh();
  }

  Future<void> _toggleLanShare(bool value) async {
    if (_switching) return;
    if (value) {
      final confirmed = await showSettingsConfirmDialog(
        context: context,
        title: '开启局域网共享',
        message:
            '同一网络下的其他设备将能访问这些接口，无需密码。\n\n'
            '开启后本地服务会重启，正在进行的请求会中断一次。',
        confirmLabel: '开启',
      );
      if (!confirmed) return;
    }
    if (!mounted) return;
    setState(() => _switching = true);
    await _lanSharePreferences.setEnabled(value);
    try {
      await _backendService.restartForListenMode();
    } catch (_) {
      // The status row below reports it after the refresh.
    }
    final addresses = value ? await _detectLanAddresses() : const <String>[];
    if (!mounted) return;
    setState(() {
      _lanShare = value;
      _lanAddresses = addresses;
      _switching = false;
    });
    await _refresh();
  }

  Future<void> _copy(String label, String value) async {
    if (value.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('已复制$label')));
  }

  /// Endpoint reference: name, relative path, one-line purpose.
  static const _endpoints = <(String, String, String)>[
    ('搜索', '/api/v1/search/fanqie?query=', '替换为关键词'),
    ('详情', '/api/v1/books/{book_id}', '书名、作者、简介、封面'),
    ('目录', '/api/v1/books/{book_id}/directory', '章节列表'),
    ('正文', '/api/v1/chapters/{item_id}', '章节正文与插图'),
  ];

  @override
  Widget build(BuildContext context) {
    return SettingsArchivePage(
      title: '本地接口',
      code: 'SYSTEM / LOCAL API',
      child: _buildClassic(context),
    );
  }

  /// Classic body: the f329399 console (画布列表 + 设置卡片 + Material 按钮).
  Widget _buildClassic(BuildContext context) {
    final palette = HomePalette.of(context);
    final healthy = _status == '运行中';
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          key: const ValueKey('api-service-list'),
          controller: _scroll,
          padding: featurePadding(context),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Row(
                children: [
                  Container(
                    key: const ValueKey('api-status-dot'),
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: healthy ? palette.accentText : palette.muted,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _devices == null ? _status : '$_status · $_devices 个设备',
                      style: TextStyle(
                        color: palette.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  SettingsAction(
                    label: '自测',
                    icon: LucideIcons.activity,
                    compact: true,
                    muted: true,
                    onPressed: _checking ? null : _probe,
                  ),
                ],
              ),
            ),
            if (_probeResult != null)
              Padding(
                padding: const EdgeInsets.only(left: 20, bottom: 8),
                child: Text(
                  _probeResult!,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: _probeOk ? palette.accentText : palette.ink,
                  ),
                ),
              ),

            // 地址 + 局域网开关：两者都是「怎么访问」，合成一块。
            SettingsCard(
              key: const ValueKey('api-network-card'),
              classicDividers: false,
              children: [
                SettingsCardRow(
                  classicPadding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _classicAddressRow(
                        context,
                        label: _lanShare ? '本机' : '地址',
                        value: _base,
                      ),
                      Divider(height: 20, color: palette.line),
                      InkWell(
                        onTap: _switching
                            ? null
                            : () => _toggleLanShare(!_lanShare),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Icon(
                                _lanShare
                                    ? LucideIcons.wifi
                                    : LucideIcons.wifi_off,
                                size: 16,
                                color: palette.muted,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '局域网共享',
                                style: TextStyle(
                                  color: palette.ink,
                                  fontSize: 15,
                                ),
                              ),
                              const Spacer(),
                              if (_switching)
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              else
                                SettingsSwitch(
                                  value: _lanShare,
                                  semanticLabel: '局域网共享',
                                  onChanged: _switching
                                      ? null
                                      : _toggleLanShare,
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (_lanShare) ...[
                        if (_lanAddresses.isEmpty)
                          Text(
                            '未检测到局域网地址，请确认已连接 WiFi。',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: palette.muted,
                            ),
                          )
                        else
                          for (final ip in _lanAddresses)
                            _classicAddressRow(
                              context,
                              label: '局域网',
                              value: 'http://$ip:$_listenPort',
                            ),
                        const SizedBox(height: 4),
                        Text(
                          '无密码，同一网络下任何设备都能读取。公共 WiFi 建议关闭。',
                          style: TextStyle(fontSize: 12.5, color: palette.ink),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),

            // 接口是参考信息，默认收起；要用的人自己点开。
            const SizedBox(height: 8),
            SettingsAction(
              label: _showEndpoints ? '隐藏接口' : '查看可用接口',
              icon: _showEndpoints
                  ? LucideIcons.chevron_down
                  : LucideIcons.chevron_right,
              muted: true,
              leftAligned: true,
              onPressed: () => setState(() => _showEndpoints = !_showEndpoints),
            ),
            if (_showEndpoints)
              SettingsCard(
                classicDividers: false,
                children: [
                  SettingsCardRow(
                    classicPadding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < _endpoints.length; i++) ...[
                          if (i > 0) Divider(height: 18, color: palette.line),
                          _classicEndpointRow(
                            context,
                            name: _endpoints[i].$1,
                            path: _endpoints[i].$2,
                            hint: _endpoints[i].$3,
                          ),
                        ],
                        const SizedBox(height: 10),
                        Text(
                          '路径拼在上面的地址后面；{ } 内是变量，需替换成实际 ID。',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: palette.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

            const SizedBox(height: 8),
            SettingsCard(
              classicDividers: false,
              children: [
                InkWell(
                  onTap: () => context.push<void>(AppRoutes.logs),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.terminal,
                          size: 18,
                          color: palette.muted,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '运行日志',
                          style: TextStyle(color: palette.ink, fontSize: 15),
                        ),
                        const Spacer(),
                        Icon(
                          LucideIcons.chevron_right,
                          size: 16,
                          color: palette.muted,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Classic address line: label, address and the copy affordance.
  Widget _classicAddressRow(
    BuildContext context, {
    required String label,
    required String value,
  }) {
    final palette = HomePalette.of(context);
    return InkWell(
      onTap: value.isEmpty ? null : () => _copy('地址', value),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: Text(
                label,
                style: TextStyle(fontSize: 12, color: palette.muted),
              ),
            ),
            Expanded(
              child: Text(
                value.isEmpty ? '等待服务启动' : value,
                style: TextStyle(fontFamily: 'monospace', color: palette.ink),
              ),
            ),
            Icon(LucideIcons.clipboard_copy, size: 15, color: palette.muted),
          ],
        ),
      ),
    );
  }

  /// Classic endpoint line: name, relative path and one-line purpose.
  Widget _classicEndpointRow(
    BuildContext context, {
    required String name,
    required String path,
    required String hint,
  }) {
    final palette = HomePalette.of(context);
    return InkWell(
      onTap: () => _copy(name, '$_base$path'),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  name,
                  style: TextStyle(
                    color: palette.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: palette.soft,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'GET',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: palette.muted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              path,
              style: TextStyle(fontFamily: 'monospace', color: palette.ink),
            ),
            Text(hint, style: TextStyle(fontSize: 11, color: palette.muted)),
          ],
        ),
      ),
    );
  }
}
