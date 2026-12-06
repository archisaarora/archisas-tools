#!/bin/bash
# Builds a universal (Apple Silicon + Intel) app, zips it, and publishes it as a
# GitHub release so ./scripts/install.sh can download it instead of building.
#   ./scripts/release.sh          version from Resources/Info.plist
#   ./scripts/release.sh 1.1      a specific version
# Needs the GitHub CLI (brew install gh; gh auth login).
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)}"
TAG="v$VERSION"

./scripts/build.sh --universal
ZIP="build/ArchisaTools.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "build/Archisa Tools.app" "$ZIP"
echo "✓ Zipped $ZIP ($(du -h "$ZIP" | cut -f1 | tr -d ' '))"

if gh release view "$TAG" >/dev/null 2>&1; then
    echo "› Release $TAG exists, replacing its download…"
    gh release upload "$TAG" "$ZIP" --clobber
else
    echo "› Publishing release ${TAG}…"
    gh release create "$TAG" "$ZIP" --title "Archisa's Tools $VERSION" --notes "Download and install with:

\`\`\`
curl -fsSL https://raw.githubusercontent.com/archisaarora/archisas-tools/main/scripts/install.sh | bash
\`\`\`"
fi
echo "✓ Released $TAG. install.sh now downloads this build."
