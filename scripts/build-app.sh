#!/usr/bin/env bash
# Builds write0.app (release, ad-hoc signed) into build/.
# Usage: scripts/build-app.sh [--open]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/write0.app"
WORK="$ROOT/build/tmp"

cd "$ROOT"
swift build -c release --product Write0
BIN="$(swift build -c release --show-bin-path)/Write0"

rm -rf "$APP" "$WORK"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$WORK"
cp "$BIN" "$APP/Contents/MacOS/Write0"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp -R "$ROOT/Resources/Fonts" "$APP/Contents/Resources/Fonts"

swift "$ROOT/scripts/make-icon.swift" "$ROOT/Resources/logo.png" "$WORK/AppIcon.iconset"
iconutil -c icns "$WORK/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$WORK"

codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"

if [[ "${1:-}" == "--open" ]]; then
  open "$APP"
fi
