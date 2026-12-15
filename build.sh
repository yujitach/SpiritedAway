#!/bin/bash
# Builds "Spirited Away.app" into ./build.
#   ./build.sh            build only
#   ./build.sh install    build and copy to /Applications
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Spirited Away.app"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/SpiritedAway"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SpiritedAway"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Ad-hoc signature so the app runs locally and can register as a login item.
codesign --force --sign - --options runtime "$APP"

echo "Built $APP"

if [[ "${1:-}" == "install" ]]; then
    osascript -e 'quit app "Spirited Away"' 2>/dev/null || true
    rm -rf "/Applications/Spirited Away.app"
    cp -R "$APP" /Applications/
    echo "Installed to /Applications/Spirited Away.app"
fi
