#!/usr/bin/env bash
set -euo pipefail

MACOS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$MACOS_ROOT/.." && pwd)"

APP_NAME="Prism"
EXECUTABLE_NAME="prism"
HOST_EXECUTABLE_NAME="prism-native-host"
BUNDLE_ID="dev.prism.manager"

# Read workspace version directly from root Cargo.toml so upstream merges stay in sync automatically.
VERSION="$(awk '
  /^\[workspace\.package\]/ { in_pkg = 1; next }
  /^\[/ { in_pkg = 0 }
  in_pkg && /^version[[:space:]]*=[[:space:]]*"/ {
    sub(/^version[[:space:]]*=[[:space:]]*"/, "")
    sub(/".*$/, "")
    print
    exit
  }
' "$REPO_ROOT/Cargo.toml")"

if [[ -z "$VERSION" ]]; then
  echo "ERROR: Could not read [workspace.package].version from $REPO_ROOT/Cargo.toml" >&2
  exit 1
fi

# Derive numeric CFBundleVersion (major*10000 + minor*100 + patch, e.g. 1.4.4 -> 10404)
IFS='.' read -r VER_MAJOR VER_MINOR VER_PATCH <<< "${VERSION%%-*}"
BUILD_NUM="$(( 10#${VER_MAJOR:-0} * 10000 + 10#${VER_MINOR:-0} * 100 + 10#${VER_PATCH:-0} ))"
echo "==> Packaging $APP_NAME $VERSION (build $BUILD_NUM)..."

DIST_DIR="$MACOS_ROOT/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_BIN_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ICON_COMPOSER_BUNDLE="$MACOS_ROOT/Resources/AppIcon.icon"
ICON_WORK_DIR="$MACOS_ROOT/Resources/Icons"

INSTALL_TO_APPLICATIONS=0
if [[ "${1:-}" == "--install" ]]; then
  INSTALL_TO_APPLICATIONS=1
fi

export MACOSX_DEPLOYMENT_TARGET="26.0"

echo "==> [1/5] Building Rust static core (libprism_ffi.a) & browser/MCP bridge (prism-native-host) for macOS 26.0+..."
cd "$REPO_ROOT"
cargo build --release -p prism-ffi -p prism-native-host

echo "==> [2/5] Compiling Swift 6.2 macOS 26+ Liquid Glass shell (Release -O + dead_strip)..."
swift build --package-path "$MACOS_ROOT" -c release \
  --disable-sandbox \
  --cache-path /tmp/spm-prism-cache \
  --config-path /tmp/spm-prism-cfg \
  --security-path /tmp/spm-prism-sec \
  -Xlinker -dead_strip

SWIFT_BIN="$MACOS_ROOT/.build/release/$EXECUTABLE_NAME"
HOST_BIN="$REPO_ROOT/target/release/$HOST_EXECUTABLE_NAME"

if [[ ! -x "$SWIFT_BIN" ]]; then
  echo "ERROR: Swift binary missing at $SWIFT_BIN" >&2
  exit 1
fi
if [[ ! -x "$HOST_BIN" ]]; then
  echo "ERROR: Native host binary missing at $HOST_BIN" >&2
  exit 1
fi

echo "==> [3/5] Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_BIN_DIR" "$RESOURCES_DIR"

cp "$SWIFT_BIN" "$MACOS_BIN_DIR/$EXECUTABLE_NAME"
cp "$HOST_BIN"  "$MACOS_BIN_DIR/$HOST_EXECUTABLE_NAME"
strip -x "$MACOS_BIN_DIR/$EXECUTABLE_NAME"
strip -x "$MACOS_BIN_DIR/$HOST_EXECUTABLE_NAME"
chmod +x "$MACOS_BIN_DIR/$EXECUTABLE_NAME" "$MACOS_BIN_DIR/$HOST_EXECUTABLE_NAME"

# Copy built-in notification audio assets
if [[ -d "$REPO_ROOT/app/public/sounds" ]]; then
  mkdir -p "$RESOURCES_DIR/sounds"
  cp "$REPO_ROOT/app/public/sounds/"*.wav "$RESOURCES_DIR/sounds/"
fi

# Copy browser extensions (either built in workspace or from existing /Applications/Prism.app)
if [[ -d "$REPO_ROOT/extension/build/chromium" ]]; then
  mkdir -p "$RESOURCES_DIR/extension"
  cp -R "$REPO_ROOT/extension/build/chromium" "$RESOURCES_DIR/extension/chromium"
  [[ -d "$REPO_ROOT/extension/build/firefox" ]] && cp -R "$REPO_ROOT/extension/build/firefox" "$RESOURCES_DIR/extension/firefox"
elif [[ -d "/Applications/Prism.app/Contents/Resources/extension" ]]; then
  cp -R "/Applications/Prism.app/Contents/Resources/extension" "$RESOURCES_DIR/extension"
fi

echo "==> [4/5] Compiling macOS 26 native Light/Dark Icon Composer bundle (AppIcon.icon -> Assets.car + AppIcon.icns)..."
HAS_ASSETS_CAR=0
if [[ -d "$ICON_COMPOSER_BUNDLE" ]] && xcrun --find actool >/dev/null 2>&1; then
  ACTOOL_BIN="$(xcrun --find actool)"
  echo "    Using $ACTOOL_BIN (deployment target 26.0)"
  "$ACTOOL_BIN" "$ICON_COMPOSER_BUNDLE" \
    --compile "$RESOURCES_DIR" \
    --platform macosx \
    --minimum-deployment-target 26.0 \
    --target-device mac \
    --app-icon AppIcon \
    --include-all-app-icons \
    --output-format human-readable-text \
    --output-partial-info-plist "$DIST_DIR/assetcatalog_info.plist"
  rm -f "$DIST_DIR/assetcatalog_info.plist"
  if [[ -f "$RESOURCES_DIR/Assets.car" ]]; then
    HAS_ASSETS_CAR=1
  fi
fi

# Fallback if actool is unavailable on a CLT-only machine
if [[ "$HAS_ASSETS_CAR" -eq 0 ]]; then
  echo "    WARNING: actool unavailable; falling back to static .icns generation"
  mkdir -p "$ICON_WORK_DIR"
  swift "$MACOS_ROOT/Scripts/generate_icons.swift" "$REPO_ROOT" "$ICON_WORK_DIR"
  cp "$ICON_WORK_DIR/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
  cp "$ICON_WORK_DIR/AppIcon-Dark.icns" "$RESOURCES_DIR/AppIcon-Dark.icns"
fi

ICON_NAME_PLIST=""
if [[ "$HAS_ASSETS_CAR" -eq 1 ]]; then
  ICON_NAME_PLIST="<key>CFBundleIconName</key><string>AppIcon</string>"
fi

printf "APPL????" > "$CONTENTS_DIR/PkgInfo"

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>zh_CN</string>
  <key>CFBundleDisplayName</key>
  <string>Prism</string>
  <key>CFBundleExecutable</key>
  <string>${EXECUTABLE_NAME}</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  ${ICON_NAME_PLIST}
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Prism</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${BUILD_NUM}</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.utilities</string>
  <key>LSMinimumSystemVersion</key>
  <string>26.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key>
  <true/>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeExtensions</key>
      <array>
        <string>torrent</string>
      </array>
      <key>CFBundleTypeName</key>
      <string>BitTorrent Metadata File</string>
      <key>CFBundleTypeRole</key>
      <string>Viewer</string>
      <key>LSHandlerRank</key>
      <string>Default</string>
    </dict>
  </array>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeRole</key>
      <string>Viewer</string>
      <key>CFBundleURLName</key>
      <string>BitTorrent Magnet URI</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>magnet</string>
      </array>
    </dict>
  </array>
  <key>NSHumanReadableCopyright</key>
  <string>Copyright (c) 2026 Prism Contributors (macOS 26+ SwiftUI Edition)</string>
</dict>
</plist>
PLIST

plutil -lint "$CONTENTS_DIR/Info.plist"

echo "==> [5/5] Codesigning $APP_BUNDLE (Ad-hoc + Hardened Entitlements)..."
codesign --force --entitlements "$REPO_ROOT/packaging/macos/entitlements.plist" --sign - "$MACOS_BIN_DIR/$HOST_EXECUTABLE_NAME"
codesign --force --entitlements "$REPO_ROOT/packaging/macos/entitlements.plist" --sign - "$MACOS_BIN_DIR/$EXECUTABLE_NAME"
codesign --force --entitlements "$REPO_ROOT/packaging/macos/entitlements.plist" --sign - "$APP_BUNDLE"
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

echo "==> Bundle ready: $APP_BUNDLE"
du -sh "$APP_BUNDLE" "$MACOS_BIN_DIR/$EXECUTABLE_NAME" "$MACOS_BIN_DIR/$HOST_EXECUTABLE_NAME" "$RESOURCES_DIR/Assets.car" 2>/dev/null || true

if [[ "$INSTALL_TO_APPLICATIONS" -eq 1 ]]; then
  echo "==> Installing to /Applications/Prism.app..."
  osascript -e 'tell application id "dev.prism.manager" to quit' >/dev/null 2>&1 || true
  sleep 1
  rm -rf "/Applications/Prism.app"
  cp -R "$APP_BUNDLE" "/Applications/Prism.app"
  touch "/Applications/Prism.app"
  LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
  "$LSREG" -u "$APP_BUNDLE" >/dev/null 2>&1 || true
  "$LSREG" -f "/Applications/Prism.app" >/dev/null 2>&1 || true
  echo "==> Installed to /Applications/Prism.app ($VERSION / build $BUILD_NUM)"
fi
