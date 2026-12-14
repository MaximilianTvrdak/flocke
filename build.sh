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
# Feste Signatur, damit die Bedienungshilfen-Freigabe nach jedem Neubau erhalten bleibt
IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/{print $2; exit}')
codesign --force --sign "${IDENTITY:--}" "$APP" >/dev/null
echo "$PWD/$APP"
