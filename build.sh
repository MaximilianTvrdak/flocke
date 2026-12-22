#!/bin/bash
# Baut Flocke.app (Release) nach build/Flocke.app
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP=build/Flocke.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Flocke "$APP/Contents/MacOS/Flocke"
cp Info.plist "$APP/Contents/Info.plist"
# Symbol mit eigener Fassung für Hell und Dunkel, folgt so dem Symbolstil des Systems
xcrun actool "$PWD/Flocke.icon" --compile "$PWD/$APP/Contents/Resources" --app-icon Flocke --platform macosx \
  --minimum-deployment-target 14.0 --output-partial-info-plist "$PWD/.build/icon.plist" --output-format human-readable-text > .build/actool.txt 2>&1 || { cat .build/actool.txt; exit 1; }
# Feste Signatur, damit die Bedienungshilfen-Freigabe nach jedem Neubau erhalten bleibt
IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/{print $2; exit}')
codesign --force --sign "${IDENTITY:--}" "$APP" >/dev/null
echo "$PWD/$APP"
