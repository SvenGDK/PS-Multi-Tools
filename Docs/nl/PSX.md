<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# PSX DVR

De PSX (DESR) is de PS2 met een harddiskrecorder. PS Multi Tools installeert games en homebrew op de harde schijf ervan en wijzigt bestanden van het menu.

Je PSX moet niet-ondertekende programma's kunnen starten, bijvoorbeeld met een FreeMcBoot-geheugenkaart.

## Harde schijf verbinden

Er zijn twee manieren:

| Manier | Wat je nodig hebt |
| --- | --- |
| Via het netwerk | Een NBD-server op de PSX. Open PS2 Loader bevat er een. Op Windows is ook het NBD-stuurprogramma nodig. Dat installeer je op de pagina **Projecten**. Op Linux is `nbd-client` nodig. macOS heeft hier geen stuurprogramma voor |
| Rechtstreeks | De harde schijf van de PSX, met een SATA- of IDE-adapter op de computer aangesloten |

1. Open **PSX DVR > Projecten**.
2. Voer voor het netwerk het IP-adres van de PSX in en klik op **Verbinden**. Klik voor een harde schijf op **Schijven zoeken**.
3. Het systeem vraagt om administratorrechten, omdat programma's zonder die rechten geen schijven kunnen openen. Alleen een klein deel van PS Multi Tools krijgt deze rechten.
4. Kies de schijf. De vraag noemt het model en de grootte.

PS Multi Tools accepteert alleen schijven die door een PS2 of PSX zijn geformatteerd. Schijven met partities van een computer en de schijf van het actieve systeem worden nooit aangeboden. Vóór elke wijziging controleert het programma opnieuw of het nog dezelfde schijf is. Er is geen functie die een schijf formatteert.

Maak vóór de eerste wijziging een kopie van de harde schijf. Anders kun je de opnamen en games erop niet herstellen.

## Projecten

Een project is een map met een game of programma en de bijbehorende teksten en afbeeldingen voor het menu van de PSX.

1. Klik op **Nieuw project** en kies **PS2-game**, **PS1-game** of **Homebrew**.
2. Kies het disc-image of programma. PS2-games zijn ISO- of CUE-bestanden, PS1-games moeten VCD-bestanden zijn. Die maak je met de [POPS-converter](PS1.md#pops-converter).
3. **Gegevens laden** haalt titel, teksten en afbeeldingen op van psxdatacenter.com. Je kunt alles wijzigen.
4. Sla het project op en klik op **Voorbereiden**. Daarmee wordt het startprogramma verpakt en worden de bestanden voor het menu gemaakt.
5. Open **Project installeren**, maak verbinding met de schijf en klik op **Installeren**.

Geïnstalleerde projecten kun je op dezelfde pagina bijwerken en verwijderen. Een project dat maar gedeeltelijk is geïnstalleerd, is gemarkeerd.

### Bestanden die je zelf moet toevoegen

Deze bestanden zijn van andere ontwikkelaars en maken geen deel uit van de broncode. De pagina noemt een ontbrekend bestand en de map waar het in hoort.

| Bestand | Gebruikt voor |
| --- | --- |
| `KRYPTO.KHN` | Programma's verpakken voor de PSX |
| `EXECUTE.KELF` of `OPL-Launcher.elf` | PS2-games starten. De pagina biedt de download aan |
| `POPSTARTER.KELF`, `POPS.ELF`, `IOPRP252.IMG` | PS1-games starten |

## Schijfpartities

Toont alle partities, de geïnstalleerde games en de bestanden in de partities.

- Kopieer bestanden in beide richtingen, maak mappen, hernoem en verwijder.
- Maak, hernoem en verwijder partities. Partities van het systeem zijn beveiligd.
- **Game bewerken** stelt titel, compatibiliteitsmodi en overdrachtsmodus van een PS2-game in.
- **Openen als station** toont een partitie in de bestandsbeheerder. Op Windows is daarvoor [Dokan](https://github.com/dokan-dev/dokany/releases) nodig. Andere wijzigingen aan de schijf wachten totdat de partitie is gesloten.
- Het tabblad **Bestanden voor POPS en OPL** controleert of POPS en Open PS2 Loader alles hebben wat ze nodig hebben.

## Bestanden van het menu

Deze pagina's werken met een kopie van het menu. Kopieer eerst de map `xosd` of `_system` van de schijf met **Schijfpartities**, bewaar één ongewijzigde kopie en kopieer aan het einde de gewijzigde bestanden terug.

| Pagina | Functie |
| --- | --- |
| Menubestanden | Toont afbeeldingen, video's, geluiden, lettertypen en teksten en vervangt ze. **Terugzetten** haalt het origineel terug |
| Menuteksten | Bewerkt XML- en DIC-bestanden en vertaalt ze met een LibreTranslate-server. Voer het adres in van een server die je mag gebruiken |
| Kleuren van afbeeldingen | Vervangt één kleur of verschuift alle kleuren van een afbeelding |
