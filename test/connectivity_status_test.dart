import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/connectivity_status.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.fluttercommunity.plus/connectivity');

  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  test('reported connectivity preserves offline and metered states', () async {
    for (final sample in [
      (['none'], (online: false, metered: false)),
      (['wifi'], (online: true, metered: false)),
      (['mobile'], (online: true, metered: true)),
    ]) {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (_) async => sample.$1,
      );
      expect(await probeConnectivity(), sample.$2);
    }
    expect(foldConnectivity([ConnectivityResult.vpn]), (
      online: true,
      metered: true,
    ));
  });
}
