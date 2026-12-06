#!/bin/bash
# Builds "Archisa Tools.app" into ./build.
#   ./scripts/build.sh              this Mac's chip only (fast)
#   ./scripts/build.sh --universal  Apple Silicon + Intel in one app (for releases)
# Compiler output goes to build/build.log and is only shown if something fails.
set -euo pipefail
cd "$(dirname "$0")/.."

UNIVERSAL=0
[ "${1:-}" = "--universal" ] && UNIVERSAL=1

APP="build/Archisa Tools.app"
LOG="build/build.log"
mkdir -p build
: > "$LOG"

compile() { # $1 = optional target triple
    local args=(-c release)
    [ -n "${1:-}" ] && args+=(--triple "$1")
    if ! swift build "${args[@]}" >>"$LOG" 2>&1; then
        echo "✗ Build failed. The errors:" >&2
        grep -E "error:" "$LOG" | sed 's#^.*/Sources/#  Sources/#' | sort -u | head -20 >&2
        echo "  (Full log: $LOG)" >&2
        exit 1
    fi
    swift build "${args[@]}" --show-bin-path 2>>"$LOG"
}

printf "› Building Archisa Tools (about a minute the first time)…"
if [ "$UNIVERSAL" = 1 ]; then
    ARM="$(compile arm64-apple-macosx14.0)/ArchisaTools"
    INTEL="$(compile x86_64-apple-macosx14.0)/ArchisaTools"
else
    BIN="$(compile)/ArchisaTools"
fi
echo " done"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [ "$UNIVERSAL" = 1 ]; then
    lipo -create "$ARM" "$INTEL" -output "$APP/Contents/MacOS/ArchisaTools"
else
    cp "$BIN" "$APP/Contents/MacOS/ArchisaTools"
fi
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"

# Sign it. With ./scripts/setup-signing.sh done, every build gets the same signature
# and macOS keeps its permissions across updates; otherwise an ad-hoc one.
KC="$HOME/.archisa-tools/signing.keychain-db"
if [ -f "$KC" ] && security unlock-keychain -p archisa-tools-signing "$KC" 2>>"$LOG" \
   && codesign --force --deep --keychain "$KC" --sign "Archisa Tools Signing" "$APP" >>"$LOG" 2>&1; then
    :
else
    codesign --force --deep --sign - "$APP" >>"$LOG" 2>&1
fi

echo "✓ Built $APP"
