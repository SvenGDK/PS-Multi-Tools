<!-- This guide comes from Translations/Guides/nl.po. Change its texts there, see Docs/Translations.md. -->

# Problemen oplossen

## Het programma start niet

| Systeem | Wat te doen |
| --- | --- |
| Windows | Pak eerst het volledige archief uit. Start het programma niet vanuit het archief. |
| Linux | Voer het installatiescript voor je distributie uit, zie [Installatie](Installation.md). Start het programma in een terminal om de melding te zien. `Couldn't find a valid ICU package` betekent dat het pakket `libicu` ontbreekt. |
| macOS | “PSMultiTools.app niet geopend”: klik op **Gereed** en daarna op **Open toch** onder **Systeeminstellingen > Privacy en beveiliging**. “PSMultiTools.app is beschadigd” verschijnt als er vóór de eerste start bestanden aan het programma zijn toegevoegd. Verwijder dan de downloadmarkering met `xattr -dr com.apple.quarantine /Applications/PSMultiTools.app`. |
| FreeBSD | Controleer met `kldstat` of de module `linux64.ko` is geladen. `service linux start` laadt die. |
| Android | De app heeft Android 8 of nieuwer nodig. “App die niet is geïnstalleerd als pakket conflicteert met een bestaand pakket” betekent dat er op het apparaat een versie met een andere handtekening staat, bijvoorbeeld je eigen build. Verwijder die versie eerst. |
| iPhone en iPad | “Niet-vertrouwde ontwikkelaar”: vertrouw je Apple Account onder **Instellingen > Algemeen > VPN- en apparaatbeheer**. “Ontwikkelaarsmodus vereist”: schakel de modus in onder **Instellingen > Privacy en beveiliging**. “Verificatie van app onmogelijk”: verbind het apparaat met internet en probeer het opnieuw. “PS Multi Tools is niet meer beschikbaar”: de 7 dagen van je handtekening zijn voorbij, [vernieuw de app](Installation.md#app-vernieuwen-of-bijwerken). |

## De app kan niet op een iPhone of iPad worden geïnstalleerd

| Probleem | Wat te doen |
| --- | --- |
| De computer vindt het apparaat niet | Ontgrendel het apparaat en tik op **Vertrouw**. Probeer een andere kabel. Op Windows heeft PS Multi Tools de app Apple apparaten (Apple Devices) uit de Microsoft Store nodig. Open die app één keer. Sideloadly heeft in plaats daarvan iTunes en iCloud van de webpagina van Apple nodig. |
| “This device has reached the maximum number of installed apps using a free developer profile” | Met een gratis Apple Account mogen er drie gesideloade apps op een apparaat staan. Verwijder een van de andere. |
| “Your maximum App ID limit has been reached” | Met een gratis Apple Account kun je in 7 dagen tien verschillende apps ondertekenen. Wacht een paar dagen of gebruik een ander Apple Account. |
| “Could not find AltServer” | Start AltServer op de computer. Het apparaat moet in hetzelfde wifinetwerk zitten of met een kabel zijn aangesloten. |
| Inloggen met je Apple Account mislukt | Controleer het wachtwoord op [account.apple.com](https://account.apple.com). Werk daarna PS Multi Tools of het andere programma bij. Apple wijzigt de manier van inloggen van tijd tot tijd. |
| “Apple heeft dit account vergrendeld” | Ontgrendel het op [iforgot.apple.com](https://iforgot.apple.com) of gebruik een ander account. Apple vergrendelt accounts bijvoorbeeld na verkeerde wachtwoorden of als je lang niet hebt ingelogd. |
| “Geen van de servers die deze computer bij Apple identificeren, is op dit moment beschikbaar” | Deze servers worden door vrijwilligers beheerd. Probeer het later opnieuw of gebruik een ander programma. |
| Je account heeft te veel certificaten | PS Multi Tools toont de certificaten van je account. Kies een oud certificaat dat mag worden vervangen. Apps die ermee zijn geïnstalleerd, werken dan niet meer totdat je ze opnieuw installeert. |

[Installatie](Installation.md#iphone-en-ipad) beschrijft elke stap.

## De app kan niet via een kabel op een Android-apparaat worden geïnstalleerd

| Probleem | Wat te doen |
| --- | --- |
| De computer vindt het apparaat niet | Schakel in de ontwikkelaarsopties **USB-foutopsporing** in en gebruik een kabel die ook gegevens overdraagt. Sommige fabrikanten bieden op hun website een stuurprogramma voor Windows aan. |
| “Sta USB-foutopsporing toe op het apparaat” | Ontgrendel het apparaat en bevestig de vraag. Verschijnt de vraag niet, koppel de kabel dan los en sluit hem opnieuw aan. |
| “Je gebruiker heeft geen rechten voor dit apparaat” op Linux | Installeer het pakket met de udev-regels, bijvoorbeeld `android-sdk-platform-tools-common` op Debian en Ubuntu of `android-udev` op Arch. Sluit het apparaat daarna opnieuw aan. |
| “Het apparaat heeft de installatie niet toegestaan” | Bevestig de vraag op het apparaat. Schakel op apparaten van Xiaomi in de ontwikkelaarsopties **Installeren via USB** in. |

## Een tool meldt dat een programma of bestand ontbreekt

De melding noemt het bestand en de map. Kopieer het bestand daarheen, of download de volledige release. Die bevat meer bestanden dan een update.
Sommige programma's zijn van Sony en maken geen deel uit van PS Multi Tools. Zie [Externe programma's](External-programs.md).

Een virusscanner kan sommige van de programma's verwijderen, omdat ze uitvoerbare bestanden of schijven wijzigen. Zet het bestand terug en voeg een uitzondering toe voor de map van PS Multi Tools.

## Geen geluid of video op Linux en FreeBSD

Installeer VLC op Linux, zie [Installatie](Installation.md). PS Multi Tools gebruikt de bibliotheken daarvan. Zonder die bibliotheken worden geluiden afgespeeld met `mpv`, `ffplay` of `cvlc`, als een daarvan is geïnstalleerd.
Installeer `ffmpeg` of `mpv` op FreeBSD. Video's kunnen daar niet in het programma worden afgespeeld.

## macOS meldt dat een programma Rosetta nodig heeft

Wine en sommige emulators zijn gemaakt voor Intel-processors. Voer één keer `softwareupdate --install-rosetta` in de Terminal in.

## macOS start het programma vanuit een tijdelijke map

Dit gebeurt totdat je `PSMultiTools.app` met de Finder hebt verplaatst. Stop het programma, verplaats het naar de map `Applications` en start het daar. Anders werken updates en bestanden in `Tools` niet.

## Pagina's in het programma blijven leeg

Deze pagina's hebben de webweergave van het systeem nodig: WebView2 op Windows (onderdeel van Windows 11, voor Windows 10 van [Microsoft](https://developer.microsoft.com/microsoft-edge/webview2/)), WebKitGTK op Linux. Zonder die webweergave, en altijd op FreeBSD, toont de pagina een knop die je browser opent.

## Een download mislukt

- “Het bestand is niet meer beschikbaar op de server”: het project heeft het bestand verwijderd. Open de projectpagina met de pijlknop.
- “Deze build heeft geen adres voor de downloadserver”: voer een adres in onder **Instellingen > Downloads**, of gebruik de officiële release.
- “De checksum van het gedownloade bestand klopt niet”: de overdracht is beschadigd geraakt. Start de download opnieuw.

## Probleem melden

1. Open **Over > Logbestanden**. Het nieuwste bestand heeft de datum van vandaag. In de app voor Android kun je het opslaan of delen, in de app voor iPhone en iPad kun je het delen.
2. Open **Over > Probleem melden** en beschrijf de stappen, je systeem en de versie.
3. Voeg het logbestand toe. Het bevat paden van je bestanden. Verwijder dus wat je niet wilt delen.
