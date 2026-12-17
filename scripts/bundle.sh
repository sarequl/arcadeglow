#!/usr/bin/env bash
# Builds ArcadeGlow.app into ./dist. Needs only the Xcode Command Line Tools.
#   ./scripts/bundle.sh            release build
#   CONFIG=debug ./scripts/bundle.sh
#   UNIVERSAL=1 VERSION=1.2.0 ./scripts/bundle.sh   Apple Silicon + Intel (needs full Xcode)
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
VERSION="${VERSION:-0.1.0}"
APP="dist/ArcadeGlow.app"

ARCH_FLAGS=()
CLANG_ARCHS=()
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  ARCH_FLAGS=(--arch arm64 --arch x86_64)
  CLANG_ARCHS=(-arch arm64 -arch x86_64)
fi

echo "› building ($CONFIG${UNIVERSAL:+, universal})"
swift build -c "$CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN="$(swift build -c "$CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)/ArcadeGlow"

echo "› building demo core"
mkdir -p .build/cores
clang -O2 ${CLANG_ARCHS[@]+"${CLANG_ARCHS[@]}"} -dynamiclib -o .build/cores/arcadeglow_demo_libretro.dylib TestCore/glowworm.c

echo "› rendering icon"
ICONSET=".build/ArcadeGlow.iconset"
swift scripts/make-icon.swift "$ICONSET" >/dev/null
iconutil -c icns "$ICONSET" -o .build/ArcadeGlow.icns

echo "› assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Cores"
cp "$BIN" "$APP/Contents/MacOS/ArcadeGlow"
cp .build/cores/arcadeglow_demo_libretro.dylib "$APP/Contents/Resources/Cores/"
cp .build/ArcadeGlow.icns "$APP/Contents/Resources/ArcadeGlow.icns"
sed "s/__VERSION__/$VERSION/g" Resources/Info.plist > "$APP/Contents/Info.plist"

echo "› ad-hoc signing"
codesign --force --sign - "$APP/Contents/Resources/Cores/arcadeglow_demo_libretro.dylib"
codesign --force --sign - "$APP"

echo "✓ $APP"
