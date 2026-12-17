#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
swiftc Sources/MapleMotion.swift Sources/SnowHome.swift Sources/SnowRelay.swift Tests/Internet/main.swift -o build/internet-test
build/internet-test
