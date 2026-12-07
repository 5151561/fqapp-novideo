import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/ui/features/shell/shell_visibility.dart';

void main() {
  test('没有壳层时取 null，页面按「可见」处理', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(shellVisibleTabProvider), isNull);
    expect(isShellTabVisible(null, 0), isTrue);
    expect(isShellTabVisible(null, 1), isTrue);
  });

  test('壳层用作用域覆盖发布下标，不同容器互不污染', () {
    final shell = ProviderContainer(
      overrides: [shellVisibleTabProvider.overrideWithValue(2)],
    );
    final standalone = ProviderContainer();
    addTearDown(shell.dispose);
    addTearDown(standalone.dispose);

    expect(shell.read(shellVisibleTabProvider), 2);
    // 旧实现是进程级 ValueNotifier：这里会读到上一个壳层残留的 2。
    expect(standalone.read(shellVisibleTabProvider), isNull);
    expect(isShellTabVisible(2, 2), isTrue);
    expect(isShellTabVisible(2, 0), isFalse);
  });
}
