#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ "$(uname -s)" != Darwin ]]; then echo 'macOS with Xcode is required.' >&2; exit 1; fi
version="$(sed -n 's/^version:[[:space:]]*//p' "$ROOT/pubspec.yaml" | tr -d '\r')"
core="$ROOT/prebuilt/core"
architectures="${ARCHS:-arm64 x86_64}"
libraries=()
for arch in $architectures; do
  case "$arch" in
    arm64) platform=macos-arm64 ;;
    x86_64) platform=macos-x86_64 ;;
    *) echo "Unsupported architecture: $arch" >&2; exit 2 ;;
  esac
  artifact="fqapi_core-$version-$platform.dylib"
  library="$core/$artifact"
  expected="$(awk -v name="$artifact" '$2 == name { print $1 }' "$core/SHA256SUMS")"
  [[ "$expected" =~ ^[0-9a-f]{64}$ && -s "$library" ]] || {
    echo "Missing pinned macOS core or checksum: $artifact" >&2; exit 1;
  }
  actual="$(shasum -a 256 "$library" | cut -d ' ' -f 1)"
  [[ "$actual" == "$expected" ]] || { echo "Core SHA256 mismatch: $artifact" >&2; exit 1; }
  lipo "$library" -verify_arch "$arch"
  libraries+=("$library")
done
mkdir -p "$ROOT/macos/Frameworks"
output="$ROOT/macos/Frameworks/libfqapi_core.dylib"
if [[ ${#libraries[@]} -eq 1 ]]; then cp "${libraries[0]}" "$output"; else lipo -create "${libraries[@]}" -output "$output"; fi
install_name_tool -id '@rpath/libfqapi_core.dylib' "$output"
lipo "$output" -verify_arch $architectures
if [[ -n "${TARGET_BUILD_DIR:-}" && -n "${FRAMEWORKS_FOLDER_PATH:-}" ]]; then
  destination="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH"
  mkdir -p "$destination"
  cp "$output" "$destination/libfqapi_core.dylib"
  codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" --timestamp=none "$destination/libfqapi_core.dylib"
fi
