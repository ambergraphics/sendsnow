#!/bin/bash
set -eu
cd "$(dirname "$0")"
app=build/SendSnow.app
stage=$(mktemp -d build/.stage.XXXXXX)
trap 'rm -rf "$stage"' EXIT
product="$stage/SendSnow.app"
mkdir -p "$product/Contents/MacOS"
mkdir -p "$product/Contents/Resources"
cp Assets/SendSnow.icns Assets/Pets/*.png Assets/Studio/* Assets/Navigation/*.png "$product/Contents/Resources/"
cat > "$product/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SendSnow</string>
<key>CFBundleIconFile</key><string>SendSnow.icns</string>
<key>CFBundleName</key><string>SendSnow</string>
<key>CFBundleIdentifier</key><string>local.show.SendSnow</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>18</string>
<key>CFBundleShortVersionString</key><string>0.6.8</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
swiftc -whole-module-optimization -target "$(uname -m)-apple-macosx13.0" -O Sources/*.swift -o "$product/Contents/MacOS/SendSnow"
/usr/bin/plutil -insert SendSnowBuiltAt -date "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$product/Contents/Info.plist"
codesign --force --sign - "$product"
codesign --verify --strict "$product"
if [[ -d "$app" ]]; then mv "$app" "$stage/previous.app"; fi
mv "$product" "$app"
