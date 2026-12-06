#!/bin/bash
# Builds the app, copies it to /Applications and starts it.
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build.sh

DEST="/Applications/Archisa Tools.app"
echo "› Installing to ${DEST}…"
pkill -x ArchisaTools 2>/dev/null || true
sleep 0.5
rm -rf "$DEST"
cp -R "build/Archisa Tools.app" "$DEST"

echo "› Starting Archisa Tools…"
open "$DEST"
echo "✓ Done. Hover the notch or press ⌃⌥Space."
