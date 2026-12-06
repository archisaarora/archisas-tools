#!/bin/bash
# Quits Archisa Tools and removes the app and its saved data.
set -euo pipefail

pkill -x ArchisaTools 2>/dev/null || true
rm -rf "/Applications/Archisa Tools.app"
rm -rf "$HOME/Library/Application Support/ArchisaTools"
defaults delete com.archisa.tools 2>/dev/null || true
tccutil reset All com.archisa.tools 2>/dev/null || true
echo "✓ Archisa Tools removed."
