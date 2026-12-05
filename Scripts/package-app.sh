#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="SimCam"
BUNDLE_ID="net.oqzl.wh.simCam"
MIN_MACOS="15.0"
VERSION="0.1.0"
BUILD_NUMBER="1"
IDENTITY="-"
SIGN=1
OUTPUT_APP="$ROOT/dist/${APP_NAME}.app"
ENTITLEMENTS="$ROOT/Resources/SimCam.entitlements"

usage() {
  cat >&2 <<EOF
Usage: $0 [options]
  --version <ver>      CFBundleShortVersionString (default: $VERSION)
  --build <num>        CFBundleVersion (default: $BUILD_NUMBER)
  --output <path>      Output .app path (default: $OUTPUT_APP)
  --identity <id>      Codesign identity (default: "-" ad-hoc)
  --no-sign            Assemble app bundle without codesigning SimCam.app
EOF
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION="$2"; shift 2 ;;
    --build) BUILD_NUMBER="$2"; shift 2 ;;
    --output) OUTPUT_APP="$2"; shift 2 ;;
    --identity) IDENTITY="$2"; shift 2 ;;
    --no-sign) SIGN=0; shift ;;
    -h|--help) usage ;;
    *) echo "ERROR: Unknown option: $1" >&2; usage ;;
  esac
done

echo "==> Building guest dylib (libFaux.dylib)"
DYLIB_PATH="$ROOT/dist/libFaux.dylib"
"$ROOT/Scripts/build-dylib.sh" "$DYLIB_PATH"

echo "==> Building ${APP_NAME} (release)"
swift build -c release --product "${APP_NAME}" --package-path "$ROOT"
BIN_DIR="$(swift build -c release --product "${APP_NAME}" --package-path "$ROOT" --show-bin-path)"
BINARY="$BIN_DIR/${APP_NAME}"
[ -x "$BINARY" ] || { echo "ERROR: Built executable not found at $BINARY" >&2; exit 1; }

echo "==> Assembling ${OUTPUT_APP}"
rm -rf "$OUTPUT_APP"
mkdir -p "$OUTPUT_APP/Contents/MacOS" "$OUTPUT_APP/Contents/Resources"
cp "$BINARY" "$OUTPUT_APP/Contents/MacOS/${APP_NAME}"
cp "$DYLIB_PATH" "$OUTPUT_APP/Contents/Resources/libFaux.dylib"

cat > "$OUTPUT_APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>${APP_NAME}</string>
  <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
  <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
  <key>CFBundleExecutable</key><string>${APP_NAME}</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key><string>${MIN_MACOS}</string>
  <key>LSUIElement</key><true/>
  <key>NSCameraUsageDescription</key><string>SimCam captures video from your selected camera (including Continuity Camera iPhone) and streams it to the selected iOS Simulator.</string>
</dict>
</plist>
PLIST

echo "==> Verifying Info.plist metadata"
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$OUTPUT_APP/Contents/Info.plist" | grep -qx "$BUNDLE_ID"
/usr/libexec/PlistBuddy -c 'Print :LSUIElement' "$OUTPUT_APP/Contents/Info.plist" | grep -qix "true"
/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$OUTPUT_APP/Contents/Info.plist" | grep -qx "$MIN_MACOS"
/usr/libexec/PlistBuddy -c 'Print :NSCameraUsageDescription' "$OUTPUT_APP/Contents/Info.plist" >/dev/null
[ -f "$OUTPUT_APP/Contents/Resources/libFaux.dylib" ]

if [ "$SIGN" -eq 1 ]; then
  echo "==> Signing inside-out without --deep (identity: $IDENTITY)"
  xattr -cr "$OUTPUT_APP"
  if [ "$IDENTITY" = "-" ]; then
    codesign --force --options runtime --timestamp=none \
      --sign "-" \
      "$OUTPUT_APP/Contents/Resources/libFaux.dylib"
    codesign --force --options runtime --timestamp=none \
      --entitlements "$ENTITLEMENTS" \
      --sign "-" \
      "$OUTPUT_APP"
  else
    codesign --force --options runtime --timestamp \
      --sign "$IDENTITY" \
      "$OUTPUT_APP/Contents/Resources/libFaux.dylib"
    codesign --force --options runtime --timestamp \
      --entitlements "$ENTITLEMENTS" \
      --sign "$IDENTITY" \
      "$OUTPUT_APP"
  fi

  echo "==> Verifying bundle signature and entitlements"
  codesign --verify --deep --strict --verbose=2 "$OUTPUT_APP"
  codesign -d --entitlements - "$OUTPUT_APP" 2>&1 | grep -q "com.apple.security.device.camera"
fi

echo "==> Packaged $OUTPUT_APP (v${VERSION})"
