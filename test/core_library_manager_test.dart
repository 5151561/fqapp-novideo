import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/core_library_binary.dart';
import 'package:fqapp/services/core_library_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory support;

  setUp(() async {
    support = await Directory.systemTemp.createTemp('core-library-manager-');
  });

  tearDown(() async {
    if (await support.exists()) await support.delete(recursive: true);
  });

  Future<CoreLibraryManager> managerWithState({
    required String importedFile,
    required bool attempting,
    CoreLibraryTarget Function()? targetResolver,
    void Function(String path)? contractVerifier,
  }) async {
    final backend = Directory('${support.path}/backend');
    await backend.create(recursive: true);
    await File('${backend.path}/$importedFile').writeAsString('native core');
    await File('${backend.path}/core_library.json').writeAsString(
      jsonEncode({
        'selected': true,
        'attempting': attempting,
        'importedFile': importedFile,
        'version': 'test-version',
      }),
    );
    return CoreLibraryManager(
      supportDirectory: () async => support,
      targetResolver: targetResolver,
      contractVerifier: contractVerifier,
    );
  }

  test('startup selects the saved imported core library path', () async {
    final manager = await managerWithState(
      importedFile: 'imported-core.so',
      attempting: false,
    );

    await manager.prepareForStartup();

    expect(
      manager.activeImportedPath,
      '${support.path}/backend/imported-core.so',
    );
    expect(manager.startupUsesImportedCore, isTrue);
    expect(manager.currentState.source, CoreLibrarySource.imported);
    expect(manager.currentState.activeSource, CoreLibrarySource.imported);
  });

  test('a healthy bundled fallback preserves the recovery notice', () async {
    final manager = await managerWithState(
      importedFile: 'crashing-core.so',
      attempting: true,
    );

    await manager.prepareForStartup();
    await manager.markStartupHealthy();

    expect(manager.activeImportedPath, isNull);
    expect(manager.currentState.source, CoreLibrarySource.bundled);
    expect(manager.currentState.recoveryNotice, isTrue);
    expect(await manager.takeRecoveryNotice(), isTrue);
    expect(await manager.takeRecoveryNotice(), isFalse);
  });

  test(
    'invalid candidate leaves the selected imported core untouched',
    () async {
      final manager = await managerWithState(
        importedFile: 'previous-core.so',
        attempting: false,
        targetResolver: () => CoreLibraryTarget.androidArm64,
      );
      final oldCore = File('${support.path}/backend/previous-core.so');
      final candidate = File('${support.path}/wrong-format.so');
      await candidate.writeAsString('not a dynamic library');
      await manager.refreshState();

      await expectLater(
        manager.importCoreFile(XFile(candidate.path)),
        throwsA(
          isA<CoreLibraryImportException>().having(
            (error) => error.failure,
            'failure',
            CoreLibraryImportFailure.formatMismatch,
          ),
        ),
      );

      expect(manager.currentState.source, CoreLibrarySource.imported);
      expect(manager.currentState.importedFileName, 'previous-core.so');
      expect(await oldCore.readAsString(), 'native core');
    },
  );

  test(
    'valid arm64 ELF core is copied read-only and staged only after FRB validation',
    () async {
      final candidate = File('${support.path}/libfqapi_core.so');
      await candidate.writeAsBytes(_androidArm64Elf());
      String? verifiedPath;
      final manager = CoreLibraryManager(
        supportDirectory: () async => support,
        targetResolver: () => CoreLibraryTarget.androidArm64,
        contractVerifier: (path) => verifiedPath = path,
      );

      final result = await manager.importCoreFile(XFile(candidate.path));

      expect(verifiedPath, isNotNull);
      expect(result.fileName, endsWith('.so'));
      final managed = File('${support.path}/backend/${result.fileName}');
      expect(await managed.exists(), isTrue);
      expect(manager.currentState.source, CoreLibrarySource.imported);
      expect(manager.currentState.pendingRestart, isTrue);
      await expectLater(
        managed.writeAsString('must remain read-only'),
        throwsA(isA<FileSystemException>()),
      );
      await manager.restoreBundledCore();
      expect(manager.currentState.source, CoreLibrarySource.bundled);
      expect(await managed.exists(), isFalse);
    },
  );

  test(
    'non-Android host rejects import when no target override is provided',
    () async {
      final candidate = File('${support.path}/libfqapi_core.so');
      await candidate.writeAsBytes(_androidArm64Elf());
      final manager = CoreLibraryManager(supportDirectory: () async => support);

      await expectLater(
        manager.importCoreFile(XFile(candidate.path)),
        throwsA(
          isA<CoreLibraryImportException>().having(
            (error) => error.failure,
            'failure',
            CoreLibraryImportFailure.unsupportedPlatform,
          ),
        ),
      );
    },
    skip: Platform.isAndroid,
  );
}

Uint8List _androidArm64Elf() {
  final bytes = Uint8List(64);
  bytes.setRange(0, 4, const [0x7f, 0x45, 0x4c, 0x46]);
  bytes[4] = 2; // 64-bit
  bytes[5] = 1; // little-endian
  bytes[6] = 1; // ELF version 1
  final data = ByteData.sublistView(bytes);
  data.setUint16(16, 3, Endian.little); // ET_DYN
  data.setUint16(18, 183, Endian.little); // EM_AARCH64
  return bytes;
}
