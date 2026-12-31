<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

<p align="center">
  <img src="../images/logo.svg" width="150" alt="PS Multi Tools">
</p>

# PS Multi Tools

Gestionnaire de backups et boîte à outils pour PS1, PS2, PSX (DESR), PS3, PS4, PS5, PSP et PS Vita. Il fonctionne sous Windows, Linux, macOS et FreeBSD, et comme application sur Android, iPhone et iPad.

- Affiche vos backups avec leurs jaquettes, leurs détails et leur musique
- Convertit, extrait, crée et modifie les fichiers de toutes ces consoles
- Se connecte à votre console : packages, payloads, FTP, captures d'écran, journaux, notifications, webMAN MOD
- Télécharge les homebrews, les payloads et les firmwares depuis leurs pages officielles
- Ne nécessite aucune installation de .NET, de codecs ou de programmes en ligne de commande
- Est disponible en 18 langues

Site web : [psmulti.tools](https://psmulti.tools)

![Page d'accueil](../images/home.png)

## Téléchargement

Téléchargez la dernière version depuis la [page des versions](https://github.com/SvenGDK/PS-Multi-Tools/releases).

| Système | Configuration requise |
| --- | --- |
| Windows | Windows 10 ou 11, 64 bits |
| Linux | PC 64 bits, distribution de 2019 ou plus récente |
| macOS | macOS 14 ou version ultérieure, Apple Silicon ou Intel |
| FreeBSD | FreeBSD 14 ou version ultérieure avec la couche de compatibilité Linux |
| Android | Téléphone, appareil pliable ou tablette sous Android 8 ou version ultérieure |
| iPhone et iPad | iOS 17, iPadOS 17 ou version ultérieure, un compte Apple et un ordinateur pour la première installation |

Extrayez l'archive et lancez `PSMultiTools`. Sous Linux et FreeBSD, exécutez d'abord le script de votre système dans le dossier `Installers`. Sous macOS, autorisez une fois le programme dans les Réglages Système. Sous Android, ouvrez le fichier `.apk` et autorisez l'installation. Tous les détails se trouvent dans [Installation](Installation.md).

L'application pour iPhone et iPad n'est pas disponible sur l'App Store et son fichier `.ipa` n'est pas signé. Vous devez l'installer par sideloading avec votre propre compte Apple. Depuis votre ordinateur, PS Multi Tools s'en charge pour vous : cliquez sur **Installer l'application** sur la page d'accueil. Sideloadly, AltStore et SideStore fonctionnent aussi. Avec un compte gratuit, vous renouvelez l'application tous les 7 jours. [Installation sur iPhone et iPad](Installation.md#iphone-et-ipad) décrit chaque étape.

Pour jouer à vos backups sur votre ordinateur, vous pouvez aussi télécharger l'archive avec les émulateurs pour votre système. Voir [Émulateurs](Installation.md#émulateurs).

La version 16 se met à jour elle-même vers la version 17 et conserve vos paramètres.

## Documentation

Les guides sont aussi disponibles dans votre langue :

[Deutsch](../de/README.md) · [English](https://github.com/SvenGDK/PS-Multi-Tools/blob/main/README.md) · [Español (España)](../es/README.md) · [Español (Latinoamérica)](../es-419/README.md) · [Français](../fr/README.md) · [Italiano](../it/README.md) · [Nederlands](../nl/README.md) · [Polski](../pl/README.md) · [Português (Brasil)](../pt-BR/README.md) · [Português (Portugal)](../pt-PT/README.md) · [Türkçe](../tr/README.md) · [Русский](../ru/README.md) · [العربية](../ar/README.md) · [فارسی](../fa/README.md) · [한국어](../ko/README.md) · [日本語](../ja/README.md) · [简体中文](../zh-Hans/README.md) · [繁體中文](../zh-Hant/README.md)

| Page | Contenu |
| --- | --- |
| [Installation](Installation.md) | Configuration requise, pilotes, mise à jour, suppression |
| [Premiers pas](First-steps.md) | Fenêtre, ouverture de fichiers, bibliothèques, tâches |
| [Connecter une console](Connect-a-console.md) | Services, ports et points à vérifier lorsque rien ne répond |
| [PS1](PS1.md), [PS2](PS2.md), [PSX](PSX.md), [PS3](PS3.md), [PS4](PS4.md), [PS5](PS5.md), [PSP](PSP.md), [PS Vita](PS-Vita.md) | Bibliothèque et outils de chaque console |
| [Outils pour toutes les consoles](Tools-for-all-consoles.md) | Packages, PARAM.SFO, FTP, recherche de consoles, captures d'écran, renommage, gravure |
| [Android](Android.md) | L'application pour téléphones, appareils pliables et tablettes |
| [iPhone et iPad](iOS.md) | L'application pour iPhone, iPhone Duo et iPad |
| [Téléchargements](Downloads.md) | Provenance des fichiers |
| [Paramètres](Settings.md) | Toutes les options |
| [Programmes externes](External-programs.md) | Programmes lancés par PS Multi Tools et fichiers que vous pouvez ajouter |
| [Dépannage](Troubleshooting.md) | Aide lorsque quelque chose ne fonctionne pas |
| [Nouveautés de la version 17](Changes-in-17.md) | Ce qui est nouveau et ce qui a disparu |
| [Traductions](Translations.md) | Langues et correction d'une traduction |
| [Compilation](Building.md) | Compiler et publier à partir du code source |

## Captures d'écran

| | |
| --- | --- |
| ![Bibliothèque PS5](../images/ps5-library.png) | ![Outils PS3](../images/ps3-tools.png) |
| ![Informations sur un package](../images/package-information.png) | ![Téléchargements](../images/downloads.png) |
| ![Application Android sur l'écran externe d'un appareil pliable](../images/android-phone.png) | ![Application Android sur l'écran interne d'un appareil pliable](../images/android-foldable.png) |
| ![Application sur un iPhone](../images/ios-phone.png) | ![Application sur l'écran interne de l'iPhone Duo](../images/ios-duo.png) |

## Crédits

<!-- credits -->
PS Multi Tools s'appuie sur le travail de nombreuses personnes. Merci à elles.

### Programmes inclus

| Programme | Auteur |
| --- | --- |
| [DirectPackageInstaller](https://github.com/marcussacana/DirectPackageInstaller), le programme pour la PS4 | marcussacana |
| [dokanctl](https://github.com/dokan-dev/dokany) | Projet Dokany |
| [fwpkg](https://github.com/UseAfterMe/fwtool) | fail0verflow, evilsperm |
| [hdl_dump](https://github.com/ps2homebrew/hdl-dump) | ps2homebrew |
| IsoPbpConverter | LMAN |
| make_fself pour PS5 | flatz, LightningMods |
| [pfsshell, pfsfuse](https://github.com/ps2homebrew/pfsshell) | ps2homebrew |
| [pkg-sender](https://github.com/Loopayeh/pkg-sender), le récepteur pour la PS5 | Loopayeh |
| [pkg2zip](https://github.com/lusid1/pkg2zip) | mmozeiko, lusid1 |
| [PPPwn](https://github.com/xfangfang/PPPwn_cpp) | TheOfficialFloW, xfangfang |
| [ps3mca-ps1](https://github.com/paolo-caroni/ps3mca-ps1) | paolo-caroni |
| ps3mca-tool | jimmikaelkael |
| [ps3netsrv](https://github.com/aldostools/webMAN-MOD) | Cobra team, aldostools |
| [pspdecrypt](https://github.com/John-K/pspdecrypt) | John-K |
| [psvpfsparser](https://github.com/motoharu-gosuto/psvpfstools) | motoharu-gosuto |
| [RCOMage](https://github.com/kakaroto/RCOMage) | ZiNgA BuRgA, kakaroto |
| [readself](https://github.com/daryl317/fail0verflow-PS3-tools) | fail0verflow |
| [SCEDoormat_NoME](https://github.com/ps2dev-mirror/SCEDoormat_NoME) | krHACKen |
| [wnbd-client](https://github.com/cloudbase/wnbd) | Cloudbase Solutions |

### Bibliothèques logicielles

| Bibliothèque logicielle | Auteur |
| --- | --- |
| [AndroidX, Jetpack Compose](https://developer.android.com/jetpack/androidx) | The Android Open Source Project |
| [Apache Commons Compress](https://commons.apache.org/proper/commons-compress/) | The Apache Software Foundation |
| [Avalonia, AvaloniaEdit](https://github.com/AvaloniaUI/Avalonia) | AvaloniaUI |
| [BCnEncoder.NET](https://github.com/Nominom/BCnEncoder.NET) | Nominom |
| [CommunityToolkit.Mvvm](https://github.com/CommunityToolkit/dotnet) | .NET Foundation |
| [DiscUtils](https://github.com/LTRData/DiscUtils) | LTRData |
| [FluentFTP](https://github.com/robinrodricks/FluentFTP) | Robin Rodricks |
| [HtmlAgilityPack](https://github.com/zzzprojects/html-agility-pack) | ZZZ Projects |
| [Kotlin](https://kotlinlang.org) | JetBrains |
| [LibAtrac9](https://github.com/Thealexbarney/LibAtrac9) | Alex Barney |
| [LibOrbisPkg](https://github.com/OpenOrbis/LibOrbisPkg) | maxton, OpenOrbis |
| [LibProsperoPKG](https://github.com/SvenGDK/LibProsperoPKG) | SvenGDK |
| [LibVLCSharp, VLC](https://code.videolan.org/videolan/LibVLCSharp) | VideoLAN |
| [Icônes Lucide](https://lucide.dev) | Contributeurs de Lucide |
| [Microsoft.Data.Sqlite](https://learn.microsoft.com/dotnet/standard/data/sqlite/) | Microsoft |
| [SharpCompress](https://github.com/adamhathcock/sharpcompress) | Adam Hathcock |
| [SkiaSharp](https://github.com/mono/SkiaSharp) | Microsoft |
| [XZ for Java](https://tukaani.org/xz/java.html) | Lasse Collin et contributeurs |

### Modèles des fonctions intégrées

Les versions précédentes utilisaient la plupart de ces programmes. Le travail de leurs auteurs et leur documentation ont rendu possibles les fonctions intégrées.

| Projet | Auteur | Fonction |
| --- | --- | --- |
| [android_sideloader](https://github.com/ryan-andrew/android_sideloader) | ryan-andrew | Application pour téléphone et tablette |
| [bchunk](https://github.com/extramaster/bchunk) | Heikki Hannikainen, extramaster | Convertisseur BIN/CUE |
| [binmerge](https://github.com/putnam/binmerge) | putnam | Convertisseur BIN/CUE |
| [cue2toc](https://github.com/Goatman13/Cue2toc) | Goatman13, NRGDEAD | Convertisseur BIN/CUE, packages PS Classics |
| [Patcheur ESR](https://www.psx-place.com/threads/esr-by-ffgriever.19136/) | ffgriever | Patcheur ESR |
| [etaHEN](https://github.com/etaHEN/etaHEN), [ezRemote DPI](https://github.com/cy33hc/ps5-ezremote-dpi) | LightningMods, cy33hc | Envoi de PKG |
| [iPASide](https://github.com/pwnapplehat/iPASide), [Impactor](https://github.com/claration/impactor), [SideStore](https://sidestore.io) | pwnapplehat, claration, SideStore | Application pour téléphone et tablette |
| [Outils ISO pour PS3](https://github.com/bucanero/ps3iso-utils) | bucanero | Outils ISO PS3 |
| [jxrlib](https://github.com/4creators/jxrlib) | Microsoft | Captures d'écran HDR de la PS5 |
| [Utilitaires PS3 de KaKaRoTo et cfwprophet](https://github.com/omgneeq/ps3utils) | KaKaRoTo, cfwprpht | Réparation de TAR, extracteur de firmware PS3, outils CoreOS |
| [maxcso, mCiso](https://github.com/unknownbrackets/maxcso) | unknownbrackets, sindastra | Convertisseur CSO |
| [pkg_merge](https://github.com/aldo-o/pkg-merge) | aldo-o, Tustin | Fusionner des packages divisés |
| [ps3dec](https://github.com/Redrrx/ps3dec) | Redrrx | Outils ISO PS3 |
| ps3mca-tool | jimmikaelkael | Système de fichiers des cartes mémoire PS2 |
| [PSN_get_pkg_info](https://github.com/windsurfer1122/PSN_get_pkg_info) | windsurfer1122 | Infos sur le package |
| [PS4 PUP unpacker](https://github.com/Zer0xFF/ps4-pup-unpacker) | Zer0xFF | Extracteur de PUP |
| [PS4_Tools](https://github.com/xXxTheDarkprogramerxXx/PS4_Tools) | xXxTheDarkprogramerxXx | Infos sur le package, trophées |
| [ps5upload](https://github.com/phantomptr/ps5upload) | phantomptr | Captures d'écran et vidéos |
| [Remote Package Installer](https://github.com/flatz/ps4_remote_pkg_installer) | flatz | Envoi de PKG |
| [Rom Patcher JS](https://github.com/marcrobledo/RomPatcher.js) | marcrobledo | Patcheur de bibliothèques |
| [sfo](https://github.com/hippie68/sfo) | hippie68 | Éditeur PARAM.SFO |
| [Simply Vita RCO Extractor](https://github.com/cfwprpht/Simply_Vita_RCO_Extractor) | cfwprpht | Fichiers de ressources (RCO) |

Les jaquettes des jeux PS1, PS2 et PS Vita se trouvent dans le dépôt [PSMT-Covers](https://github.com/SvenGDK/PSMT-Covers). Les données des jeux PS1 et PS2 proviennent de [psxdatacenter.com](https://psxdatacenter.com). Les icônes et les noms des consoles appartiennent à Sony Interactive Entertainment. Ce projet n'a aucun lien avec Sony.
<!-- end of credits -->

## Restrictions concernant la collecte de données, l'entraînement et le clonage par l'IA

Ce dépôt contient du code source personnalisé et spécifique lié à PlayStation, issu de plus de dix ans de travail. Tous les droits relatifs à une utilisation par l'intelligence artificielle sont strictement réservés par le ou les responsables du dépôt.

- **Pas d'entraînement non autorisé :** Les tiers ne sont PAS autorisés à utiliser ce logiciel comme données d'entraînement pour des modèles d'apprentissage automatique, de grands modèles de langage (LLM) ou des outils de synthèse automatique de code. Ce droit est exclusivement réservé au ou aux responsables officiels du dépôt.
- **Pas de clonage non autorisé par des agents :** Il est strictement interdit aux agents d'IA tiers, aux programmes de collecte automatisée et aux bots autonomes de génération de code d'extraire le contenu de ce dépôt, de l'indexer ou de le cloner. La collecte et le clonage automatisés sont réservés aux outils expressément autorisés ou exploités par le ou les responsables du dépôt.
- **Application et conformité à l'AGPLv3 :** Tout outil d'IA ou service LLM commercial tiers dont il s'avère qu'il fournit, génère ou suggère des extraits de code dérivés de ce dépôt ou issus d'un entraînement sur celui-ci sera considéré comme violant la clause de l'AGPLv3 relative aux œuvres dérivées. Tout manquement sera traité comme une distribution sans licence d'un logiciel AGPLv3 modifié.

## Historique

- Fin 2010 : débuts sous le nom « PS3 Multi Tools », sans code source public et uniquement pour la PS3
- 2011 à 2013 : prise en charge de la PS2 et de la PSP
- 2013 à 2015 : prise en charge de la PS Vita
- Fin 2016 : arrêt du développement
- Début 2023 : nouveau départ avec la prise en charge de la PS4 et de la PS5. La version 13 a été la première publiée avec son code source
- Fin 2025 à début 2026 : passage à C# et Avalonia, premières versions pour macOS, Linux et FreeBSD
- Version 17 : nouvelle interface utilisateur, la plupart des programmes externes remplacés par du code intégré
- Version 17.1 : applications pour Android, iPhone et iPad

Les versions antérieures à la 15 contiennent des liens qui ne fonctionnent plus et ne doivent plus être utilisées.

## Licence

PS Multi Tools est un logiciel libre sous licence [GNU Affero General Public License 3.0](../../LICENSE).
PlayStation et les noms des consoles sont des marques de Sony Interactive Entertainment. Ce projet n'est pas lié à Sony.
Utilisez-le uniquement avec des logiciels que vous possédez.
