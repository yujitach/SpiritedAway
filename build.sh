#!/bin/bash
# Command-line build of the Xcode project; the result is the same as
# Product ▸ Build in Xcode with the Release configuration.
#   ./build.sh            builds build/Spirited Away.app
#   ./build.sh install    also copies it to /Applications
set -euo pipefail
cd "$(dirname "$0")"

xcodebuild -project SpiritedAway.xcodeproj -scheme SpiritedAway \
    -configuration Release -destination "generic/platform=macOS" -derivedDataPath build/DerivedData \
    -quiet build

APP="build/Spirited Away.app"
rm -rf "$APP"
cp -R "build/DerivedData/Build/Products/Release/Spirited Away.app" "$APP"
echo "Built $APP"

if [[ "${1:-}" == "install" ]]; then
    osascript -e 'quit app "Spirited Away"' 2>/dev/null || true
    rm -rf "/Applications/Spirited Away.app"
    cp -R "$APP" /Applications/
    echo "Installed to /Applications/Spirited Away.app"
fi
