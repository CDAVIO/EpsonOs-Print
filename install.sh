#!/bin/bash
# EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
# Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).
# EpsonOs Print - installer for macOS.
#
# Install or update:
#   curl -fsSL https://raw.githubusercontent.com/CDAVIO/EpsonOs-Print/main/install.sh | bash
# Remove the app:
#   curl -fsSL https://raw.githubusercontent.com/CDAVIO/EpsonOs-Print/main/install.sh | bash -s -- --uninstall
#
# The script never asks for a password and never uses sudo.
set -euo pipefail

REPO="CDAVIO/EpsonOs-Print"
APP_NAME="EpsonOs Print.app"
BUNDLE_ID="io.cdav.epsonosprint"
ZIP_NAME="EpsonOs-Print.zip"
DOWNLOAD="https://github.com/$REPO/releases/latest/download"

say() { printf '%s\n' "$*"; }
fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }

bundle_id() {
    /usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$1/Contents/Info.plist" 2>/dev/null || true
}

quit_app() {
    if pgrep -x EpsonOsPrint >/dev/null 2>&1; then
        say "Closing the running app"
        osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
        sleep 2
    fi
}

[ "$(uname -s)" = "Darwin" ] || fail "This app works only on macOS."
MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[ "$MAJOR" -ge 13 ] || fail "macOS 13 or newer is needed. This Mac has macOS $(sw_vers -productVersion)."

if [ "${1:-}" = "--uninstall" ]; then
    quit_app
    for folder in "/Applications" "$HOME/Applications"; do
        target="$folder/$APP_NAME"
        if [ -d "$target" ] && [ "$(bundle_id "$target")" = "$BUNDLE_ID" ]; then
            rm -rf "$target"
            say "Removed $target"
        fi
    done
    if [ "${2:-}" = "--all" ]; then
        rm -rf "$HOME/Library/Application Support/EpsonOs Print"
        defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
        say "Removed the settings and the history list"
    else
        say "Settings and history are kept. To remove them too, run again with: --uninstall --all"
    fi
    say "Done. Your scanned files were not touched."
    exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

build_from_source() {
    command -v swift >/dev/null 2>&1 || fail "Download failed and Swift is not installed. Open https://github.com/$REPO/releases and try again later."
    command -v git >/dev/null 2>&1 || fail "Download failed and git is not installed."
    say "Building from source (this takes a few minutes)"
    git clone --depth 1 "https://github.com/$REPO.git" "$WORK/source" >/dev/null 2>&1 || fail "Cannot download the source code."
    (cd "$WORK/source" && ./scripts/build-app.sh >/dev/null) || fail "The build failed."
    mkdir -p "$WORK/app"
    ditto "$WORK/source/build/$APP_NAME" "$WORK/app/$APP_NAME"
}

say "Downloading EpsonOs Print"
if curl -fsSL --proto '=https' --tlsv1.2 -o "$WORK/$ZIP_NAME" "$DOWNLOAD/$ZIP_NAME" \
    && curl -fsSL --proto '=https' --tlsv1.2 -o "$WORK/$ZIP_NAME.sha256" "$DOWNLOAD/$ZIP_NAME.sha256"; then
    EXPECTED="$(awk '{print $1}' "$WORK/$ZIP_NAME.sha256")"
    ACTUAL="$(shasum -a 256 "$WORK/$ZIP_NAME" | awk '{print $1}')"
    [ -n "$EXPECTED" ] && [ "$EXPECTED" = "$ACTUAL" ] || fail "The download is damaged (checksum does not match). Nothing was installed."
    say "Checksum is correct"
    mkdir -p "$WORK/app"
    ditto -x -k "$WORK/$ZIP_NAME" "$WORK/app"
else
    build_from_source
fi

NEW="$WORK/app/$APP_NAME"
[ -d "$NEW" ] || fail "The app was not found in the download."
[ "$(bundle_id "$NEW")" = "$BUNDLE_ID" ] || fail "The download is not EpsonOs Print. Nothing was installed."
codesign --verify --deep "$NEW" >/dev/null 2>&1 || fail "The app signature is broken. Nothing was installed."

DEST="/Applications"
if [ ! -w "$DEST" ]; then
    DEST="$HOME/Applications"
    mkdir -p "$DEST"
fi

quit_app
# Remove the copy from an older name of this same app, so only one app is left.
for folder in "/Applications" "$HOME/Applications"; do
    old="$folder/Epson Print - CDAV.IO.app"
    if [ -d "$old" ] && [ "$(bundle_id "$old")" = "io.cdav.epsonprint" ]; then
        rm -rf "$old" 2>/dev/null || true
    fi
done
rm -rf "$DEST/$APP_NAME"
ditto "$NEW" "$DEST/$APP_NAME"

# Tell macOS about the new copy, so the Dock and the Apps view show the current icon after an update.
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
touch "$DEST/$APP_NAME" 2>/dev/null || true
if [ -x "$LSREGISTER" ]; then "$LSREGISTER" -f "$DEST/$APP_NAME" >/dev/null 2>&1 || true; fi
xattr -dr com.apple.quarantine "$DEST/$APP_NAME" >/dev/null 2>&1 || true

say "Installed: $DEST/$APP_NAME"
say "The first time, macOS asks to find devices on your local network. Press Allow."
open "$DEST/$APP_NAME"
