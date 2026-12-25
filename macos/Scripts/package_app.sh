#!/usr/bin/env bash
set -euo pipefail

MACOS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$MACOS_ROOT/.." && pwd)"

APP_NAME="Prism"
EXECUTABLE_NAME="prism"
HOST_EXECUTABLE_NAME="prism-native-host"
BUNDLE_ID="dev.prism.manager"
VERSION="1.4.4"
BUILD_NUM="10404"

DIST_DIR="$MACOS_ROOT/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_BIN_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ICON_WORK_DIR="$MACOS_ROOT/Resources/Icons"
XCASSETS_DIR="$MACOS_ROOT/Resources/Assets.xcassets/AppIcon.appiconset"

INSTALL_TO_APPLICATIONS=0
if [[ "${1:-}" == "--install" ]]; then
  INSTALL_TO_APPLICATIONS=1
fi

export MACOSX_DEPLOYMENT_TARGET="26.0"

echo "==> [1/5] Building Rust static core (libprism_ffi.a) & browser/MCP bridge (prism-native-host) for macOS 26.0+..."
cd "$REPO_ROOT"
cargo build --release -p prism-ffi -p prism-native-host

echo "==> [2/5] Generating macOS 26 Light & Dark adaptive icons..."
mkdir -p "$ICON_WORK_DIR" "$XCASSETS_DIR"
swift "$MACOS_ROOT/Scripts/generate_icons.swift" "$REPO_ROOT" "$ICON_WORK_DIR"

cp "$ICON_WORK_DIR/AppIcon.iconset/icon_16x16.png"      "$XCASSETS_DIR/AppIcon-Light-16.png"
cp "$ICON_WORK_DIR/AppIcon.iconset/icon_16x16@2x.png"   "$XCASSETS_DIR/AppIcon-Light-32.png"
cp "$ICON_WORK_DIR/AppIcon.iconset/icon_32x32@2x.png"   "$XCASSETS_DIR/AppIcon-Light-64.png"
cp "$ICON_WORK_DIR/AppIcon.iconset/icon_128x128.png"    "$XCASSETS_DIR/AppIcon-Light-128.png"
cp "$ICON_WORK_DIR/AppIcon.iconset/icon_128x128@2x.png" "$XCASSETS_DIR/AppIcon-Light-256.png"
cp "$ICON_WORK_DIR/AppIcon.iconset/icon_256x256@2x.png" "$XCASSETS_DIR/AppIcon-Light-512.png"
cp "$ICON_WORK_DIR/AppIcon.iconset/icon_512x512@2x.png" "$XCASSETS_DIR/AppIcon-Light-1024.png"

cp "$ICON_WORK_DIR/AppIcon-Dark.iconset/icon_16x16.png"      "$XCASSETS_DIR/AppIcon-Dark-16.png"
cp "$ICON_WORK_DIR/AppIcon-Dark.iconset/icon_16x16@2x.png"   "$XCASSETS_DIR/AppIcon-Dark-32.png"
cp "$ICON_WORK_DIR/AppIcon-Dark.iconset/icon_32x32@2x.png"   "$XCASSETS_DIR/AppIcon-Dark-64.png"
cp "$ICON_WORK_DIR/AppIcon-Dark.iconset/icon_128x128.png"    "$XCASSETS_DIR/AppIcon-Dark-128.png"
cp "$ICON_WORK_DIR/AppIcon-Dark.iconset/icon_128x128@2x.png" "$XCASSETS_DIR/AppIcon-Dark-256.png"
cp "$ICON_WORK_DIR/AppIcon-Dark.iconset/icon_256x256@2x.png" "$XCASSETS_DIR/AppIcon-Dark-512.png"
cp "$ICON_WORK_DIR/AppIcon-Dark.iconset/icon_512x512@2x.png" "$XCASSETS_DIR/AppIcon-Dark-1024.png"

cat > "$XCASSETS_DIR/Contents.json" <<'JSON'
{
  "images" : [
    { "filename" : "AppIcon-Light-16.png",   "idiom" : "mac", "scale" : "1x", "size" : "16x16" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon-Dark-16.png",   "idiom" : "mac", "scale" : "1x", "size" : "16x16" },
    { "filename" : "AppIcon-Light-32.png",   "idiom" : "mac", "scale" : "2x", "size" : "16x16" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon-Dark-32.png",   "idiom" : "mac", "scale" : "2x", "size" : "16x16" },
    { "filename" : "AppIcon-Light-32.png",   "idiom" : "mac", "scale" : "1x", "size" : "32x32" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon-Dark-32.png",   "idiom" : "mac", "scale" : "1x", "size" : "32x32" },
    { "filename" : "AppIcon-Light-64.png",   "idiom" : "mac", "scale" : "2x", "size" : "32x32" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon-Dark-64.png",   "idiom" : "mac", "scale" : "2x", "size" : "32x32" },
    { "filename" : "AppIcon-Light-128.png",  "idiom" : "mac", "scale" : "1x", "size" : "128x128" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon-Dark-128.png",  "idiom" : "mac", "scale" : "1x", "size" : "128x128" },
    { "filename" : "AppIcon-Light-256.png",  "idiom" : "mac", "scale" : "2x", "size" : "128x128" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon-Dark-256.png",  "idiom" : "mac", "scale" : "2x", "size" : "128x128" },
    { "filename" : "AppIcon-Light-256.png",  "idiom" : "mac", "scale" : "1x", "size" : "256x256" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon-Dark-256.png",  "idiom" : "mac", "scale" : "1x", "size" : "256x256" },
    { "filename" : "AppIcon-Light-512.png",  "idiom" : "mac", "scale" : "2x", "size" : "256x256" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon-Dark-512.png",  "idiom" : "mac", "scale" : "2x", "size" : "256x256" },
    { "filename" : "AppIcon-Light-512.png",  "idiom" : "mac", "scale" : "1x", "size" : "512x512" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon-Dark-512.png",  "idiom" : "mac", "scale" : "1x", "size" : "512x512" },
    { "filename" : "AppIcon-Light-1024.png", "idiom" : "mac", "scale" : "2x", "size" : "512x512" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "AppIcon-Dark-1024.png", "idiom" : "mac", "scale" : "2x", "size" : "512x512" }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
JSON

echo "==> [3/5] Compiling Swift 6.2 macOS 26+ Liquid Glass shell (Release -O + dead_strip)..."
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

echo "==> [4/5] Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_BIN_DIR" "$RESOURCES_DIR"

cp "$SWIFT_BIN" "$MACOS_BIN_DIR/$EXECUTABLE_NAME"
cp "$HOST_BIN"  "$MACOS_BIN_DIR/$HOST_EXECUTABLE_NAME"
strip -x "$MACOS_BIN_DIR/$EXECUTABLE_NAME"
strip -x "$MACOS_BIN_DIR/$HOST_EXECUTABLE_NAME"
chmod +x "$MACOS_BIN_DIR/$EXECUTABLE_NAME" "$MACOS_BIN_DIR/$HOST_EXECUTABLE_NAME"

cp "$ICON_WORK_DIR/AppIcon.icns"      "$RESOURCES_DIR/AppIcon.icns"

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

# Compile Assets.car via actool if available
HAS_ASSETS_CAR=0
if xcrun --find actool >/dev/null 2>&1; then
  ACTOOL_BIN="$(xcrun --find actool)"
  echo "==> Compiling Assets.xcassets with $ACTOOL_BIN (deployment target 26.0)..."
  if "$ACTOOL_BIN" "$MACOS_ROOT/Resources/Assets.xcassets" \
      --compile "$RESOURCES_DIR" \
      --platform macosx \
      --minimum-deployment-target 26.0 \
      --app-icon AppIcon \
      --output-partial-info-plist "$DIST_DIR/assetcatalog_info.plist" >/dev/null 2>&1; then
    rm -f "$DIST_DIR/assetcatalog_info.plist"
    [[ -f "$RESOURCES_DIR/Assets.car" ]] && HAS_ASSETS_CAR=1
  fi
fi

ICON_NAME_PLIST=""
if [[ "$HAS_ASSETS_CAR" -eq 1 ]]; then
  ICON_NAME_PLIST="<key>CFBundleIconName</key><string>AppIcon</string>"
else
  cp "$ICON_WORK_DIR/AppIcon-Dark.icns" "$RESOURCES_DIR/AppIcon-Dark.icns"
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
du -sh "$APP_BUNDLE" "$MACOS_BIN_DIR/$EXECUTABLE_NAME" "$MACOS_BIN_DIR/$HOST_EXECUTABLE_NAME"

if [[ "$INSTALL_TO_APPLICATIONS" -eq 1 ]]; then
  echo "==> Installing to /Applications/Prism.app..."
  osascript -e 'tell application "Prism" to quit' >/dev/null 2>&1 || true
  sleep 1
  rm -rf "/Applications/Prism.app"
  cp -R "$APP_BUNDLE" "/Applications/Prism.app"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/Prism.app" >/dev/null 2>&1 || true
  echo "==> Installed to /Applications/Prism.app"
fi
