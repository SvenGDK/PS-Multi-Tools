<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# PS Vita

## Bibliotheek

Voeg een map met appmappen (bijvoorbeeld `PCSB00360`) of pakketten toe. Covers komen uit de repository met covers, achtergrond en muziek komen uit de back-up.

De grote knop speelt de game met de emulator Vita3K. Op de pagina **Emulators** kies je een ander programma.

## Tools

### PS Vita-pakketten uitpakken

Pakt een pakket uit met het programma pkg2zip. Een Vita-game is alleen bruikbaar met de bijbehorende zRIF-sleutel. Die voer je zelf in, want PS Multi Tools zoekt geen sleutels op. Pakketten met PSP-games, PS1-games en thema's hebben geen sleutel nodig.

### PFS-inhoud ontsleutelen

Ontsleutelt de beveiligde bestanden van een gamemap met het programma psvpfsparser. De map moet `sce_pfs` bevatten. Voer de zRIF-sleutel van de game in, ook voor dumps die met NoNpDrm zijn gemaakt. Alleen mappen met een eigen sleutelbestand (`sealedkey`) werken zonder.

psvpfsparser vraagt bij de dienst `cma.henkaku.xyz` een sleutel op die van de bestanden afhangt. Deze dienst wordt door anderen beheerd en kan offline zijn. Het programma werkt op Windows en Linux.

### Resourcebestanden (RCO)

Toont de afbeeldingen, geluiden en teksten van RCO-bestanden en slaat ze op, zie [PS5](PS5.md#resourcebestanden-rco).
