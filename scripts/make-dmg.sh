#!/bin/bash
# Builds a universal Pocket Bridge.app and packages it as dist/PocketBridge-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(grep 'MARKETING_VERSION' project.yml | head -1 | sed -E 's/.*"([^"]+)".*/\1/')
xcodegen generate >/dev/null
xcodebuild -project PocketSurface.xcodeproj -scheme PocketBridge -configuration Release \
  -derivedDataPath build/bridge ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build | tail -1
STAGE=build/dmg-stage
rm -rf "$STAGE" && mkdir -p "$STAGE" dist
cp -R build/bridge/Build/Products/Release/PocketBridge.app "$STAGE/Pocket Bridge.app"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/READ ME FIRST.txt" <<TXT
Pocket Bridge $VERSION
1. Drag "Pocket Bridge" onto Applications.
2. First launch: right-click the app, choose Open, then Open again (the app is not notarized).
   If macOS still blocks it, run in Terminal:  xattr -dr com.apple.quarantine "/Applications/Pocket Bridge.app"
3. A piano-keys icon appears in the menu bar. In the Pocket Surface iPhone app leave Output on "Mac helper".
4. In Logic the MIDI input is "Pocket Surface".
TXT
rm -f "dist/PocketBridge-$VERSION.dmg"
hdiutil create -volname "Pocket Bridge $VERSION" -srcfolder "$STAGE" -ov -format UDZO "dist/PocketBridge-$VERSION.dmg" >/dev/null
echo "Built dist/PocketBridge-$VERSION.dmg"
