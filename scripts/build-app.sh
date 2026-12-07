#!/usr/bin/env bash
# Builds write0.app (release, universal arm64 + x86_64, ad-hoc signed) into build/.
# Usage: scripts/build-app.sh [--open]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/write0.app"
WORK="$ROOT/build/tmp"

cd "$ROOT"
# Build each architecture separately and merge with lipo. A single
# multi-arch `swift build` goes through the Xcode build system, which
# fails on some toolchains (e.g. the GitHub macOS runner).
# Each binary is copied out right away, because some toolchains write
# every architecture to the same output path.
rm -rf "$WORK" && mkdir -p "$WORK"
BINS=()
for ARCH in arm64 x86_64; do
  swift build -c release --product Write0 --arch "$ARCH"
  cp "$(swift build -c release --arch "$ARCH" --show-bin-path)/Write0" "$WORK/Write0-$ARCH"
  BINS+=("$WORK/Write0-$ARCH")
done

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "${BINS[@]}" -output "$APP/Contents/MacOS/Write0"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp -R "$ROOT/Resources/Fonts" "$APP/Contents/Resources/Fonts"

swift "$ROOT/scripts/make-icon.swift" "$ROOT/Resources/logo.png" "$WORK/AppIcon.iconset"
iconutil -c icns "$WORK/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$WORK"

codesign --force --sign - "$APP" >/dev/null
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/Write0"))"

if [[ "${1:-}" == "--open" ]]; then
  open "$APP"
fi
