import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 壳层一级页面里「当前显示哪一个」。
///
/// 这是壳层的**派生状态**，不是可写的全局变量：壳层用
/// `ProviderScope(overrides: [shellVisibleTabProvider.overrideWithValue(i)])`
/// 把当前下标发给它下面的页面，页面只读。没有壳层（单页测试、独立页面）
/// 时取默认的 `null`，按「可见」处理——不同测试之间不再共享残留下标。
///
/// 页面用它来暂停 / 恢复定时器与补数据，但要用 `ref.listenManual` 而不是
/// `ref.watch`：可见性一变就整页重建，真机上每次切底部 tab 都是一帧
/// 50–280ms 的 UI 耗时（这也是当初不读 `TickerMode` 的原因）。
final shellVisibleTabProvider = Provider<int?>(
  (ref) => null,
  dependencies: const [],
);

/// [shown] 为 `null`（没有壳层）或正好指向 [index] 时，页面算作可见。
bool isShellTabVisible(int? shown, int index) =>
    shown == null || shown == index;
