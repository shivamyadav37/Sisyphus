#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
work="$PWD/.build/bundle"
app="$PWD/dist/Sisyphus.app"
mkdir -p "$work/modules" "$app/Contents/MacOS" "$app/Contents/Resources"
export MACOSX_DEPLOYMENT_TARGET=14.0
xcrun clang -O2 -c Sources/ArchiveReader/extract.c -ISources/ArchiveReader/include -o "$work/extract.o"
xcrun swiftc -O -swift-version 5 -module-name Sisyphus -module-cache-path "$work/modules" \
    -ISources/ArchiveReader/include Sources/Sisyphus/*.swift "$work/extract.o" -larchive -o "$work/Sisyphus"
cp "$work/Sisyphus" "$app/Contents/MacOS/"
cp Info.plist "$app/Contents/"
cp assets/AppIcon.icns assets/logo.png assets/djvu.js assets/djvujs-LICENSE.md "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Built $app"
