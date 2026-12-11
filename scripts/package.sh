#!/bin/bash
# Packages build/ClearMyMac.app into dist/ClearMyMac-<version>.zip and .dmg,
# plus a SHA256SUMS.txt. Run ./build_app.sh first.
#
#   scripts/package.sh 1.2.0
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?usage: scripts/package.sh <version>}"
APP="build/ClearMyMac.app"
NAME="ClearMyMac-${VERSION}"

[ -d "$APP" ] || { echo "error: $APP not found, run ./build_app.sh first" >&2; exit 1; }

rm -rf dist
mkdir -p dist

# Zip (ditto keeps extended attributes, signatures and symlinks intact).
ditto -c -k --sequesterRsrc --keepParent "$APP" "dist/${NAME}.zip"

# Drag-to-Applications disk image.
STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "ClearMyMac ${VERSION}" -srcfolder "$STAGE" \
    -ov -format UDZO -fs HFS+ "dist/${NAME}.dmg" >/dev/null
rm -rf "$STAGE"

(cd dist && shasum -a 256 "${NAME}.zip" "${NAME}.dmg" > SHA256SUMS.txt)
echo "Packaged:"
ls -lh dist
