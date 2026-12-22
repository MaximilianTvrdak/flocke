#!/bin/bash
# Baut die Weitergabe-Version für Apple Silicon und Intel: dist/Flocke.zip + Prüfsumme.
# Ad-hoc signiert, enthält deshalb keine persönlichen Zertifikatsdaten.
set -euo pipefail
cd "$(dirname "$0")"
FLAGS=(-c release -Xswiftc -gnone -Xswiftc -file-prefix-map -Xswiftc "$PWD=.")
for ARCH in arm64 x86_64; do
  swift build "${FLAGS[@]}" --triple "$ARCH-apple-macosx14.0" --scratch-path ".build/release-$ARCH"
done
APP=dist/Flocke.app
rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create .build/release-{arm64,x86_64}/release/Flocke -output "$APP/Contents/MacOS/Flocke"
strip -S -x "$APP/Contents/MacOS/Flocke"
cp Info.plist "$APP/Contents/Info.plist"
# Symbol mit eigener Fassung für Hell und Dunkel, folgt so dem Symbolstil des Systems
xcrun actool "$PWD/Flocke.icon" --compile "$PWD/$APP/Contents/Resources" --app-icon Flocke --platform macosx \
  --minimum-deployment-target 14.0 --output-partial-info-plist "$PWD/.build/icon.plist" --output-format human-readable-text > .build/actool.txt 2>&1 || { cat .build/actool.txt; exit 1; }
codesign --force --options runtime --sign - "$APP"
codesign --verify --strict "$APP"
cd dist
ditto -c -k --norsrc --keepParent Flocke.app Flocke.zip
shasum -a 256 Flocke.zip > Flocke.zip.sha256
mkdir -p ../download
cp Flocke.zip Flocke.zip.sha256 ../download/
# Die entpackte App wieder entfernen, sonst findet macOS zwei Fassungen von Flocke
rm -rf Flocke.app
