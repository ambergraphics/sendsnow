#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
sources=()
for file in Sources/*.swift; do
  case "$file" in Sources/main.swift|Sources/Dashboard.swift|Sources/AmbientSnow.swift|Sources/MapleMenu.swift|Sources/DesktopSnowMail.swift|Sources/PhysicsChecks.swift|Sources/Notch.swift|Sources/Home.swift|Sources/Quick*.swift|Sources/Studio*.swift|Sources/SnowHome.swift|Sources/SnowRelay.swift) continue ;; esac
  sources+=("$file")
done
swiftc -whole-module-optimization "${sources[@]}" Tests/Overlay/*.swift -o build/overlay-test
build/overlay-test "$@"
