#!/usr/bin/env bash
# Builds ArcadeGlow.app into ./dist. Needs only the Xcode Command Line Tools.
#   ./scripts/bundle.sh            release build
#   CONFIG=debug ./scripts/bundle.sh
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
VERSION="${VERSION:-0.1.0}"
APP="dist/ArcadeGlow.app"

echo "› building ($CONFIG)"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/ArcadeGlow"

echo "› building demo core"
mkdir -p .build/cores
clang -O2 -dynamiclib -o .build/cores/arcadeglow_demo_libretro.dylib TestCore/glowworm.c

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
