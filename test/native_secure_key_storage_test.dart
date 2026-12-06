import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/migrating_secure_key_storage.dart';
import 'package:fqapp/services/native_secure_key_storage.dart';
import 'package:fqapp/services/secure_key_provider.dart';

/// Android is the only shipped platform and gets the native store. A host
/// without a backend (the macOS/Linux test runner) must keep working through
/// the legacy store rather than failing every read.
void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('android imports legacy keys into the native store', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final storage = defaultSecureKeyStorage();
    expect(storage, isA<MigratingSecureKeyStorage>());
    expect(
      (storage as MigratingSecureKeyStorage).primary,
      isA<NativeSecureKeyStorage>(),
    );
  });

  for (final platform in [
    TargetPlatform.macOS,
    TargetPlatform.iOS,
    TargetPlatform.windows,
    TargetPlatform.linux,
  ]) {
    test('${platform.name} has no backend and keeps the legacy store', () {
      debugDefaultTargetPlatformOverride = platform;
      expect(defaultSecureKeyStorage(), isA<FlutterSecureKeyStorage>());
    });
  }
}
