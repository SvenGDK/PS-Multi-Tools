<!-- This guide comes from Translations/Guides/de.po. Change its texts there, see Docs/Translations.md. -->

# PS Vita

## Bibliothek

Füge einen Ordner mit App-Ordnern (zum Beispiel `PCSB00360`) oder Paketen hinzu. Die Cover kommen aus dem Cover-Repository, Hintergrund und Musik aus dem Backup.

Der große Button startet das Spiel mit dem Emulator Vita3K. Auf der Seite **Emulatoren** kannst du das Programm ändern.

## Tools

### PS-Vita-Pakete entpacken

Entpackt ein Paket mit dem Programm pkg2zip. Ein Vita-Spiel ist nur mit seinem zRIF-Schlüssel spielbar. Du gibst ihn selbst ein, PS Multi Tools sucht keine Schlüssel. Pakete mit PSP-Spielen, PS1-Spielen und Designs brauchen keinen Schlüssel.

### PFS-Inhalte entschlüsseln

Entschlüsselt die geschützten Dateien eines Spielordners mit dem Programm psvpfsparser. Der Ordner muss `sce_pfs` enthalten. Gib den zRIF-Schlüssel des Spiels ein, auch bei Dumps, die mit NoNpDrm erstellt wurden. Nur Ordner mit einer eigenen Schlüsseldatei (`sealedkey`) funktionieren ohne ihn.

psvpfsparser fragt beim Dienst `cma.henkaku.xyz` nach einem Schlüssel, der von den Dateien abhängt. Der Dienst gehört anderen Leuten und kann offline sein. Das Programm läuft unter Windows und Linux.

### Ressourcendateien (RCO)

Zeigt und speichert die Bilder, Sounds und Texte von RCO-Dateien, siehe [PS5](PS5.md#ressourcendateien-rco).
