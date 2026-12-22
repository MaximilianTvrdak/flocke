# Flocke ❄️

Schnee für deinen Mac. Er fällt über den Bildschirm, bleibt auf Fenstern liegen und lässt sich mit der Maus wegwischen. Dazu gibt es eine Lichterkette.

[English version below](#english)

![Einstellungen von Flocke in Hell und Dunkel](docs/einstellungen.png)

- Schnee in fünf Stufen von „Aus“ bis „Sturm“, als weiche Flocken, Pixel oder Blöcke. Tempo, Wind, Größe und Sturmböen stellst du selbst ein.
- Schnee sammelt sich auf Fenstern, fährt beim Verschieben mit und fällt ab, wenn du das Fenster schüttelst.
- Lichterkette oben oder rundherum: fünf Birnenformen, fünf Muster, fünf Farbreihen.
- Klicks gehen durch den Schnee hindurch, du arbeitest normal weiter.
- Läuft auf allen angeschlossenen Bildschirmen und spart im Akkubetrieb Strom.
- Einstellungen und Symbol passen sich an Hell und Dunkel an.

**Voraussetzung:** macOS 14 oder neuer. Die App enthält Fassungen für Apple Silicon und Intel. Getestet ist sie bisher nur auf Apple Silicon mit macOS 27. Läuft etwas auf deinem Mac nicht, [schreib es bitte hier](https://github.com/MaximilianTvrdak/flocke/issues).

## Installieren

Terminal öffnen, diese Zeile einfügen und Enter drücken:

```bash
curl -fsSL https://raw.githubusercontent.com/MaximilianTvrdak/flocke/main/install.sh | bash
```

Das [Skript](install.sh) lädt die App, vergleicht die Prüfsumme, legt sie in „Programme“ und startet sie. Du brauchst kein Konto und kein Passwort.

### Ohne Terminal

1. [Flocke.zip herunterladen](https://github.com/MaximilianTvrdak/flocke/releases/latest/download/Flocke.zip), entpacken und in „Programme“ ziehen.
2. Flocke öffnen. macOS blockiert den ersten Start, weil die App nicht von Apple notarisiert ist.
3. Systemeinstellungen → Datenschutz & Sicherheit → ganz unten „Dennoch öffnen“.

## Bedienen

**⌃⌥⌘S** öffnet und schließt die Einstellungen. Dort stellst du alles ein und kannst Flocke beenden. „Ruhe“, „Normal“ und „Sturm“ setzen Stärke, Wind und Tempo auf einmal.

Ist das Tastenkürzel bei dir schon belegt, öffne Flocke einfach noch einmal aus „Programme“ oder über Spotlight. Auch dann erscheinen die Einstellungen.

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

Mit Xcode 26 oder neuer:

```bash
./build.sh
```

Die App liegt danach in `build/Flocke.app`. `./release.sh` baut die Version zum Weitergeben für beide Prozessorarten.

## Lizenz

[MIT](LICENSE): Du darfst Flocke kostenlos benutzen, verändern und weitergeben, auch in eigenen Projekten. Der Urheberhinweis und der Lizenztext müssen dabei bleiben. Eine Garantie gibt es nicht.

## English

Flocke lets it snow on your Mac. Snow falls across the screen, settles on your windows and can be brushed away with the mouse. There is also a string of lights. Clicks pass through, so you can keep working.

Requires macOS 14 or later. The app includes builds for Apple Silicon and Intel; so far it has only been tested on Apple Silicon with macOS 27. The interface is in German.

Install from Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/MaximilianTvrdak/flocke/main/install.sh | bash
```

Or [download Flocke.zip](https://github.com/MaximilianTvrdak/flocke/releases/latest/download/Flocke.zip), unzip it, move it to Applications and open it. The app is not notarized by Apple, so macOS blocks the first launch. Allow it under System Settings → Privacy & Security → “Open Anyway”.

**⌃⌥⌘S** opens the settings, and so does opening Flocke again. Quit with “Flocke beenden”.

Flocke works without any permissions and makes no network connections. Accessibility access is optional: it lets snow settle on large text fields and distant flakes pass behind text. For that, Flocke reads the position of text fields, text and images, not their content.

Free and open source under the [MIT License](LICENSE): use it, change it and share it, as long as you keep the copyright and license notice.
