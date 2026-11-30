#!/bin/zsh
# Builds Thrust.app and packages it for a GitHub release:
#   dist/Thrust-v<version>-macOS-arm64.dmg, .zip and SHA256SUMS.txt
# Usage: ./package_release.sh 1.1
set -euo pipefail

cd "$(dirname "$0")"
VERSION="${1:-1.1}"
NAME="Thrust-v${VERSION}-macOS-arm64"

./bundle_app.sh

rm -rf dist
mkdir -p dist

# Zip (keeps the code signature and bundle structure intact)
ditto -c -k --norsrc --keepParent "Thrust.app" "dist/${NAME}.zip"

# Disk image with a drag-to-Applications layout
STAGE="$(mktemp -d)"
ditto --norsrc --noextattr "Thrust.app" "$STAGE/Thrust.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Thrust ${VERSION}" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "dist/${NAME}.dmg" >/dev/null
rm -rf "$STAGE"

(cd dist && shasum -a 256 "${NAME}.dmg" "${NAME}.zip" > SHA256SUMS.txt)
ls -l dist
cat dist/SHA256SUMS.txt
