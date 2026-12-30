#!/bin/bash
set -e
APP="build/Release/BLEUnlock.app"
NAME="BLEUnlock"
VERSION=$(rg -o 'MARKETING_VERSION = [^;]+' BLEUnlock.xcodeproj/project.pbxproj | head -1 | sed 's/[^0-9.]//g')
DIST="dist"

# Refuse to clean through symlinked dist paths (same hazard as build.sh)
for p in "$DIST" "$DIST/dmg-staging"; do
  if [ -L "$p" ]; then
    echo "error: $p is a symlink; refusing to clean through it" >&2
    exit 1
  fi
done

# Build (clean + ad-hoc re-sign)
bash build.sh -scheme BLEUnlock -configuration Release -destination 'platform=macOS' build

# Create staging directory
rm -rf "$DIST/dmg-staging"
mkdir -p "$DIST/dmg-staging"
cp -R "$APP" "$DIST/dmg-staging/"
ln -s /Applications "$DIST/dmg-staging/Applications"

# Create DMG
OUT="$DIST/$NAME-$VERSION.dmg"
rm -f "$OUT"
diskutil image create from "$DIST/dmg-staging" --volumeName "$NAME" --format UDZO "$OUT" 2>/dev/null

# Clean staging
rm -rf "$DIST/dmg-staging"

echo "DMG: $OUT ($(du -sh "$OUT" | cut -f1))"
