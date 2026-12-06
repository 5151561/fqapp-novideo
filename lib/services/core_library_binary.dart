import 'dart:typed_data';

enum CoreLibraryFormat { elf }

enum CoreLibraryArchitecture { armv7, arm64, x86_64, other }

enum CoreLibraryTarget { androidArm64 }

enum CoreLibraryBinaryError { format, architecture, incomplete }

class CoreLibraryBinaryException implements Exception {
  const CoreLibraryBinaryException(this.kind);

  final CoreLibraryBinaryError kind;

  @override
  String toString() => 'CoreLibraryBinaryException($kind)';
}

class CoreLibraryBinaryInfo {
  const CoreLibraryBinaryInfo({
    required this.format,
    required this.architectures,
  });

  final CoreLibraryFormat format;
  final Set<CoreLibraryArchitecture> architectures;
}

abstract final class CoreLibraryBinary {
  static const _elfMagic = [0x7f, 0x45, 0x4c, 0x46];

  static CoreLibraryBinaryInfo inspect(Uint8List bytes) {
    if (bytes.length < 4) _incomplete();
    if (_startsWith(bytes, _elfMagic)) return _inspectElf(bytes);
    _formatMismatch();
  }

  static void validateTarget(
    CoreLibraryBinaryInfo binary,
    CoreLibraryTarget target,
  ) {
    final expectedFormat = switch (target) {
      CoreLibraryTarget.androidArm64 => CoreLibraryFormat.elf,
    };
    if (binary.format != expectedFormat) {
      throw const CoreLibraryBinaryException(CoreLibraryBinaryError.format);
    }
    final expectedArchitecture = switch (target) {
      CoreLibraryTarget.androidArm64 => CoreLibraryArchitecture.arm64,
    };
    if (!binary.architectures.contains(expectedArchitecture)) {
      throw const CoreLibraryBinaryException(
        CoreLibraryBinaryError.architecture,
      );
    }
  }

  static CoreLibraryBinaryInfo _inspectElf(Uint8List bytes) {
    if (bytes.length < 16) _incomplete();
    final wordSize = bytes[4];
    if (wordSize != 1 && wordSize != 2) _formatMismatch();
    if (bytes[5] != 1 || bytes[6] != 1) _formatMismatch();
    final headerSize = wordSize == 1 ? 52 : 64;
    if (bytes.length < headerSize) _incomplete();
    final data = _data(bytes);
    if (data.getUint16(16, Endian.little) != 3) _formatMismatch();
    final machine = data.getUint16(18, Endian.little);
    final architecture = switch ((wordSize, machine)) {
      (1, 40) => CoreLibraryArchitecture.armv7,
      (2, 183) => CoreLibraryArchitecture.arm64,
      (2, 62) => CoreLibraryArchitecture.x86_64,
      _ => CoreLibraryArchitecture.other,
    };
    return CoreLibraryBinaryInfo(
      format: CoreLibraryFormat.elf,
      architectures: {architecture},
    );
  }

  static ByteData _data(Uint8List bytes) =>
      ByteData.view(bytes.buffer, bytes.offsetInBytes, bytes.lengthInBytes);

  static bool _startsWith(Uint8List bytes, List<int> prefix) =>
      _matches(bytes, 0, prefix);

  static bool _matches(Uint8List bytes, int offset, List<int> expected) {
    if (offset < 0 || offset + expected.length > bytes.length) return false;
    for (var index = 0; index < expected.length; index++) {
      if (bytes[offset + index] != expected[index]) return false;
    }
    return true;
  }

  static Never _formatMismatch() =>
      throw const CoreLibraryBinaryException(CoreLibraryBinaryError.format);

  static Never _incomplete() =>
      throw const CoreLibraryBinaryException(CoreLibraryBinaryError.incomplete);
}
