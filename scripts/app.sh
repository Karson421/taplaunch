#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build dist
tmp=$(mktemp -d "$PWD/.build/package.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
app="$tmp/TapLaunch.app"
c="$app/Contents"
r="$c/Resources"
mkdir -p "$c/MacOS" "$r/shortcuts" "$tmp/AppIcon.iconset"
flags=(-target "$(uname -m)-apple-macosx14.0" -module-cache-path .build/modules -enable-bare-slash-regex -O -whole-module-optimization)
swiftc "${flags[@]}" app/*.swift -o "$c/MacOS/TapLaunch"
swiftc "${flags[@]}" handler/phase0.swift -o "$r/TapLaunch Helper"
swiftc "${flags[@]}" scripts/shortcut.swift -o "$r/generate"
strip -rSTx "$c/MacOS/TapLaunch" "$r/TapLaunch Helper" "$r/generate"
cp shortcuts/template.plist "$r/shortcuts/"
swift -module-cache-path .build/modules scripts/icon.swift "$tmp/AppIcon.iconset"
iconutil -c icns "$tmp/AppIcon.iconset" -o "$r/AppIcon.icns"
cat > "$c/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>TapLaunch</string>
<key>CFBundleIdentifier</key><string>local.taplaunch.desktop</string>
<key>CFBundleName</key><string>TapLaunch</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.5.0</string>
<key>CFBundleVersion</key><string>11</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSUbiquitousContainersUsageDescription</key><string>Creates a separate iCloud trigger file for each button.</string>
</dict></plist>
PLIST
plutil -lint "$c/Info.plist"
codesign --force --sign - "$r/TapLaunch Helper" "$r/generate"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
if [[ -e dist/TapLaunch.app ]]; then mv dist/TapLaunch.app "$tmp/old.app"; fi
mv "$app" dist/
