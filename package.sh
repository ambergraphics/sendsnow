#!/bin/bash
set -eu
cd "$(dirname "$0")"
app=build/SendSnow.app
codesign --verify --strict "$app"
stage=$(mktemp -d)
download=''
trap 'rm -rf "$stage"; if [[ -n "$download" ]]; then rm -f "$download"; fi' EXIT
ditto "$app" "$stage/SendSnow.app"
ln -s /Applications "$stage/Applications"
hdiutil create -ov -volname SendSnow -srcfolder "$stage" -format UDZO build/SendSnow.dmg
hdiutil verify build/SendSnow.dmg

# Only replace the file served to browsers after the image passes verification.
download=$(mktemp web/.SendSnow.XXXXXXXX)
cp build/SendSnow.dmg "$download"
chmod 644 "$download"
mv -f "$download" web/SendSnow.dmg
