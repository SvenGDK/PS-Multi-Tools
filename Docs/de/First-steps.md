<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# Erste Schritte

## Das Fenster

- **Seitenleiste**: Start, Aktivität, ein Eintrag pro Konsole, Einstellungen und Info.
- **Konsolenseite**: Jede Konsole hat dieselben Tabs.
  - **Bibliothek** listet deine Backups auf. Bei der PSX gibt es stattdessen **Projekte**.
  - **Tools** listet alle Tools für diese Konsole auf, nach Zweck sortiert.
  - **Downloads** listet Homebrew, Payloads, Firmware und mehr auf.
  - **Konsole** enthält die Adresse der Konsole und die Tools, die sich mit ihr verbinden.
  - **Anleitungen** enthält Links zu Exploits, Webhosts und DNS-Servern.
- **Zurück**: der Button oben links in einem Tool oder Alt+Pfeil links. Ein Tool behält seine Werte, bis du das Programm schließt.

Diese Seite beschreibt das Programm für Computer. Die Apps haben eigene Seiten: [Android](Android.md), [iPhone und iPad](iOS.md).

## Datei öffnen

Ziehe eine Datei oder einen Ordner an eine beliebige Stelle im Fenster. Du kannst sie auch auf der Seite „Start“ auswählen. Das Programm erkennt sie an ihrem Inhalt und öffnet das passende Tool. Wenn mehrere Tools passen, wählst du eins aus.

| Datei | Öffnet |
| --- | --- |
| PKG | Paketinfo, Entpacken, Zusammenfügen |
| ISO, BIN/CUE, CSO | Disc-Image-Tools |
| PARAM.SFO | PARAM.SFO-Editor |
| param.json, manifest.json | PS5-Editoren |
| PBP | PBP-Tools |
| RCO | Ressourcendateien (RCO) |
| ELF, BIN, JAR, JS | Payloads senden |
| PUP | Firmware entpacken |
| BPS | Bibliotheken patchen |
| Ordner eines Spiels | Die Tools für diese Konsole |

Du kannst eine Datei auch auf das Programmsymbol ziehen oder das Programm mit einem Pfad als Argument starten.

## Suche

Strg+K, unter macOS Cmd+K, öffnet die Suche. Sie findet Tools, Downloads und Konsolen über ihren Namen, zum Beispiel „webman“, „iso“ oder „kstuff“. Mit den Pfeiltasten wählst du aus, die Eingabetaste öffnet, Esc schließt.

## Bibliotheken

1. Öffne eine Konsole und klicke auf **Ordner hinzufügen**. Das Programm durchsucht alle Unterordner und merkt sich den Ordner für den nächsten Start.
2. Wähle einen Eintrag aus, um seine Details zu sehen. Der große Button ist die häufigste Aktion, die anderen findest du unter **Weitere Aktionen** und im Kontextmenü.
3. Die Filter-Buttons zeigen Spiele, Updates und andere Gruppen. Das Feld oben rechts filtert nach Titel oder ID.
4. Der Button neben „Ordner hinzufügen“ listet die Ordner der Bibliothek auf. Dort kannst du sie neu einlesen oder entfernen, alle Cover als Bilder speichern oder die Liste als Tabelle speichern.

In deinen Ordnern ändert sich nichts, bis du eine Aktion wählst, die das ankündigt. Wenn du einen Ordner aus der Bibliothek entfernst, werden keine Dateien gelöscht.

webMAN MOD zeigt auf der PS3 Cover an, die neben einem Backup liegen und denselben Namen haben, zum Beispiel `Game.iso` und `Game.jpg`. „Cover speichern“ erstellt sie.

## Aufgaben

Jedes Tool zeigt auf seiner Seite den Fortschritt, ein Log und einen Button zum Abbrechen. **Aktivität** listet alle Aufgaben und Downloads der Sitzung auf. Du kannst eine Seite verlassen, während ihre Aufgabe läuft. Eine Meldung sagt dir, wenn sie fertig ist.

Eine Datei erhält ihren endgültigen Namen erst, wenn sie vollständig ist. Abgebrochene Aufgaben lassen keine unfertigen Dateien zurück.

## Tastenkürzel

| Windows, Linux, FreeBSD | macOS | Aktion |
| --- | --- | --- |
| Strg+K | Cmd+K | Suche |
| Alt+Pfeil links | Cmd+[ | Zurück |
| Strg+Eingabe | Cmd+Eingabe | Tool starten |
| Strg+S | Cmd+S | Speichern, in den Editoren |
| Entf | Cmd+Rücktaste | Ausgewählte Dateien auf der Konsole oder Memory Card löschen |
| | Cmd+, | Einstellungen |
| Esc | Esc | Dialog oder Suche schließen |
