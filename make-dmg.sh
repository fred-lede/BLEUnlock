#!/bin/bash
set -e
APP="build/Release/BLEUnlock.app"
NAME="BLEUnlock"
VERSION=$(rg -o 'MARKETING_VERSION = [^;]+' BLEUnlock.xcodeproj/project.pbxproj | head -1 | sed 's/[^0-9.]//g')
DIST="dist"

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
