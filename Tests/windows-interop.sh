#!/bin/bash
# Requires macOS, swiftc and .NET 10. Use --build-only to skip both WSS connections.
set -eu
cd "$(dirname "$0")/.."
case "${1:-}" in
  ""|--build-only) ;;
  *) echo "Usage: Tests/windows-interop.sh [--build-only]" >&2; exit 2 ;;
esac
stage="$PWD/build/windows-interop"
mkdir -p "$stage"

if [[ -x build/win-sdk/dotnet/dotnet ]]; then
  export PATH="$PWD/build/win-sdk/dotnet:$PATH"
fi

swiftc Sources/{MapleMotion,SnowHome,SnowRelay}.swift Tests/WindowsInterop/main.swift -o "$stage/mac"
dotnet build Tests/WindowsInterop/Interop.csproj -c Release --artifacts-path "$stage/build" \
  -o "$stage/test" --nologo
if [[ "${1:-}" == --build-only ]]; then exit 0; fi
dotnet "$stage/test/Interop.dll" "$stage/mac"
