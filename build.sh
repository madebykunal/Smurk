#!/bin/zsh
# Builds Smurk.app and Smurk.dmg.  Requires only the Xcode Command Line Tools.
#   ./build.sh            build using cached tools (downloads them on first run)
#   ./build.sh --fresh    re-download the latest yt-dlp and rebuild FFmpeg first
set -euo pipefail

ROOT="${0:A:h}"
VERSION="${SMURK_VERSION:-1.6.0}"
BUILD="$ROOT/build"
APP="$BUILD/Smurk.app"
DIST="$ROOT/dist"
# The macOS 26 SDK is used because the macOS 27 SDK needs Xcode's SwiftUI macro plugins.
# Set SDK=… to override (with full Xcode installed, any recent SDK works).
export SDK="${SDK:-$(xcrun --show-sdk-path --sdk macosx26.5 2>/dev/null || echo /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk)}"

mkdir -p "$BUILD" "$DIST"

echo "› Tools"
"$ROOT/scripts/fetch-tools.sh" ${1:+--force}

echo "› Icon"
rm -rf "$BUILD/AppIcon.iconset"
swift "$ROOT/scripts/make-icon.swift" "$BUILD/AppIcon.iconset" >/dev/null
iconutil -c icns "$BUILD/AppIcon.iconset" -o "$BUILD/AppIcon.icns"

echo "› Compile"
swiftc -O -wmo \
  -sdk "$SDK" \
  -Xlinker -dead_strip \
  -target arm64-apple-macos26.0 \
  -swift-version 6 \
  -default-isolation MainActor \
  -parse-as-library \
  "$ROOT"/Sources/Smurk/{App,Models,Services,Views}/*.swift \
  -o "$BUILD/Smurk"
# Runs YouTube's JavaScript on macOS's own engine (see Sources/JSRunner/main.swift).
swiftc -O -sdk "$SDK" -target arm64-apple-macos26.0 -swift-version 6 \
  "$ROOT/Sources/JSRunner/main.swift" -o "$BUILD/qjs"

echo "› Bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/Smurk" "$APP/Contents/MacOS/Smurk"
strip -x "$APP/Contents/MacOS/Smurk"
cp "$BUILD/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
mkdir -p "$APP/Contents/Resources/Tools/javascript"
cp -R "$BUILD/Tools/yt-dlp" "$BUILD/Tools/ffmpeg" "$APP/Contents/Resources/Tools/"
cp "$BUILD/qjs" "$APP/Contents/Resources/Tools/javascript/qjs"
strip -x "$APP/Contents/Resources/Tools/javascript/qjs"
codesign --force --sign - "$APP/Contents/Resources/Tools/javascript/qjs"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Smurk</string>
  <key>CFBundleDisplayName</key><string>Smurk</string>
  <key>CFBundleIdentifier</key><string>app.smurk.Smurk</string>
  <key>CFBundleExecutable</key><string>Smurk</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>Smurk</string>
  <key>NSAppleEventsUsageDescription</key><string>Smurk reads the address of your current browser tab so it can download the video on it.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>Smurk saves your videos and music to the Downloads folder.</string>
  <key>NSDesktopFolderUsageDescription</key><string>Smurk saves your videos and music to the folder you chose.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>Smurk saves your videos and music to the folder you chose.</string>
  <key>NSRemovableVolumesUsageDescription</key><string>Smurk saves your videos and music to the folder you chose.</string>
  <key>NSNetworkVolumesUsageDescription</key><string>Smurk saves your videos and music to the folder you chose.</string>
</dict>
</plist>
PLIST

echo "› Sign"
# Hardened runtime: other code can't be injected into Smurk. Its only exception is
# Apple Events, used to read the address of your browser's current tab.
ENTITLEMENTS="$BUILD/Smurk.entitlements"
cat > "$ENTITLEMENTS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.security.automation.apple-events</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - --timestamp=none --options runtime --entitlements "$ENTITLEMENTS" "$APP"
codesign --verify --strict "$APP"

echo "› Disk image"
STAGE="$BUILD/dmg"
rm -rf "$STAGE" && mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
DMG="$DIST/Smurk-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -quiet -volname "Smurk" -srcfolder "$STAGE" -fs HFS+ -format ULMO "$DMG"
rm -rf "$STAGE"

echo "✓ $(du -h "$DMG" | cut -f1)  $DMG  (installed: $(du -sh "$APP" | cut -f1))"
