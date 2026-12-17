#!/usr/bin/env bash
# Packs dist/ArcadeGlow.app into dist/ArcadeGlow-<version>.dmg with an
# Applications shortcut, so installing is drag and drop.
#   VERSION=1.2.0 ./scripts/make-dmg.sh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.1.0}"
APP="dist/ArcadeGlow.app"
DMG="dist/ArcadeGlow-$VERSION.dmg"
[[ -d "$APP" ]] || { echo "Build the app first: ./scripts/bundle.sh" >&2; exit 1; }

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -volname "ArcadeGlow" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
echo "✓ $DMG"
