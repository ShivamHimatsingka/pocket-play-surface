#!/bin/bash
# Builds Pocket Bridge (the Mac helper) and installs it to ~/Applications, then opens it.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate >/dev/null
xcodebuild -project PocketSurface.xcodeproj -scheme PocketBridge -configuration Release \
  -derivedDataPath build/bridge build | tail -1
mkdir -p ~/Applications
rm -rf ~/Applications/PocketBridge.app
cp -R build/bridge/Build/Products/Release/PocketBridge.app ~/Applications/
pkill -x PocketBridge || true
open ~/Applications/PocketBridge.app
echo "Installed ~/Applications/PocketBridge.app (menu-bar keys icon)."
echo "To start it at login: System Settings > General > Login Items > add PocketBridge."
