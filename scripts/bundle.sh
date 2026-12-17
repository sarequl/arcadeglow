#!/usr/bin/env bash
# Builds Afterglow.app into ./dist. Needs only the Xcode Command Line Tools.
#   ./scripts/bundle.sh            release build
#   CONFIG=debug ./scripts/bundle.sh
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
VERSION="${VERSION:-0.1.0}"
APP="dist/Afterglow.app"

echo "› building ($CONFIG)"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Afterglow"

echo "› building demo core"
mkdir -p .build/cores
clang -O2 -dynamiclib -o .build/cores/afterglow_demo_libretro.dylib TestCore/glowworm.c

echo "› rendering icon"
ICONSET=".build/Afterglow.iconset"
swift scripts/make-icon.swift "$ICONSET" >/dev/null
iconutil -c icns "$ICONSET" -o .build/Afterglow.icns

echo "› assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Cores"
cp "$BIN" "$APP/Contents/MacOS/Afterglow"
cp .build/cores/afterglow_demo_libretro.dylib "$APP/Contents/Resources/Cores/"
cp .build/Afterglow.icns "$APP/Contents/Resources/Afterglow.icns"
sed "s/__VERSION__/$VERSION/g" Resources/Info.plist > "$APP/Contents/Info.plist"

echo "› ad-hoc signing"
codesign --force --sign - "$APP/Contents/Resources/Cores/afterglow_demo_libretro.dylib"
codesign --force --sign - "$APP"

echo "✓ $APP"
