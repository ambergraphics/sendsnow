#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/studio
cp Assets/{Navigation,Studio,Pets}/* Assets/SendSnow.icns build/studio/
nice -n 8 swiftc -whole-module-optimization -target "$(uname -m)-apple-macosx13.0" Sources/{SnowHome,SnowRelay,MapleLayer,MapleMotion,PetSprite,Home,Studio*,Notch,Quick*,Wallpapers}.swift Tests/Notch/*.swift Tests/Studio/*.swift -o build/studio/preview
build/studio/preview
