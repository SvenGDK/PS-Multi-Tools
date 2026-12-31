<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# PSP

## Bibliothek

Füge einen Ordner mit Disc-Images (`.iso`, `.cso`, `.zso`), entpackten Discs, Homebrew (`EBOOT.PBP`) oder Paketen hinzu. Die Bibliothek zeigt Icon, Hintergrund, Musik, Version und die benötigte Firmware.

Der große Button startet das Spiel mit einem Emulator. Beim ersten Mal wählst du das Programm, meistens PPSSPP. Auf der Seite **Emulatoren** kannst du es später ändern.

## Tools

### CSO-Konverter

Komprimiert Disc-Images und entpackt sie wieder.

| Option | Bedeutung |
| --- | --- |
| CSO | Funktioniert mit jeder Custom Firmware und jedem Emulator |
| ZSO | Lädt schneller, braucht eine neuere Custom Firmware oder PPSSPP |
| Komprimierungsstufe | 1 ist schnell, 9 ergibt die kleinste Datei |
| Blockgröße | 2 KB funktionieren überall. Größere Blöcke ergeben kleinere Dateien, aber nicht jedes Programm kann sie lesen |

Entpacken lassen sich CSO, ZSO und DAX.

### PBP packen und entpacken

- **PBP entpacken** speichert die Teile einer `EBOOT.PBP`: PARAM.SFO, Icon, Hintergrund, Sound und Programmdaten.
- **PBP erstellen** macht aus einzelnen Dateien eine PBP-Datei. Nur PARAM.SFO ist nötig, leere Felder werden ausgelassen.

### PBP- und ISO-Konverter

Packt ein Disc-Image in eine signierte `EBOOT.PBP` und holt das Image aus einer solchen Datei wieder heraus. Die Konvertierung verwendet das Programm IsoPbpConverter und funktioniert nur unter Windows.
