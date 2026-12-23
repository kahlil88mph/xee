#!/bin/sh
# Redraw the app icon and the document icons (see draw-icons.swift).
# Artwork/ holds the originals; results go to the asset catalog and Resources/DocumentIcons.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
xcrun swiftc -O -o "$work/draw-icons" Scripts/draw-icons.swift
mkdir "$work/sets"
"$work/draw-icons" Artwork Resources/Icons.xcassets/Xee.appiconset "$work/sets"
mkdir -p Resources/DocumentIcons
for set in "$work"/sets/*.iconset; do
	iconutil -c icns -o "Resources/DocumentIcons/$(basename "$set" .iconset).icns" "$set"
done
echo "$(ls Resources/DocumentIcons | wc -l) document icons"
