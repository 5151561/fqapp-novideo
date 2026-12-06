import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated_io.dart';
import 'core_library_manager.dart';
import '../src/rust/api.dart' as rust;

import '../src/rust/frb_generated.dart';

/// 初始化 flutter_rust_bridge 运行时。
///
/// 默认由系统从 jniLibs 加载内置核心；用户导入过核心库时改用导入的那一份。
Future<void> initRustRuntime() async {
  final coreLibrary = CoreLibraryManager.instance;
  await coreLibrary.prepareForStartup();
  if (coreLibrary.activeImportedPath case final path?) {
    await RustLib.init(externalLibrary: ExternalLibrary.open(path));
  } else {
    await RustLib.init();
  }

  try {
    await coreLibrary.recordVersion(await rust.version());
  } catch (_) {
    // The FRB content-hash check is the compatibility gate. Some older
    // compatible cores may not expose a readable version string.
  }
}
