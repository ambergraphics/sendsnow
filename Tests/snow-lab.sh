#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
stage=$(mktemp -d build/.snow-lab.XXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/Snow Lab.app"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SnowLab</string>
<key>CFBundleName</key><string>Snow Lab</string>
<key>CFBundleIdentifier</key><string>local.show.SendSnow.SnowLab</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
sources=()
for file in Sources/{BallGrip,Drifts,Environment,Extras,MapleLayer,MapleMotion,Motion,PetSprite,Sensors,Snow,Snowball,SnowOverlay,SnowSendTarget,Weather,WindowSnapshot}.swift; do
  sources+=("$file")
done
swiftc -whole-module-optimization -target "$(uname -m)-apple-macosx13.0" -O \
  "${sources[@]}" Tests/SnowLab/*.swift Tests/Overlay/{BallGestures,CapFall,TopEdge,WindowDrifts,WindowFalls,WindowSnapshots}.swift -o "$app/Contents/MacOS/SnowLab"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [[ -d "build/Snow Lab.app" ]]; then mv "build/Snow Lab.app" "$stage/previous.app"; fi
mv "$app" "build/Snow Lab.app"
