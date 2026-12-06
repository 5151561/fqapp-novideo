import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/core_library_binary.dart';

void main() {
  group('ELF shared libraries', () {
    test('accepts arm64 ELF and rejects armv7 / x86_64 for Android arm64', () {
      final armv7 = CoreLibraryBinary.inspect(_elf(wordSize: 1, machine: 40));
      final x64 = CoreLibraryBinary.inspect(_elf(wordSize: 2, machine: 62));
      final arm64 = CoreLibraryBinary.inspect(_elf(wordSize: 2, machine: 183));

      CoreLibraryBinary.validateTarget(arm64, CoreLibraryTarget.androidArm64);
      for (final mismatched in [armv7, x64]) {
        expect(
          () => CoreLibraryBinary.validateTarget(
            mismatched,
            CoreLibraryTarget.androidArm64,
          ),
          throwsA(
            isA<CoreLibraryBinaryException>().having(
              (error) => error.kind,
              'kind',
              CoreLibraryBinaryError.architecture,
            ),
          ),
        );
      }
    });

    test('rejects a relocatable ELF object and truncated headers', () {
      final object = _elf(wordSize: 2, machine: 183, type: 1);
      expect(
        () => CoreLibraryBinary.inspect(object),
        throwsA(
          isA<CoreLibraryBinaryException>().having(
            (error) => error.kind,
            'kind',
            CoreLibraryBinaryError.format,
          ),
        ),
      );
      expect(
        () => CoreLibraryBinary.inspect(
          Uint8List.fromList([0x7f, 0x45, 0x4c, 0x46]),
        ),
        throwsA(
          isA<CoreLibraryBinaryException>().having(
            (error) => error.kind,
            'kind',
            CoreLibraryBinaryError.incomplete,
          ),
        ),
      );
    });
  });

  test('rejects non-ELF containers including PE, Mach-O, and unknown data', () {
    for (final sample in [
      Uint8List.fromList([0x4d, 0x5a, 0x90, 0x00]), // PE MZ header
      Uint8List.fromList([0xcf, 0xfa, 0xed, 0xfe]), // Mach-O 64-bit header
      Uint8List.fromList([0xca, 0xfe, 0xba, 0xbe]), // Mach-O Fat header
      Uint8List.fromList([1, 2, 3, 4]),
    ]) {
      expect(
        () => CoreLibraryBinary.inspect(sample),
        throwsA(
          isA<CoreLibraryBinaryException>().having(
            (error) => error.kind,
            'kind',
            CoreLibraryBinaryError.format,
          ),
        ),
      );
    }
  });
}

Uint8List _elf({required int wordSize, required int machine, int type = 3}) {
  final bytes = Uint8List(wordSize == 1 ? 52 : 64);
  bytes.setRange(0, 4, const [0x7f, 0x45, 0x4c, 0x46]);
  bytes[4] = wordSize;
  bytes[5] = 1;
  bytes[6] = 1;
  final data = ByteData.sublistView(bytes);
  data.setUint16(16, type, Endian.little);
  data.setUint16(18, machine, Endian.little);
  return bytes;
}
