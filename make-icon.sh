#!/bin/bash
# Regenerates the app icon PNGs from the menu bar ghost (GhostIcon.swift).
set -euo pipefail
cd "$(dirname "$0")"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cp Resources/make-icon.swift "$TMP/main.swift"
swiftc -o "$TMP/make-icon" "$TMP/main.swift" Sources/SpiritedAway/GhostIcon.swift
"$TMP/make-icon" Sources/SpiritedAway/Assets.xcassets/AppIcon.appiconset
