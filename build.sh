#!/bin/bash
set -e
# Clean build output before each compile
for dir in build/Release build/Debug; do
  if [ -d "$dir" ]; then
    rm -rf "${dir:?}/"*
  fi
done
# Run xcodebuild with all remaining arguments
xcodebuild "$@"
# Re-sign built .app bundles with ad-hoc signature (macOS 27 allows ad-hoc locally)
for app in build/Release/*.app build/Debug/*.app; do
  [ -d "$app" ] || continue
  for nested in "$app"/Contents/Library/LoginItems/*.app; do
    [ -d "$nested" ] && codesign -f -s - "$nested" 2>/dev/null
  done
  codesign -f -s - "$app" 2>/dev/null
done
