#!/bin/bash
# Builds "Archisa Tools.app" into ./build
set -euo pipefail
cd "$(dirname "$0")/.."

echo "› Compiling (release)…"
swift build -c release

APP="build/Archisa Tools.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/ArchisaTools" "$APP/Contents/MacOS/ArchisaTools"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ -f Resources/AppIcon.icns ]; then cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"; fi
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"

# Ad-hoc signature so macOS will run it and remember its permissions.
codesign --force --deep --sign - "$APP"

echo "✓ Built $APP"
