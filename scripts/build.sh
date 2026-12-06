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

fail() { echo "" >&2; echo "✗ $1" >&2; [ -n "${2:-}" ] && echo "  $2" >&2; exit 1; }

# --- What this needs: macOS 14+, Apple's Command Line Tools (or Xcode) with Swift 5.10+ ---
MACOS_MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[ "$MACOS_MAJOR" -ge 14 ] || fail "Archisa Tools needs macOS 14 Sonoma or newer (this Mac has $(sw_vers -productVersion))."
if ! xcrun --find swift >/dev/null 2>&1; then
    fail "Building needs Apple's Command Line Tools." "Install them with:  xcode-select --install   then run this again."
fi
SWIFT_VERSION="$(swift --version 2>&1 | sed -nE 's/.*Swift version ([0-9]+)\.([0-9]+).*/\1.\2/p' | head -1)"
if [ -n "$SWIFT_VERSION" ]; then
    S_MAJOR="${SWIFT_VERSION%%.*}"; S_MINOR="${SWIFT_VERSION#*.}"
    if [ "$S_MAJOR" -lt 5 ] || { [ "$S_MAJOR" -eq 5 ] && [ "$S_MINOR" -lt 10 ]; }; then
        fail "Swift $SWIFT_VERSION is too old (needs 5.10 or newer)." "Update with:  softwareupdate --install --all   (or update Xcode / Command Line Tools)"
    fi
fi

# Swift's build cache remembers the folder it was made in. If this folder was moved
# or copied (with its hidden .build folder), that cache breaks the build, so start fresh.
STAMP=".build/.archisa-source-path"
if [ -d .build ] && [ "$(cat "$STAMP" 2>/dev/null)" != "$PWD" ]; then
    rm -rf .build
fi
mkdir -p .build
echo "$PWD" > "$STAMP"

compile() { # $1 = optional target triple
    local args=(-c release)
    [ -n "${1:-}" ] && args+=(--triple "$1")
    if ! swift build "${args[@]}" >>"$LOG" 2>&1; then
        # A stale or broken cache: clear it and try once more.
        if grep -qE "module cache path|missing required module|compiled with module cache|PCH was compiled|could not build module" "$LOG"; then
            rm -rf .build && mkdir -p .build && echo "$PWD" > "$STAMP"
            echo "--- retrying with a clean build folder ---" >>"$LOG"
            swift build "${args[@]}" >>"$LOG" 2>&1 && { swift build "${args[@]}" --show-bin-path 2>>"$LOG"; return; }
        fi
        if grep -q "agree to the Xcode" "$LOG" || grep -q "license" "$LOG"; then
            fail "Xcode's license hasn't been accepted on this Mac." "Run:  sudo xcodebuild -license accept   then run this again."
        fi
        echo "" >&2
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
# codesign only finds identities in keychains on the search list.
ensure_listed() {
    local kc="$1"
    security list-keychains -d user | grep -q "$kc" && return 0
    # shellcheck disable=SC2046
    security list-keychains -d user -s $(security list-keychains -d user | sed 's/^ *"//; s/"$//') "$kc"
}
KC="$HOME/.archisa-tools/signing.keychain-db"
if [ -f "$KC" ] && ensure_listed "$KC" && security unlock-keychain -p archisa-tools-signing "$KC" 2>>"$LOG" \
   && codesign --force --deep --keychain "$KC" --sign "Archisa Tools Signing" "$APP" >>"$LOG" 2>&1; then
    :
else
    codesign --force --deep --sign - "$APP" >>"$LOG" 2>&1
fi

echo "✓ Built $APP"
