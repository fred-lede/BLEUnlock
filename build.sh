#!/bin/bash
set -e

# Anchor the cleanup to this repository; never delete through a symlink
# (a symlinked build dir would make rm -rf wipe the link target).
REPO_ROOT=$(cd "$(dirname "$0")" && pwd -P)

for dir in build build/Release build/Debug; do
  if [ -L "$dir" ]; then
    echo "error: $dir is a symlink; refusing to clean through it" >&2
    exit 1
  fi
done

# Clean build output before each compile
for dir in build/Release build/Debug; do
  if [ -d "$dir" ]; then
    resolved=$(cd "$dir" && pwd -P)
    case "$resolved/" in
      "$REPO_ROOT/build/"*) ;;
      *)
        echo "error: $dir resolves outside this repository ($resolved); refusing to clean" >&2
        exit 1
        ;;
    esac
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
