#!/bin/bash
# EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
# Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).
# Builds "EpsonOs Print.app" into the build folder.
# Usage: scripts/build-app.sh [--universal]
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
APP_NAME="EpsonOs Print"
VERSION="$(cat VERSION 2>/dev/null || echo 1.0.0)"
OUT="$ROOT/build"
APP="$OUT/$APP_NAME.app"

ARCHS=()
if [ "${1:-}" = "--universal" ]; then
    ARCHS=(--arch arm64 --arch x86_64)
fi
swift build -c release ${ARCHS[@]+"${ARCHS[@]}"}
BIN="$(swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)/EpsonPrint"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/EpsonOsPrint"
if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi
# The license travels inside every copy of the app.
cp "$ROOT/LICENSE" "$APP/Contents/Resources/LICENSE.txt"
cp "$ROOT/NOTICE.md" "$APP/Contents/Resources/NOTICE.md"
sed "s/__VERSION__/$VERSION/g" "$ROOT/Resources/Info.plist" > "$APP/Contents/Info.plist"

# Local signature (no Apple account needed). It lets macOS remember the app's permissions.
codesign --force --sign - --identifier io.cdav.epsonosprint "$APP" >/dev/null 2>&1

echo "$APP"
