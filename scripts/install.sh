#!/bin/bash
# Installs Archisa Tools into /Applications and starts it.
#
#   Downloads the latest prebuilt app from GitHub (no Xcode or build tools needed):
#     curl -fsSL https://raw.githubusercontent.com/archisaarora/archisas-tools/main/scripts/install.sh | bash
#   or, from a clone:
#     ./scripts/install.sh
#
#   Build it from this folder's source instead:
#     ./scripts/install.sh --from-source
set -euo pipefail

REPO="archisaarora/archisas-tools"
ZIP_URL="${ARCHISA_ZIP_URL:-https://github.com/$REPO/releases/latest/download/ArchisaTools.zip}"
DEST="/Applications/Archisa Tools.app"

# The repo folder, if this script is being run from a clone (not piped from curl).
SRC=""
if [ -f "${BASH_SOURCE[0]:-}" ] && [ -f "$(dirname "${BASH_SOURCE[0]}")/../Package.swift" ]; then
    SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
APP=""

download() {
    curl -fsIL "$ZIP_URL" >/dev/null 2>&1 || return 1   # is there a release to download?
    echo "› Downloading Archisa Tools…"
    curl -fL --progress-bar "$ZIP_URL" -o "$TMP/ArchisaTools.zip" || return 1
    ditto -x -k "$TMP/ArchisaTools.zip" "$TMP/unzipped" 2>/dev/null || return 1
    APP="$TMP/unzipped/Archisa Tools.app"
    [ -d "$APP" ]
}

build_from_source() {
    if [ -z "$SRC" ]; then
        echo "✗ Couldn't download the app, and there's no source here to build from." >&2
        echo "  Check your internet connection, or clone the repo and run ./scripts/install.sh --from-source" >&2
        exit 1
    fi
    if ! xcrun --find swift >/dev/null 2>&1; then
        echo "✗ Building needs Apple's Command Line Tools. Install them with: xcode-select --install" >&2
        exit 1
    fi
    "$SRC/scripts/build.sh"
    APP="$SRC/build/Archisa Tools.app"
}

if [ "${1:-}" = "--from-source" ]; then
    build_from_source
elif ! download; then
    echo "  No download available, building it here instead."
    build_from_source
fi

echo "› Installing…"
pkill -x ArchisaTools 2>/dev/null || true
sleep 0.5
rm -rf "$DEST"
ditto "$APP" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

open "$DEST"
echo "✓ Installed. Hover the notch or press ⌃⌥Space."
