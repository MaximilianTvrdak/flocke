# Flocke ❄️

Schnee für deinen Mac. Er fällt über den Bildschirm, bleibt auf Fenstern liegen und lässt sich mit der Maus wegwischen. Dazu gibt es eine Lichterkette.

Läuft ab macOS 14 auf Apple-Silicon- und Intel-Macs.

## Installieren

Terminal öffnen, diese Zeile einfügen und Enter drücken:

```bash
curl -fsSL https://raw.githubusercontent.com/MaximilianTvrdak/flocke/main/install.sh | bash
```

Das [Skript](install.sh) lädt die App, vergleicht die Prüfsumme, legt sie in „Programme“ und startet sie. Du brauchst kein Konto und kein Passwort.

### Ohne Terminal

1. [Flocke.zip herunterladen](https://github.com/MaximilianTvrdak/flocke/raw/main/download/Flocke.zip), entpacken und in „Programme“ ziehen.
2. Flocke öffnen. macOS blockiert den ersten Start, weil die App nicht von Apple notarisiert ist.
3. Systemeinstellungen → Datenschutz & Sicherheit → ganz unten „Dennoch öffnen“.

## Bedienen

**⌃⌥⌘S** öffnet und schließt die Einstellungen. Dort stellst du Stärke, Stil (Modern, Pixel, Blöcke), Wind, Schneehaufen und Lichterkette ein und kannst Flocke beenden.

In der Menüleiste ist standardmäßig kein Symbol. Du kannst es unter „Allgemein“ einschalten.

## Freigaben

Flocke läuft ohne jede Freigabe. Eine ist freiwillig: Mit **Bedienungshilfen** (Einstellungen → Allgemein → „Freigeben …“) bleibt Schnee auch auf großen Eingabefeldern liegen, und ferne Flocken fliegen hinter Text vorbei. Dafür liest Flocke die Position von Textfeldern, Texten und Bildern in den Fenstern aus, nicht deren Inhalt. Die App baut keine Internetverbindung auf.

Nach einem Update musst du diese Freigabe eventuell neu erteilen.

## Logdatei

Flocke schreibt in `~/Library/Logs/Flocke.log`, wann die App gestartet wurde und ob die Bedienungshilfen freigegeben sind. Die Datei bleibt auf deinem Mac.

## Entfernen

In den Einstellungen „Flocke beenden“ wählen und die App aus „Programme“ löschen.

Übrig bleiben die Logdatei `~/Library/Logs/Flocke.log` und die Einstellungen in `~/Library/Preferences/de.maxi.flocke.plist`. Beide kannst du ebenfalls löschen.

## Selbst bauen

Mit Xcode 16 oder neuer:

```bash
./build.sh
```

Die App liegt danach in `build/Flocke.app`. `./release.sh` baut die Version zum Weitergeben für beide Prozessorarten.
