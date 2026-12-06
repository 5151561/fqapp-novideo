import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/shell_visibility.dart';

void main() {
  // 进程级单例：任何用例前后都必须复位，否则后续用例会读到残留下标
  // 被判成「隐藏」（分页定时器不启动、书架不补数据）。
  setUp(resetShellVisibility);
  tearDown(resetShellVisibility);

  test('resetShellVisibility 回到「没有壳层」', () {
    shellVisibleTab.value = 2;
    expect(shellVisibleTab.value, 2);

    resetShellVisibility();
    expect(shellVisibleTab.value, isNull);
  });
}
