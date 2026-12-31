<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# Compilation

## Prérequis

- [SDK .NET 10](https://dotnet.microsoft.com/download) ou version ultérieure
- PowerShell 7.4 ou version ultérieure pour le script de publication
- Visual Studio avec la charge de travail « Développement Desktop en C++ », uniquement pour `PSMT-Update.exe`
- Le SDK Android, uniquement pour l'application Android. [Android Studio](https://developer.android.com/studio) l'installe. La compilation télécharge la plateforme et les outils de compilation dont elle a besoin. Elle trouve ou télécharge aussi la bonne version de Java
- Un Mac avec Xcode 26 ou version ultérieure, uniquement pour l'application pour iPhone et iPad

## Projets

| Dossier | Contenu |
| --- | --- |
| `PSMultiTools` | Le programme : fenêtre, thèmes, pages |
| `PSMultiTools.Core` | Formats de fichiers, connexions aux consoles, analyse des bibliothèques, téléchargements, paramètres. Ce projet n'utilise pas l'interface utilisateur |
| `PSMultiTools.Updater` | `PSMT-Update.exe`, qui met à jour les versions antérieures à la 17 sous Windows |
| `PSMultiTools.Android` | L'application pour Android, voir [Application Android](#application-android) |
| `PSMultiTools.iOS` | L'application pour iPhone et iPad, voir [Application iOS](#application-ios) |
| `Libraries/Managed` | LibOrbisPkg et LibProsperoPkg, compilées à partir de leur code source public |
| `Tools`, `Libraries`, `Drivers` | Programmes externes avec leurs bibliothèques et leurs pilotes, un dossier par système. `Tools/Common` est destiné à tous les systèmes |
| `Translations` | Les textes du programme et des guides dans toutes les langues, voir [Traductions](Translations.md) |
| `www` | Le site web [psmulti.tools](https://psmulti.tools), voir `www/README.md` |
| `Build` | Scripts de publication et fichiers pour macOS et Linux |
| `Build/MacSignature` | Signe la version pour macOS. Aucun Mac n'est nécessaire |
| `Build/Translations` | Écrit les textes du programme, des applications et des guides dans les fichiers destinés aux traducteurs, les vérifie et crée les guides traduits |
| `Build/Website` | Écrit les noms et les descriptions des outils dans le site web |
| `Build/Emulators.ps1`, `Build/Emulators.sh` | Regroupent les émulateurs en archives pour la publication |
| `Build/macOS/Tools` | Script et modifications pour `fwpkg`, `pkg2zip` et `rcomage` pour macOS |
| `Installers` | Scripts qui installent les paquets nécessaires sous Linux et FreeBSD |
| `.github/workflows` | Publient le site web et proposent une nouvelle version aux programmes installés, voir [Publier une version](#publier-une-version) |

Chaque console a son propre dossier dans `PSMultiTools/Features`. Une classe de module y déclare la bibliothèque, les outils et leurs pages.
Toutes les couleurs proviennent de `PSMultiTools/Theme/Palettes.axaml`.

## Compiler et lancer

```
dotnet build
dotnet run --project PSMultiTools
```

La compilation copie les programmes externes de votre système dans le dossier de sortie. `-p:CopyTools=false` désactive cette étape.

## Application Android

L'application utilise Kotlin et Jetpack Compose. Ouvrez le dossier `PSMultiTools.Android` dans Android Studio, ou compilez l'application en ligne de commande et lancez-la sur un appareil connecté :

```
cd PSMultiTools.Android
./gradlew :app:installDebug
```

| Dossier | Contenu |
| --- | --- |
| `core` | Formats de fichiers, connexions aux consoles, téléchargements et paramètres des outils. Cette partie n'utilise pas Android : ses tests s'exécutent donc sur l'ordinateur |
| `app` | Les pages, le stockage, les notifications et tout ce qui a besoin d'Android |
| `buildSrc` | Reprend des fichiers du programme pour ordinateur les textes, les icônes, les couleurs, les images, les licences et le catalogue des téléchargements |

L'application et le programme pour ordinateur partagent ces fichiers. Vous n'ajoutez une nouvelle traduction, une nouvelle icône ou un nouveau téléchargement qu'une seule fois. L'application tire aussi son numéro de version de `Directory.Build.props`.

| Commande | Effet |
| --- | --- |
| `./gradlew :core:test` | Exécute les tests des formats de fichiers et des connexions |
| `./gradlew :app:connectedDebugAndroidTest` | Exécute les tests du stockage, des bases de données, des images et des pages sur un appareil connecté. Gradle retire ensuite la version debug de l'appareil |
| `./gradlew :app:lintRelease` | Recherche les erreurs dans l'application |
| `./gradlew :app:assembleRelease -PtestSigning` | Compile la version release avec une clé de test pour vos propres appareils |

La version debug porte le nom `com.psmultitools.debug`, un appareil peut donc la contenir en plus de la version release `com.psmultitools`.

### Clé de signature

Android n'installe une mise à jour que si elle a la même signature que la version installée. Créez une seule clé pour toutes les versions et conservez-en une copie en lieu sûr. Sans cette clé, vous ne pouvez plus mettre à jour l'application.

```
keytool -genkeypair -v -keystore psmultitools.jks -alias psmultitools -keyalg RSA -keysize 4096 -validity 10000
```

Placez le fichier dans `PSMultiTools.Android` et créez `keystore.properties` à côté. git ignore ces deux fichiers :

```
storeFile=psmultitools.jks
storePassword=...
keyAlias=psmultitools
keyPassword=...
```

## Application iOS

L'application pour iPhone et iPad utilise Swift et SwiftUI, sans aucun paquet d'autres développeurs. Ouvrez `PSMultiTools.iOS/PSMultiTools.xcodeproj` dans Xcode, choisissez un simulateur à côté du schéma `PSMultiTools` et cliquez sur **Run**.

Sur votre propre appareil, l'application a besoin de votre signature. Un compte Apple gratuit suffit :

1. Connectez-vous avec votre compte Apple dans les réglages de Xcode.
2. Sélectionnez le projet, puis la cible `PSMultiTools` et **Signing & Capabilities**. Choisissez votre équipe et saisissez votre propre identifiant de bundle, par exemple `com.example.psmultitools`.
3. Connectez l'appareil, choisissez-le à côté du schéma et cliquez sur **Run**.
4. Approuvez votre compte sur l'appareil et activez le mode développeur, voir [Premier lancement](Installation.md#premier-lancement).

| Dossier | Contenu |
| --- | --- |
| `Core` | Formats de fichiers, connexions aux consoles, bibliothèque et téléchargements. Cette partie n'utilise pas l'interface utilisateur : ses tests dans `CoreTests` s'exécutent donc sur le Mac |
| `App` | Les pages, les paramètres, le stockage, les tâches en arrière-plan et tout ce qui a besoin d'iOS |
| `UITests` | Tests qui utilisent l'application comme le ferait une personne |
| `Scripts` | `prepare.sh` reprend des fichiers du programme pour ordinateur les textes, les icônes, les couleurs, les images, les licences et les données. Xcode l'exécute avant chaque compilation |

L'application partage ces fichiers avec le programme pour ordinateur et l'application Android. Elle tire aussi son numéro de version de `Directory.Build.props`.

| Commande | Effet |
| --- | --- |
| `swift test` dans `PSMultiTools.iOS` | Exécute les tests des formats de fichiers et des connexions sur le Mac. Seule cette commande a besoin de `Package.swift` |
| **Product > Test** dans Xcode | Exécute les tests de l'interface sur le simulateur ou l'appareil choisi. Le schéma est `PSMultiTools` |
| `./Build/iOS.sh` | Exécute les tests de `Core` et crée le fichier à publier `artifacts/release/PS-Multi-Tools-<version>-ios.ipa` |

Le fichier à publier n'est pas signé. Les utilisateurs le signent avec leur propre compte Apple lorsqu'ils [l'installent](Installation.md#iphone-et-ipad).

| Option de `Build/iOS.sh` | Effet |
| --- | --- |
| `--lists <folder>` | Ajoute à l'application les fichiers `ps1ids.txt`, `ps2ids.txt` et `dkeydb.html` de ce dossier |
| `--output <folder>` | Écrit le fichier à publier dans un autre dossier |
| `--no-tests` | N'exécute pas les tests |

## Publication

```
./Build/Publish.ps1
```

Le script crée dans le dossier `artifacts` :

- un dossier par système avec le programme, prêt à être lancé
- `packages` avec les paquets de mise à jour, les applications `AndroidUpdate.apk` et `iOSUpdate.ipa`, leurs sommes de contrôle SHA-256 dans `LatestBuild.json`, ainsi que `PSMT-Update.exe`

Il vérifie d'abord les traductions et s'arrête s'il en manque une. Pour l'application Android, il a besoin de la [clé de signature](#clé-de-signature). Seul un Mac peut compiler l'application iOS : exécutez-y `./Build/iOS.sh` et indiquez son fichier avec `-IosPackage`.

La version pour macOS reçoit une signature sans certificat. Celle-ci couvre tous les fichiers : macOS demande donc l'avis de l'utilisateur au lieu de déclarer le programme endommagé. Pour cela, `Contents/MacOS` ne doit contenir que des programmes. Tout le reste se trouve dans `Contents/Resources`, et des liens le maintiennent à son emplacement habituel. Avec un certificat de développeur Apple, vous pouvez signer à nouveau `PSMultiTools.app` et le faire vérifier par Apple. La question n'apparaît alors plus du tout.

| Option | Effet |
| --- | --- |
| `-Targets win-x64` | Ne crée que les versions des systèmes indiqués. `android` et `ios` désignent les applications |
| `-IosPackage <file>` | Le fichier `.ipa` que `Build/iOS.sh` a créé sur un Mac. Si vous exécutez le script sur un Mac, il compile lui-même l'application |
| `-DataFolder <folder>` | Ajoute des fichiers qui ne font pas partie du dépôt et crée des versions complètes dans `artifacts/release`, pour macOS sous la forme de `PSMultiTools.app`. Les applications `PS-Multi-Tools-<version>-android.apk` et `PS-Multi-Tools-<version>-ios.ipa` se trouvent dans le même dossier |
| `-PackageAddress <address>` | Le dossier sur Internet depuis lequel les programmes installés téléchargent les paquets. Sans cette option, ils proviennent du dépôt. Voir [Publier une version](#publier-une-version) |
| `-UpdateRepository` | Copie les paquets à la racine du dépôt, pour les versions qui ne sont pas dans une release GitHub |
| `-Notes "..."` | Un court texte sur la version |

Le numéro de version se trouve dans `Directory.Build.props`.

### Publier une version

Les paquets de la version 17.1.0 et des versions ultérieures se trouvent dans la release GitHub et non dans le dépôt, car plus de 400 Mo par version resteraient dans son historique.

1. Indiquez le numéro de version dans `Directory.Build.props` et exécutez `dotnet run --project Build/Website`.
2. Exécutez `./Build/iOS.sh --lists <folder>` sur un Mac.
3. Exécutez le script de publication avec l'adresse de la nouvelle release :

   ```
   ./Build/Publish.ps1 -DataFolder <folder> -IosPackage <file> -PackageAddress https://github.com/SvenGDK/PS-Multi-Tools/releases/download/v17.1.0
   ```

4. Créez une release sur GitHub en tant que **brouillon**, avec le tag `v17.1.0`. Ajoutez-y les fichiers de `artifacts/release` et de `artifacts/packages`. `FreeBSDUpdate.zip`, `LatestBuild.txt` et `PSMT-Update.exe` ne servent qu'aux versions antérieures à la 17 et n'ont pas leur place dans la release.
5. Publiez la release lorsque tous les fichiers sont présents.

La publication met la mise à jour en ligne. Les programmes installés consultent `LatestBuild.json` sur la branche `main`. Le workflow **Update** prend ce fichier dans la release publiée, vérifie que tous les paquets sont présents avec la bonne taille et l'écrit dans `main`. Dès lors, chaque version 17 propose la nouvelle. Un brouillon ou une préversion ne change rien. Le workflow **Website** démarre aussi, afin que la page de téléchargement affiche les nouveaux fichiers.

Les versions antérieures à la 17 chargent `PSMT-Update.exe` ou `PSMTUpdate.sh` depuis le dépôt. Les deux installent la version indiquée dans `LatestBuild.json`. Une copie plus ancienne de ces deux fichiers prend à la place les paquets du dépôt. Ceux-ci restent à la version 17.0.0, qui trouve ensuite la plus récente.

### Fichiers pour les versions complètes

Certaines fonctions ont besoin de fichiers qui ne font pas partie du dépôt, car ils appartiennent à d'autres développeurs ou sont très volumineux. Placez-les dans un dossier de données et lancez le script avec `-DataFolder`. Le sous-dossier `Common` est destiné à tous les systèmes, `Windows`, `Linux` et `macOS` chacun à un seul. À l'intérieur, les fichiers occupent la même place que dans `Tools` :

| Fichier ou dossier | Fonction |
| --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Titres des jeux PS1 et PS2 |
| `libcrypt.txt` | Packages PS Classics pour les jeux PS1 européens |
| `dkeydb.html` | Clés de disque des images PS3, noms de la base de données Redump |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | Créateur de KELF, projets pour la PSX |
| `EXECUTE.KELF`, `OPL-Launcher.elf`, `POPSTARTER.KELF` | Projets pour la PSX |
| `PS2/FMCB` | Installation de FreeMcBoot sur une carte mémoire |
| `PS4/emus`, `PS4/ps2-configs`, `PS4/lua_include` | Packages PS Classics |
| `PS4/stage1`, `PS4/stage2`, `PS4/goldhen.bin` | PPPwn |
| `PS5/spoof.elf` | Infos console et actions rapides |
| `NPXS40169`, `NPXS20102` | Installation du navigateur web |

Un fichier manquant n'affecte que la fonction concernée. La page indique le fichier et le dossier.

Les applications prennent `ps1ids.txt`, `ps2ids.txt` et `dkeydb.html` dans le sous-dossier `Common`. Pour l'application iOS, indiquez ce sous-dossier avec l'option `--lists` de `Build/iOS.sh`. Dans une application sans ces fichiers, les utilisateurs ajoutent les leurs dans les paramètres.

### Émulateurs

Les émulateurs ne font pas partie du programme. Ces scripts téléchargent les plus récents depuis les pages de leurs projets, les vérifient et créent une archive par système dans `artifacts/release` :

```
./Build/Emulators.ps1
./Build/Emulators.sh
```

Le premier crée les archives pour Windows et Linux, le second celles pour macOS et nécessite un Mac. Mettez les archives en ligne avec la release. Le site web les propose lorsque leur nom contient `Emulators` et se termine comme celui des fichiers du programme, par exemple `Emulators-win-x64.zip`.

## Adresse du serveur de téléchargement

Certains fichiers anciens n'ont pas de page officielle. Le programme les télécharge depuis le serveur de l'auteur. L'adresse de ce serveur ne figure pas dans le code source. La compilation des versions publiées du programme et des applications la lit dans `PSMultiTools.Core/Data/mirror.txt`, un fichier d'une seule ligne que git ignore. Tout fonctionne aussi sans ce fichier, et vous pouvez saisir une adresse dans les paramètres.
