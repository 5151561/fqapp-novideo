import 'app_theme_style.dart';

/// 首帧之前的外观预热：提前加载页面样式键，失败不阻塞启动。
///
/// 样式键的 `load()` 自带去重与错误吞掉，这里提前调用只是把样式键带进首帧。
///
/// [styleStore] 只给测试用：`AppThemeStyleStore.instance` 是单例，第一次
/// `load()` 之后就不再读盘，测试没法用它验证样式键这一段。
Future<void> primeAppearance({AppThemeStyleStore? styleStore}) async {
  try {
    await (styleStore ?? AppThemeStyleStore.instance).load();
  } catch (_) {
    // 读不到就沿用初值，行为与预热前一致。
  }
}

/// 带等待上限的预热：`runApp` 不能为了等偏好而被平台通道无限期挡住。
///
/// 超时就按默认值启动；预热本身继续在后台跑完（幂等，读到的值与整包本地
/// 数据一致，晚到也不会打架）。抽成独立函数是为了能单测这条超时路径。
Future<void> primeWithBudget(
  Duration budget, {
  AppThemeStyleStore? styleStore,
}) async {
  await primeAppearance(
    styleStore: styleStore,
  ).timeout(budget, onTimeout: () {});
}
