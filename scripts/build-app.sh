#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="${VERSION:-0.1.0}"
BUILD_DIR="$ROOT_DIR/.build"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/Tremor.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
UNIVERSAL=false

for arg in "$@"; do
  case "$arg" in
    --universal) UNIVERSAL=true ;;
    *) echo "Unknown argument: $arg" >&2; exit 1 ;;
  esac
done

# Ensure SwiftPM / Clang caches work cleanly even inside restricted sandboxes.
if [ ! -w "${HOME:-/nonexistent}/Library" ]; then
  export HOME="/tmp/tremor-cache/home"
  export TMPDIR="/tmp/tremor-cache/tmp"
  export CLANG_MODULE_CACHE_PATH="/tmp/tremor-cache/clang"
  export SWIFT_MODULECACHE_PATH="/tmp/tremor-cache/swift"
  mkdir -p "$HOME" "$TMPDIR" "$CLANG_MODULE_CACHE_PATH" "$SWIFT_MODULECACHE_PATH"
  SWIFT_EXTRA_FLAGS=(--disable-sandbox)
else
  SWIFT_EXTRA_FLAGS=()
fi

echo "==> Building Tremor release binary..."
if [ "$UNIVERSAL" = true ]; then
  swift build -c release --arch arm64 --arch x86_64 --product Tremor ${SWIFT_EXTRA_FLAGS[@]+"${SWIFT_EXTRA_FLAGS[@]}"}
  SHOW_BIN="$(swift build -c release --arch arm64 --arch x86_64 --product Tremor --show-bin-path ${SWIFT_EXTRA_FLAGS[@]+"${SWIFT_EXTRA_FLAGS[@]}"})"
  if [ -f "$SHOW_BIN/Tremor" ]; then
    BIN_PATH="$SHOW_BIN/Tremor"
  else
    BIN_PATH="$BUILD_DIR/apple/Products/Release/Tremor"
  fi
else
  swift build -c release --product Tremor ${SWIFT_EXTRA_FLAGS[@]+"${SWIFT_EXTRA_FLAGS[@]}"}
  BIN_PATH="$(swift build -c release --product Tremor --show-bin-path ${SWIFT_EXTRA_FLAGS[@]+"${SWIFT_EXTRA_FLAGS[@]}"})/Tremor"
fi

if [ ! -f "$BIN_PATH" ]; then
  echo "Error: compiled binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/Tremor"
chmod +x "$MACOS_DIR/Tremor"
strip -x "$MACOS_DIR/Tremor" || true

ICNS_CACHE="$DIST_DIR/AppIcon.icns"
if [ ! -f "$ICNS_CACHE" ] || [ "$ROOT_DIR/scripts/generate-icons.swift" -nt "$ICNS_CACHE" ]; then
  echo "==> Generating vector-derived AppIcon.icns..."
  swift "$ROOT_DIR/scripts/generate-icons.swift" "$ICNS_CACHE"
else
  echo "==> Using cached AppIcon.icns..."
fi
cp "$ICNS_CACHE" "$RESOURCES_DIR/AppIcon.icns"
cp "$ROOT_DIR/Assets/TremorIcon.svg" "$RESOURCES_DIR/TremorIcon.svg"

cat > "$CONTENTS_DIR/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>Tremor</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>com.tremor.network-seismograph</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Tremor</string>
  <key>CFBundleDisplayName</key>
  <string>Tremor</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSLocationWhenInUseUsageDescription</key>
  <string>Optional: allows Tremor to read your active Wi-Fi SSID name and save coordinates for rooms in your Home Wi-Fi Heat Map.</string>
  <key>NSLocationUsageDescription</key>
  <string>Optional: allows Tremor to read your active Wi-Fi SSID name and save coordinates for rooms in your Home Wi-Fi Heat Map.</string>
</dict>
</plist>
EOF

CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
echo "==> Clearing extended attributes and signing bundle (identity: $CODESIGN_IDENTITY)..."
xattr -cr "$APP_BUNDLE" 2>/dev/null || true
if [ "$CODESIGN_IDENTITY" = "-" ]; then
  codesign --force --deep --sign - "$APP_BUNDLE"
else
  codesign --force --deep --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_BUNDLE"
fi
codesign --verify --deep --strict "$APP_BUNDLE"
plutil -lint "$CONTENTS_DIR/Info.plist"

echo "==> Built $APP_BUNDLE successfully."
ls -lh "$MACOS_DIR/Tremor"
