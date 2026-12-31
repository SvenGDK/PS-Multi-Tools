<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# PS2

## Bibliothek

Füge einen Ordner mit Disc-Images hinzu: ISO, CSO, ZSO oder BIN mit CUE. Die Titel ergeben sich aus der Titel-ID auf der Disc, Cover und Spieldaten kommen von psxdatacenter.com.

- Der große Button startet das Spiel mit PCSX2.
- **An PS4 oder PS5 senden** öffnet „Payloads senden“ mit dem Spiel. Die Konsole startet es mit mast1c0re und dessen Network Game Loader, siehe [PS5](PS5.md#payloads-senden).
- **PSX-Projekt erstellen** bereitet das Spiel für die Festplatte der PSX DVR vor.
- Unter **Weitere Aktionen** kannst du das Spiel komprimieren, konvertieren und kopieren.

## Tools

### ESR-Patcher

ESR startet gebrannte Spiele auf einer PS2 ohne Modchip. Durch den Patch liest die Konsole die Disc als Video-DVD.

1. Wähle die ISO eines DVD-Spiels. CD-Spiele funktionieren nicht mit ESR.
2. Schalte **Original behalten und eine Kopie ändern** ein, wenn die Datei selbst unverändert bleiben soll. Klicke dann auf **Patch hinzufügen**.
3. Brenne das Image auf eine DVD-R und starte sie mit ESR auf der PS2.

**Patch entfernen** stellt das Image exakt wieder her.

### KELF-Wrapper

Packt ein PS2-Programm (`.elf`) in den Container, den die Festplatte der PS2 und das Menü der PSX starten. Wähle die Konsole, für die du die Datei brauchst. PSX und PS2 suchen nach dem Namen `EXECUTE.KELF`.

### PAK-Archive und STAR-Pakete

Beide Seiten funktionieren gleich. **Archiv öffnen** listet die Dateien auf und entpackt eine, mehrere oder alle. **Archiv erstellen** legt ein neues an:

- Ein PAK-Archiv braucht ein Manifest, eine Textdatei mit einer Zeile pro Datei. **Manifest speichern** schreibt es für ein vorhandenes Archiv.
- Ein STAR-Paket braucht `metadata.xml` und `install.txt` im gewählten Ordner.

### Cheat-Konverter

Konvertiert PNACH-Cheats von PCSX2 in die RAW-Codes von Open PS2 Loader und zurück. Füge den Text ein oder öffne eine Datei, das Ergebnis erscheint sofort.

**Namen aus dem Spiel lesen** liest die ID und die Prüfsumme aus einem Disc-Image. PCSX2 und Open PS2 Loader finden eine Cheat-Datei über diesen Namen.

### Memory Cards

Liest und beschreibt PS2-Memory-Cards. Es gibt zwei Arten:

| Karte | So funktioniert es |
| --- | --- |
| Image-Dateien von PCSX2 (`.ps2`), PS3 (`.vm2`) und Open PS2 Loader (`.bin`) | Öffne sie oder erstelle mit **Neues Image** eine leere Karte |
| Echte Karten | Dafür brauchst du den Memory-Card-Adapter der PS3 (CECHZM1) und eine originale PS2-Karte mit 8 MB |

Auf einer geöffneten Karte kannst du Dateien und Ordner hinzufügen, entpacken und löschen, Ordner erstellen und die Karte formatieren. **Karte > Karte als Image speichern** erstellt eine Sicherung einer echten Karte. Mache das, bevor du eine Karte änderst.

**FreeMcBoot 1.94 installieren** kopiert FreeMcBoot auf die Karte. Das dauert 4 bis 5 Minuten. Trenne den Adapter in dieser Zeit nicht.

Unter Windows braucht der Adapter einen Treiber. Die Seite bietet ihn an, wenn er fehlt. Linux braucht eine Regel, die den Zugriff auf den Adapter erlaubt. Die Seite zeigt die Zeile zum Kopieren.

Eine PS1-Karte im Adapter lässt sich als Image speichern. PS1-Karten lassen sich nicht beschreiben.

### Weitere Tools

- **BIN/CUE-Konverter** und **POPS-Konverter**: siehe [PS1](PS1.md#tools).
- **CSO-Konverter**: siehe [PSP](PSP.md#cso-konverter). Open PS2 Loader liest ZSO-Dateien, aber keine CSO-Dateien.
- **Discs brennen**: siehe [Tools für alle Konsolen](Tools-for-all-consoles.md#discs-brennen).
