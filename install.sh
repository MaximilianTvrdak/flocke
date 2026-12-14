#!/bin/bash
# Lädt Flocke, prüft die Prüfsumme, installiert nach "Programme" und startet die App.
set -euo pipefail
BASE="${FLOCKE_BASE:-https://raw.githubusercontent.com/MaximilianTvrdak/flocke/main/download}"
DEST="${FLOCKE_DEST:-/Applications}"

if [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 14 ]; then
  echo "Flocke braucht macOS 14 oder neuer." >&2; exit 1
fi
if [ ! -w "$DEST" ]; then DEST="$HOME/Applications"; mkdir -p "$DEST"; fi

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP:?}"' EXIT
cd "$TMP"
echo "Lade Flocke …"
curl -fsSL "$BASE/Flocke.zip" -o Flocke.zip
curl -fsSL "$BASE/Flocke.zip.sha256" -o Flocke.zip.sha256
shasum -a 256 -c Flocke.zip.sha256 >/dev/null || { echo "Prüfsumme stimmt nicht, Abbruch." >&2; exit 1; }
ditto -x -k Flocke.zip neu
codesign --verify --strict neu/Flocke.app

if [ -z "${FLOCKE_NO_OPEN:-}" ]; then pkill -x Flocke 2>/dev/null && sleep 1 || true; fi
if [ -d "$DEST/Flocke.app" ]; then mv "$DEST/Flocke.app" "$TMP/alt.app"; fi
mv neu/Flocke.app "$DEST/Flocke.app"
echo "Fertig: $DEST/Flocke.app – Einstellungen öffnest du mit ⌃⌥⌘S."
if [ -z "${FLOCKE_NO_OPEN:-}" ]; then open "$DEST/Flocke.app"; fi
