import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/eink_refresh.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('fqapp/eink-refresh');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    EinkRefreshService.instance.resetCacheForTesting();
    messenger.setMockMethodCallHandler(channel, null);
  });

  tearDown(() {
    EinkRefreshService.instance.resetCacheForTesting();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('无厂商接口时 requestRefresh 走软件白闪且 vendorName 为 generic', () async {
    final service = EinkRefreshService.instance;
    final before = service.flashRequest.value;
    // flutter test 里没有原生通道，supported 为 false，vendorName 回退为 generic。
    expect(await service.supported, isFalse);
    expect(await service.isHardwareSupported(), isFalse);
    expect(await service.vendorName(), 'generic');
    await service.requestRefresh();
    expect(service.flashRequest.value, before + 1);
  });

  test('无厂商接口时 refreshIfSupported 和 refresh 不触发软件白闪', () async {
    final service = EinkRefreshService.instance;
    final before = service.flashRequest.value;
    expect(await service.supported, isFalse);
    // 弹窗关闭这类不改变正文的场景只用厂商接口，不能把正文盖白（#172）。
    expect(await service.refreshIfSupported(), isFalse);
    expect(await service.refresh(), isFalse);
    expect(service.flashRequest.value, before);
  });

  test('支持硬件 EPD 时走原生刷新、不触发软件白闪并缓存厂商名', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'isSupported' => true,
        'vendor' => 'onyx',
        'refresh' => true,
        _ => null,
      };
    });

    final service = EinkRefreshService.instance;
    final before = service.flashRequest.value;

    expect(await service.isHardwareSupported(), isTrue);
    expect(await service.vendorName(), 'onyx');
    // 第二次查询走缓存，不重复过原生通道。
    expect(await service.vendorName(), 'onyx');
    expect(await service.refresh(), isTrue);
    await service.requestRefresh();

    expect(service.flashRequest.value, before);
    expect(calls, ['isSupported', 'vendor', 'refresh', 'refresh']);
  });

  test('厂商通道返回空白或抛出异常时安全降级为 generic', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      return switch (call.method) {
        'isSupported' => throw PlatformException(code: 'ERR'),
        'vendor' => '   ',
        _ => null,
      };
    });

    final service = EinkRefreshService.instance;
    expect(await service.isHardwareSupported(), isFalse);
    expect(await service.vendorName(), 'generic');
  });
}
