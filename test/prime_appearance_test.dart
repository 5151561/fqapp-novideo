import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/services/app_theme.dart';
import 'package:fqapp/services/app_theme_style.dart';
import 'package:fqapp/services/appearance_prewarm.dart';

/// 外观预热的契约：在 `runApp` 之前把页面样式偏好写进 store，并保持专用
/// 墨水屏模式开启。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    einkModeNotifier.value = true;
  });

  test('预热把页面样式写进 store，且保持墨水屏开启', () async {
    SharedPreferences.setMockInitialValues({
      AppThemeStyleStore.storageKey: AppThemeStyle.classic.name,
    });
    final store = AppThemeStyleStore(missingStyle: AppThemeStyle.archive);

    await primeAppearance(styleStore: store);

    expect(einkModeNotifier.value, isTrue);
    expect(store.value, AppThemeStyle.classic);
  });

  test('偏好缺失时样式回落到默认值，墨水屏仍保持开启', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppThemeStyleStore(missingStyle: AppThemeStyle.archive);

    await primeAppearance(styleStore: store);

    expect(einkModeNotifier.value, isTrue);
    expect(store.value, AppThemeStyle.archive);
  });
}
