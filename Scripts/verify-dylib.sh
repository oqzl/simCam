#!/usr/bin/env bash
set -euo pipefail

LIB="${1:-dist/libFaux.dylib}"
[ -f "$LIB" ] || { echo "FAIL: dylib not found at $LIB" >&2; exit 1; }

echo "== lipo -info (expect: arm64 and x86_64) =="
xcrun lipo -info "$LIB"
for REQUIRED_ARCH in arm64 x86_64; do
  xcrun lipo -info "$LIB" | grep -qw "$REQUIRED_ARCH" || { echo "FAIL: missing $REQUIRED_ARCH slice" >&2; exit 1; }
done

for ARCH in arm64 x86_64; do
  echo "== $ARCH LC_BUILD_VERSION (expect platform 7 / IOSSIMULATOR) =="
  PLAT="$(xcrun otool -arch "$ARCH" -l "$LIB" | awk '/LC_BUILD_VERSION/{f=1} f&&/ platform /{print $2; exit}')"
  echo "platform=$PLAT"
  if [ "$PLAT" != "7" ] && [ "$PLAT" != "IOSSIMULATOR" ]; then
    echo "FAIL: $ARCH platform is $PLAT, expected 7 (PLATFORM_IOSSIMULATOR)" >&2
    exit 1
  fi
done

echo "== signature (expect valid) =="
xcrun codesign --verify --strict "$LIB"

echo "ALL DYLIB CHECKS PASSED"
