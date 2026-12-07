import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'platform_channel.dart';

/// 墨水屏整屏刷新。
///
/// 首选厂商接口：封装原生通道 `fqapp/eink-refresh`，按厂商适配策略纯反射探测
/// 私有 EPD 全刷接口（海信 Hisense / 文石 Onyx Boox / 大我 Bigme / 博阅 Meebook）。
///
/// 若设备无可用的硬件 EPD 全刷接口（[vendorName] 返回 `'generic'`），走软件
/// 回退：[flashRequest] +1，阅读页监听到后盖一张全屏白帧再撤掉——整帧变化会迫使
/// 绝大多数 EPD 控制器做一次全量（GC16）刷新，清掉残影。
/// 白闪是墨水屏阅读器的常见做法（KOReader 的全刷也是这个原理），代价是一
/// 次可见闪烁，只在厂商接口不可用时用。
class EinkRefreshService {
  static final EinkRefreshService instance = EinkRefreshService();

  static const _channel = AppMethodChannel('fqapp/eink-refresh');

  /// 设备是否提供厂商硬件 EPD 全刷接口。首次查询后缓存，避免每页翻页都过通道。
  bool? _supported;

  /// 检测到的硬件 EPD 厂商标识（hisense / onyx / bigme / meebook / generic）。
  String? _vendor;

  Future<bool> get supported async {
    if (_supported != null) return _supported!;
    try {
      _supported = await _channel.invokeMethod<bool>('isSupported') ?? false;
    } on MissingPluginException {
      _supported = false;
    } on PlatformException {
      _supported = false;
    }
    return _supported!;
  }

  /// 查询设备是否支持硬件 EPD 全刷接口。
  Future<bool> isHardwareSupported() => supported;

  /// 返回检测到的 EPD 厂商名：`"hisense"` / `"onyx"` / `"bigme"` / `"meebook"` /
  /// `"generic"`。首次查询后缓存。
  Future<String> vendorName() async {
    if (_vendor != null) return _vendor!;
    try {
      final raw = await _channel.invokeMethod<String>('vendor');
      _vendor = (raw != null && raw.trim().isNotEmpty)
          ? raw.trim()
          : 'generic';
    } on MissingPluginException {
      _vendor = 'generic';
    } on PlatformException {
      _vendor = 'generic';
    }
    return _vendor!;
  }

  /// 若设备支持则调用一次整屏全刷，返回是否真正执行。调用异常（如系统服务
  /// 短暂不可用）按未执行处理，不打断阅读。
  Future<bool> refreshIfSupported() async {
    if (!await supported) return false;
    try {
      return await _channel.invokeMethod<bool>('refresh') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// 触发一次硬件全刷（等价于 [refreshIfSupported]）。
  Future<bool> refresh() => refreshIfSupported();

  /// 软件白闪请求计数：每次 +1，阅读页监听到变化就盖一次全屏白帧。
  /// 只在厂商接口不可用时由 [requestRefresh] 触发。
  final ValueNotifier<int> flashRequest = ValueNotifier(0);

  /// 请求一次整屏刷新。支持的墨水屏设备走原生厂商接口；其它设备走软件白闪回退。
  /// 任何异常都不抛，阅读流程不受影响。
  Future<void> requestRefresh() async {
    if (await supported) {
      await refreshIfSupported();
      return;
    }
    flashRequest.value++;
  }

  @visibleForTesting
  void resetCacheForTesting() {
    _supported = null;
    _vendor = null;
  }
}
