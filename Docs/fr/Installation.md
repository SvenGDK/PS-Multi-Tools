<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# Installation

PS Multi Tools fonctionne sous Windows, Linux, macOS et FreeBSD, et comme application sur Android, iPhone et iPad. Le runtime .NET fait partie du programme, vous n'avez donc pas besoin de l'installer.

| Système | Configuration requise |
| --- | --- |
| Windows | Windows 10 ou 11, 64 bits |
| Linux | PC 64 bits (x86-64) avec un environnement de bureau, distribution de 2019 ou plus récente (glibc 2.28) |
| macOS | macOS 14 ou version ultérieure, Apple Silicon ou Intel |
| FreeBSD | FreeBSD 14 ou version ultérieure avec la couche de compatibilité Linux |
| Android | Téléphone, appareil pliable ou tablette sous Android 8 ou version ultérieure |
| iPhone et iPad | iOS 17, iPadOS 17 ou version ultérieure, un compte Apple et un ordinateur pour la première installation |

## Windows

1. Téléchargez la dernière version pour Windows depuis la [page des versions](https://github.com/SvenGDK/PS-Multi-Tools/releases).
2. Extrayez l'archive dans un dossier où vous avez le droit d'écrire, par exemple `C:\PS Multi Tools`. N'utilisez pas `C:\Program Files`, car les mises à jour ont besoin d'un accès en écriture.
3. Lancez `PSMultiTools.exe`.

Certains outils ont besoin d'un pilote. La page de l'outil vous indique s'il manque :

| Pilote | Nécessaire pour |
| --- | --- |
| Adaptateur pour cartes mémoire (la page **Cartes mémoire** l'installe) | Cartes mémoire PS2 réelles |
| [Npcap](https://npcap.com/#download) | PPPwn |
| Pilote NBD (la page **Projets** de la PSX l'installe) | Disque dur de la PSX par le réseau |
| [Dokan](https://github.com/dokan-dev/dokany/releases) | Affichage d'une partition de la PSX comme lecteur |

Quelques programmes externes ont besoin d'un runtime C++ de Microsoft. La plupart des ordinateurs ont déjà le premier :

| Runtime | Nécessaire pour |
| --- | --- |
| [Visual C++ 2015-2022 x64](https://aka.ms/vs/17/release/vc_redist.x64.exe) | Disque dur de la PSX par le réseau |
| [Visual C++ 2012 x64](https://www.microsoft.com/en-us/download/details.aspx?id=30679) | Déchiffrement de contenu de la PS Vita |

## Linux

1. Téléchargez la dernière version pour Linux et extrayez-la, par exemple dans `~/PS Multi Tools`.
2. Exécutez une fois le script d'installation de votre distribution. Il installe les paquets dont le programme a besoin et ajoute une entrée au menu des applications :

| Distribution | Script |
| --- | --- |
| Debian, Ubuntu, Linux Mint | `sudo ./Installers/UbuntuDebianMint_Installer.sh` |
| Fedora | `sudo ./Installers/Fedora_Installer.sh` |
| Arch Linux, Manjaro, CachyOS | `sudo ./Installers/Arch_Installer.sh` |

3. Lancez `./PSMultiTools` ou utilisez l'entrée du menu des applications.

Les scripts acceptent deux options. `--minimal` installe uniquement ce dont le programme a besoin pour démarrer. `--dry-run` affiche les commandes et ne modifie rien.
Si votre système n'a pas `sudo`, passez en root avec `su` et exécutez le script. Le programme continue d'appartenir au propriétaire de son dossier.

Si vous préférez installer les paquets vous-même, voici les groupes :

| Usage | Debian et Ubuntu | Fedora | Arch |
| --- | --- | --- | --- |
| Démarrage du programme | libicu, libx11-6, libice6, libsm6, libxext6, libxrandr2, libxi6, libxcursor1, libfontconfig1, libgl1 | libicu, libX11, libICE, libSM, libXext, libXrandr, libXi, libXcursor, fontconfig, mesa-libGL | icu, libx11, libice, libsm, libxext, libxrandr, libxi, libxcursor, fontconfig, libglvnd |
| Son et vidéo | libvlc5, vlc-plugin-base | vlc-libs, vlc-plugins-base, vlc-plugin-ffmpeg | vlc |
| Pages web dans le programme | libwebkit2gtk-4.1-0 | webkit2gtk4.1 | webkit2gtk-4.1 |
| Gravure de disques | xorriso | xorriso | libisoburn |
| Adaptateur pour cartes mémoire de la PS3 | libusb-0.1-4, libusb-1.0-0 | libusb-compat-0.1, libusb1 | libusb-compat, libusb |
| Déchiffrement de contenu de la PS Vita | libcurl4 | libcurl | curl |
| Disque dur de la PSX | libfuse2, nbd-client, pkexec | fuse-libs, nbd, polkit | fuse2, nbd, polkit |
| Images disque comme lecteurs | udisks2 | udisks2 | udisks2 |
| Émulateurs de l'archive fournie avec la version | fuse3, libopengl0 | fuse3, libglvnd-opengl | fuse3 |
| Caractères japonais, coréens et chinois | fonts-noto-cjk | google-noto-sans-cjk-fonts | noto-fonts-cjk |
| Programmes Windows | wine, winetricks | wine, winetricks | wine, wine-gecko, wine-mono, winetricks |

Tout est facultatif, sauf la première ligne. S'il manque un paquet, seule la fonction indiquée n'est pas disponible.

Le programme lui-même démarre sur les distributions à partir de 2019. Deux programmes externes en demandent une plus récente :

| Fonction | Distributions les plus anciennes |
| --- | --- |
| Installation de jeux sur le disque dur de la PSX | Debian 12, Ubuntu 22.04, Fedora 35 |
| Signature de programmes de la PS5 | Debian 13, Ubuntu 24.04, Fedora 39 |

Si vous utilisez des programmes Windows tels que `at9tool` avec Wine, exécutez une fois `./Installers/WineVCRuntimes.sh` sans sudo. Ce script installe les runtimes C++ dont ces programmes ont besoin.

## macOS

1. Téléchargez la version pour votre Mac : `osx-arm64` pour Apple Silicon, `osx-x64` pour Intel.
2. Extrayez-la et déplacez `PSMultiTools.app` dans le dossier `Applications`. Les mises à jour et vos propres fichiers ne fonctionnent qu'à cet endroit.
3. Lancez le programme. Il n'a pas de certificat payant d'Apple, macOS indique donc qu'il n'a pas pu le vérifier. Cliquez sur **Terminé**.
4. Ouvrez **Réglages Système > Confidentialité et sécurité**, faites défiler vers le bas et cliquez sur **Ouvrir quand même**. Ce n'est nécessaire qu'une seule fois.
5. macOS demande si le programme peut rechercher des appareils sur le réseau local. Autorisez-le, sinon aucune console n'est accessible.

Au lieu des étapes 3 et 4, vous pouvez supprimer la marque de téléchargement dans le terminal :

```
xattr -dr com.apple.quarantine /Applications/PSMultiTools.app
```

Certaines fonctions utilisent des paquets de [Homebrew](https://brew.sh) :

| Paquet Homebrew | Nécessaire pour |
| --- | --- |
| `brew install libusb libusb-compat` | Adaptateur pour cartes mémoire de la PS3 |
| `brew install openssl@3` | Déchiffrement de programmes de la PSP |
| `brew install --cask macfuse` | Affichage d'une partition de la PSX comme dossier |
| `brew install --cask wine-stable` | Programmes Windows tels que `at9tool` |

Tous les programmes inclus fonctionnent sur les processeurs Apple et Intel. Sur les processeurs Apple, Wine et certains émulateurs ont besoin de Rosetta, que vous installez avec `softwareupdate --install-rosetta`.

## FreeBSD

PS Multi Tools pour FreeBSD est le programme pour Linux. Il fonctionne dans la couche de compatibilité Linux.

1. Téléchargez la version pour Linux et extrayez-la.
2. Passez en root avec `su`, ou utilisez `sudo` ou `doas`, et exécutez `./Installers/FreeBSD_Installer.sh`. Le script active la couche de compatibilité Linux et installe les paquets nécessaires. Les paquets que vous avez déjà ne sont pas modifiés.
3. Lancez `./PSMultiTools` avec votre utilisateur habituel ou utilisez l'entrée du menu des applications.

Pour les caractères japonais, coréens ou chinois, installez `noto-jp`, `noto-kr`, `noto-sc` ou `noto-tc`.

Si `pkg` pose une question sur une version plus récente de FreeBSD, répondez `n` et mettez d'abord le système à jour avec `freebsd-update`. Sinon, ses paquets risquent de ne pas démarrer sur votre version.

Ces fonctions ne sont pas disponibles sous FreeBSD, car sa couche Linux n'a pas accès au matériel ou parce qu'il lui manque une bibliothèque. Les pages l'indiquent :

- Disque dur de la PSX
- Adaptateur pour cartes mémoire de la PS3. Les fichiers image de cartes mémoire fonctionnent
- PPPwn
- Signature de programmes de la PS5
- Pages web et vidéos dans le programme. Les pages web s'ouvrent dans votre navigateur

## Android

1. Ouvrez la [page des versions](https://github.com/SvenGDK/PS-Multi-Tools/releases) sur votre appareil et téléchargez le fichier dont le nom se termine par `android.apk`.
2. Ouvrez le fichier. Android demande si votre navigateur peut installer des applications. Autorisez-le.
3. Lancez **PS Multi Tools**.

Depuis votre ordinateur, PS Multi Tools peut aussi [installer l'application](Tools-for-all-consoles.md#application-pour-téléphone-et-tablette) avec un câble. Sans câble, il affiche un code QR que vous pouvez scanner à la place de l'étape 1.

L'application demande une autorisation lorsqu'un outil en a besoin pour la première fois :

| Autorisation | Nécessaire pour |
| --- | --- |
| Appareils à proximité, à partir d'Android 17 | Tout ce qui se connecte à une console de votre réseau |
| Notifications, à partir d'Android 13 | Progression des transferts et des téléchargements pendant que vous utilisez une autre application |
| Fichiers, uniquement Android 8 à 10 | Enregistrement de fichiers dans le dossier `Download/PS Multi Tools` |
| Accès à une clé USB, pour chaque clé | Écriture sur clé USB |

[Android](Android.md) décrit l'application et présente ses outils.

## iPhone et iPad

L'application n'est pas disponible sur l'App Store et son fichier n'est pas signé. iOS ne lance que des applications signées, vous signez donc l'application vous-même : un programme sur votre ordinateur le fait avec votre compte Apple et installe l'application. C'est ce qu'on appelle le sideloading. Un compte Apple gratuit suffit.

### Installer avec PS Multi Tools

PS Multi Tools pour Windows, macOS et Linux signe et installe lui-même l'application. Il vous faut un câble USB.

1. Sous Windows, installez l'app gratuite [Appareils Apple](https://apps.microsoft.com/detail/9np83lwlpz9k) depuis le Microsoft Store et ouvrez-la une fois. Sous Linux, installez le paquet `usbmuxd`. Un Mac n'a besoin de rien.
2. Lancez PS Multi Tools et cliquez sur **Installer l'application** sur la page d'accueil.
3. Branchez l'appareil avec le câble et déverrouillez-le. Il apparaît dans la liste.
4. Cliquez sur **Installer**. Lorsque l'appareil demande s'il peut faire confiance à l'ordinateur, touchez **Se fier** et saisissez le code de l'appareil.
5. Saisissez votre compte Apple et son mot de passe. Saisissez ensuite le code qu'Apple envoie sur vos autres appareils ou par SMS.
6. Continuez avec le [premier lancement](#premier-lancement). Après l'installation, la page affiche aussi ces étapes.

Le programme télécharge la dernière version depuis GitHub et vérifie sa somme de contrôle SHA-256. Il obtient auprès d'Apple un certificat, un ID d'application et un profil, s'en sert pour signer l'application, puis copie celle-ci sur l'appareil. La prochaine fois, il vous suffit de cliquer sur **Réinstaller**.

Votre mot de passe est vérifié uniquement par Apple, et le programme ne l'enregistre jamais. Si vous ne voulez pas utiliser votre propre compte pour cela, créez-en un second. Il peut être différent de celui de l'appareil. [Application pour téléphone et tablette](Tools-for-all-consoles.md#application-pour-téléphone-et-tablette) indique qui reçoit quelles données.

### Installer avec un autre programme

Ces programmes installent aussi l'application. AltStore et SideStore peuvent la renouveler sans câble :

| Programme | Ordinateur | Comment l'application reste valide |
| --- | --- | --- |
| [Sideloadly](https://sideloadly.io) | Windows, macOS | Vous réinstallez l'application tous les 7 jours. Sideloadly peut le faire pour vous lorsque l'appareil est branché ou connecté au même réseau Wi-Fi |
| [AltStore Classic](https://altstore.io) | Windows, macOS | AltStore renouvelle l'application sur l'appareil. Votre ordinateur doit être allumé et connecté au même réseau Wi-Fi |
| [SideStore](https://sidestore.io) | Windows, macOS, Linux | SideStore renouvelle l'application sur l'appareil. L'ordinateur n'est nécessaire que pour la première installation |
| [Xcode](https://developer.apple.com/xcode/) | macOS | Pour les développeurs. Compile l'application à partir du code source, voir [Compilation](Building.md#application-ios) |

Ces programmes appartiennent à d'autres développeurs, téléchargez-les donc uniquement depuis les pages indiquées en lien. Ils demandent aussi votre compte Apple et son mot de passe.

### Installer avec Sideloadly

1. Sous Windows, installez iTunes et iCloud depuis le site web d'Apple. Les versions du Microsoft Store ne fonctionnent pas. La page de téléchargement de Sideloadly contient des liens vers les bonnes versions.
2. Installez [Sideloadly](https://sideloadly.io) et lancez-le.
3. Ouvrez la [page des versions](https://github.com/SvenGDK/PS-Multi-Tools/releases) sur l'ordinateur et téléchargez le fichier dont le nom se termine par `ios.ipa`.
4. Branchez l'appareil avec le câble, déverrouillez-le et touchez **Se fier**.
5. Faites glisser le fichier dans la fenêtre de Sideloadly, saisissez votre compte Apple et cliquez sur **Start**. Saisissez le code qu'Apple vous envoie.
6. Continuez avec le [premier lancement](#premier-lancement).

### Installer avec AltStore

1. Installez AltServer sur l'ordinateur et AltStore sur l'appareil. AltStore décrit chaque étape pour [Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) et [macOS](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos). Utilisez AltStore Classic. AltStore PAL n'installe que des applications vérifiées par Apple.
2. Ouvrez la [page des versions](https://github.com/SvenGDK/PS-Multi-Tools/releases) sur l'appareil et téléchargez le fichier dont le nom se termine par `ios.ipa`.
3. Ouvrez AltStore, allez dans **My Apps**, touchez **+** et choisissez le fichier. AltServer doit être lancé sur l'ordinateur.
4. Continuez avec le [premier lancement](#premier-lancement).

AltStore nécessite iOS 17.4 ou version ultérieure.

### Installer avec SideStore

1. Installez SideStore avec le programme iloader sur l'ordinateur. SideStore décrit [chaque étape](https://docs.sidestore.io/docs/installation/prerequisites) pour Windows, macOS et Linux.
2. Ouvrez la [page des versions](https://github.com/SvenGDK/PS-Multi-Tools/releases) sur l'appareil et téléchargez le fichier dont le nom se termine par `ios.ipa`.
3. Activez le VPN que vous avez configuré pour SideStore. Il ne fait que renvoyer vers votre propre appareil et n'utilise aucun serveur.
4. Ouvrez SideStore, allez dans **My Apps**, touchez **+** et choisissez le fichier.
5. Continuez avec le [premier lancement](#premier-lancement).

SideStore est encore en version bêta. Sous Linux, [iloader](https://iloader.app) peut aussi installer le fichier directement. Vous répétez alors l'opération tous les 7 jours.

### Premier lancement

1. Sur l'appareil, ouvrez **Réglages > Général > VPN et gestion de l'appareil**, touchez votre compte Apple, puis **Se fier**. À partir d'iOS 18, l'appareil redémarre à cette étape : confirmez avec **Autoriser et redémarrer**.
2. Ouvrez **Réglages > Confidentialité et sécurité > Mode développeur**, activez ce mode et redémarrez l'appareil. Après le redémarrage, confirmez la question et saisissez votre code. iOS vous avertit que cela réduit la sécurité de l'appareil. Sans le mode développeur, il ne lance aucune application installée par sideloading.
3. Lancez **PS Multi Tools**. À la première connexion à une console, iOS demande si l'application peut rechercher des appareils sur votre réseau local. Autorisez-la, sinon aucune console n'est accessible.

Les étapes 1 et 2 ne sont nécessaires qu'une seule fois. AltStore et SideStore les demandent lors de leur propre installation.

| Autorisation | Nécessaire pour |
| --- | --- |
| Réseau local | Tout ce qui se connecte à une console |
| Notifications | Messages sur vos tâches pendant que vous utilisez une autre application |
| Photos, uniquement pour en ajouter | Enregistrement des captures d'écran et des vidéos d'une console dans votre photothèque |

### Renouveler ou mettre à jour l'application

- Au bout de 7 jours, iOS ne lance plus l'application et indique qu'elle n'est plus disponible. Installez à nouveau le fichier avec le même programme et le même compte Apple.
- AltStore et SideStore renouvellent l'application en arrière-plan. Si cela n'a pas fonctionné, ouvrez-les et touchez **Refresh All**.
- L'application vous signale une nouvelle version. Touchez **Télécharger** sur la page **À propos** et installez le nouveau fichier de la même manière que le premier.

Ne supprimez pas l'application avant de la renouveler ou de la mettre à jour. Vos paramètres et vos fichiers sont ainsi conservés.

### Limites d'un compte Apple gratuit

[Apple fixe ces limites](https://developer.apple.com/help/account/basics/about-your-developer-account) pour l'ensemble des applications installées par sideloading :

| Limite | Signification |
| --- | --- |
| 7 jours | L'application démarre pendant 7 jours. Ensuite, vous la renouvelez |
| 3 applications sur un appareil | AltStore et SideStore comptent aussi |
| 10 ID d'application en 7 jours | Chaque application installée par sideloading en utilise au moins un. PS Multi Tools en utilise un |
| 3 appareils en 7 jours | Vous pouvez installer des applications sur trois appareils au maximum |

Avec une adhésion payante à l'[Apple Developer Program](https://developer.apple.com/programs/), l'application fonctionne jusqu'à un an.

[iPhone et iPad](iOS.md) décrit l'application et présente ses outils.

## Émulateurs

Une archive avec des émulateurs pour votre système accompagne aussi la version, par exemple `PS-Multi-Tools-17.1.0-Emulators-win-x64.zip`. Vous n'en avez besoin que pour jouer à vos backups sur votre ordinateur.

| Système | Émulateurs | Que faire |
| --- | --- | --- |
| Windows | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K, ePSXe | Extrayez l'archive dans le dossier de PS Multi Tools. Le dossier `Emulators` se trouve alors à côté de `PSMultiTools.exe` |
| Linux | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K | Extrayez l'archive dans le dossier de PS Multi Tools. Le dossier `Emulators` se trouve alors à côté de `PSMultiTools` |
| macOS, Apple Silicon | RPCS3, PPSSPP, Vita3K | Déplacez les émulateurs dans le dossier `Applications` |
| macOS, Intel | PCSX2, RPCS3, shadPS4, Vita3K | Déplacez les émulateurs dans le dossier `Applications` |

Pour les jeux PS1 sous Linux et macOS, installez vous-même [DuckStation](https://www.duckstation.org). Sa licence interdit à d'autres de le redistribuer. La page **Émulateurs** indique quels émulateurs ont été trouvés. Elle utilise aussi les émulateurs que vous avez installés vous-même. Sous FreeBSD, installez-les avec `pkg`.

## Mise à jour

Le programme recherche une nouvelle version au démarrage. Vous pouvez désactiver cette recherche dans les paramètres.

1. Ouvrez **À propos** et cliquez sur **Rechercher des mises à jour**.
2. Cliquez sur **Installer et redémarrer**. Le programme télécharge le paquet, vérifie sa somme de contrôle SHA-256, remplace ses fichiers et redémarre. Vos paramètres et vos propres fichiers dans `Tools` sont conservés.

Si un fichier ne peut pas être remplacé, l'ancienne version reste intacte et vous indique la raison après le redémarrage.

Les versions antérieures à la 17 se mettent à jour avec leur propre fonction. Elle télécharge la version 17 et supprime environ 300 fichiers de l'ancienne version au premier lancement.

L'application pour Android vous signale aussi une nouvelle version. Touchez **Télécharger** sur la page **À propos** et ouvrez le fichier téléchargé. Vos paramètres sont conservés.

L'application pour iPhone et iPad vous signale aussi une nouvelle version. Vous [l'installez par-dessus l'ancienne](#renouveler-ou-mettre-à-jour-lapplication).

## Emplacement des fichiers du programme

| | Windows | Linux et FreeBSD | macOS |
| --- | --- | --- | --- |
| Paramètres et journaux | `%APPDATA%\PS Multi Tools` | `~/.config/ps-multi-tools` | `~/Library/Application Support/PS Multi Tools` |
| Jaquettes et fichiers temporaires | `%LOCALAPPDATA%\PS Multi Tools` | `~/.cache/ps-multi-tools` | `~/Library/Caches/PS Multi Tools` |

Les paramètres de la version 16 (`psmt-config.ini`) sont repris au premier lancement.

Après une installation sur un iPhone ou un iPad, le dossier des paramètres contient aussi le fichier `apple.dat`. Ce fichier contient votre session et la clé de signature, mais pas votre mot de passe. Seul votre utilisateur peut le lire. **Se déconnecter** sur la page **Application pour téléphone et tablette** supprime la session.

Sous Android, les paramètres, les jaquettes et les fichiers temporaires se trouvent dans l'application. Les fichiers créés par les outils se trouvent dans `Download/PS Multi Tools`. Vous pouvez choisir un autre dossier dans les paramètres.

Sur iPhone et iPad, les paramètres, les jaquettes et les fichiers temporaires se trouvent aussi dans l'application. Les fichiers créés par les outils se trouvent dans l'app Fichiers, sous **Sur mon iPhone > PS Multi Tools** ou **Sur mon iPad > PS Multi Tools**. Vous pouvez choisir un autre dossier dans les paramètres.

## Supprimer le programme

Supprimez le dossier du programme et les deux dossiers du tableau ci-dessus. Sous Linux, supprimez aussi `~/.local/share/applications/ps-multi-tools.desktop`.
Si vous ouvrez les fichiers `.pkg` avec PS Multi Tools, désactivez d'abord cette option dans les paramètres.

Sous Android, désinstallez l'application comme n'importe quelle autre. Les fichiers dans `Download/PS Multi Tools` sont conservés.

Sur iPhone et iPad, supprimez l'application comme n'importe quelle autre. iOS supprime aussi son dossier dans l'app Fichiers, déplacez donc d'abord ailleurs les fichiers que vous voulez conserver.
