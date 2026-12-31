<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# Outils pour toutes les consoles

## Application pour téléphone et tablette

Installe PS Multi Tools sur votre [iPhone ou iPad](iOS.md) ou sur votre [appareil Android](Android.md). L'outil s'ouvre avec **Installer l'application** sur la page d'accueil, et la recherche le trouve aussi.

![Installation de l'application sur un téléphone](../images/install-app.png)

| Appareil | Ce qu'il vous faut |
| --- | --- |
| iPhone et iPad | Un câble et un compte Apple, un compte gratuit suffit. [Installation](Installation.md#installer-avec-ps-multi-tools) décrit chaque étape |
| Android avec un câble | Le débogage USB : ouvrez **Paramètres > À propos du téléphone** et touchez sept fois le numéro de build. Les appareils Samsung l'affichent sous **Informations sur le logiciel**. Activez ensuite **Débogage USB** dans les options pour les développeurs, branchez l'appareil et autorisez-y cet ordinateur |
| Android sans câble | L'appareil photo : scannez le code QR de la page. Le navigateur du téléphone ou de la tablette télécharge l'application depuis GitHub |

Pour les appareils Android branchés avec un câble, PS Multi Tools utilise le programme `adb` de Google. S'il ne se trouve pas sur votre ordinateur, la page le télécharge depuis Google avec votre accord.

La page installe toujours la dernière version. **Choisir un fichier** permet d'installer un fichier `.ipa` ou `.apk` de votre ordinateur. Vos paramètres sont conservés lorsque vous installez une nouvelle version par-dessus l'ancienne.

Un iPhone ou un iPad ne lance que des applications signées. PS Multi Tools signe l'application avec un certificat qu'Apple crée pour votre compte. Ces serveurs participent à la signature :

| Serveur | Données reçues |
| --- | --- |
| Apple | Votre compte, une preuve que vous connaissez le mot de passe, ainsi que l'identifiant et le nom de votre appareil. Apple crée un certificat et un ID d'application dans votre compte |
| Un serveur géré par des bénévoles, par exemple ani.iloader.app ou ani.sidestore.io | Un nombre aléatoire pour cet ordinateur. Le serveur calcule les codes qu'un Mac enverrait lors de la connexion. Il ne reçoit ni votre compte ni votre mot de passe |

La session reste sur votre ordinateur, l'installation suivante ne demande donc pas de mot de passe. **Se déconnecter** la supprime. Si vous le souhaitez, le certificat et l'ID d'application sont aussi supprimés de votre compte. L'application ne démarre alors plus sur vos appareils.

## Infos sur le package

Ouvre les packages PS3, PS4, PS5, PSP et PS Vita, `EBOOT.PBP`, `PARAM.SFO` et les dossiers de jeu.

| Onglet | Contenu |
| --- | --- |
| Détails | Titre, ID, versions, firmware requis, type, région, taille, langues. Chaque valeur peut être copiée |
| Fichiers | Tous les fichiers du package avec leur taille. Vous pouvez enregistrer des fichiers individuels ou tous les fichiers |
| PARAM.SFO ou param.json | Tous les paramètres. Vous pouvez les enregistrer ou les ouvrir dans l'éditeur |
| Images | Icône et arrière-plans, enregistrés en PNG |
| Trophées | Les trophées avec leurs images, si le package en contient |
| Modifications | Texte sur les modifications d'une mise à jour (PS4) |
| Sommes de contrôle | CRC-32, MD5, SHA-1 et SHA-256, avec un champ pour les comparer à une valeur connue |

**Ouvrir avec** transmet le fichier aux autres outils pour cette console.

Certains contenus restent inaccessibles : les fichiers des packages PS Vita ont besoin de la licence du jeu, et les noms des trophées PS4 sont chiffrés.

## Éditeur PARAM.SFO

Crée et modifie des fichiers PARAM.SFO pour PS3, PS4, PSP et PS Vita.

1. Ouvrez un fichier ou choisissez un type sous **Nouveau**.
2. **Formulaire** affiche les paramètres connus avec leur signification. Une croix retire un paramètre du fichier, la saisie d'une valeur l'ajoute.
3. **Tous les paramètres** affiche tout le contenu du fichier dans un tableau, avec le type et la taille des champs.
4. **Enregistrer** remplace le fichier, **Enregistrer sous** en crée un nouveau.

Un nombre à côté d'un champ indique combien de ses octets sont utilisés. L'éditeur signale les valeurs que la console n'accepterait pas. Les paramètres qu'il ne connaît pas restent inchangés dans le fichier.

## Explorateur FTP

Affiche côte à côte les fichiers de cet ordinateur et ceux de la console.

1. Choisissez PS3, PS4 ou PS5, vérifiez l'adresse et cliquez sur **Se connecter**.
2. Sélectionnez des fichiers ou des dossiers et cliquez sur **Envoyer** ou **Télécharger**. Vous pouvez aussi faire glisser des fichiers depuis le bureau.
3. Les boutons au-dessus des listes créent des dossiers, renomment et suppriment. Avant une suppression, une question indique les noms des fichiers.

Si un dossier existe déjà, vous choisissez entre fusionner, remplacer et annuler.

Le menu à droite contient d'autres commandes. **Autoriser l'écriture dans les dossiers système** est nécessaire sur la PS4 et la PS5 avant de pouvoir modifier des fichiers dans les dossiers système. De mauvaises modifications à cet endroit peuvent rendre la console inutilisable, conservez donc une copie de chaque fichier que vous remplacez.

## Rechercher des consoles

Recherche une PS3, une PS4 ou une PS5 sur votre réseau et enregistre son adresse pour tous les outils. Chaque champ d'adresse propose la même recherche : utilisez le bouton avec l'antenne parabolique.

- La PS4 et la PS5 répondent avec leur nom et leur logiciel système, même en mode repos.
- La recherche reconnaît une PS3 à l'interface web ou au serveur FTP de webMAN MOD.
- Un appareil qui a seulement des ports ouverts apparaît comme inconnu. Vous choisissez alors de quelle console il s'agit.

## Captures d'écran et vidéos

Copie sur cet ordinateur les captures d'écran et les vidéos d'une PS4 ou d'une PS5. La console a besoin d'un serveur FTP, par exemple GoldHEN, etaHEN ou ftpsrv. Les fichiers de la console restent inchangés.

1. Choisissez la console et cliquez sur **Lire la liste**.
2. Choisissez un jeu ou les fichiers que vous voulez.
3. Cliquez sur **Copier**.

Chaque jeu a son propre dossier dans `Captures`. L'outil ignore les fichiers déjà présents, vous pouvez donc relancer la copie après chaque session.

La PS5 enregistre les captures d'écran HDR en JPEG XR (`.jxr`). PS Multi Tools les affiche et les enregistre en JPG. Désactivez **Enregistrer les captures d'écran HDR en JPG** pour conserver les fichiers d'origine.

## Renommer des backups

Donne aux backups des noms qui suivent un même modèle, par exemple `Title [BLES01234]`.

1. Choisissez un dossier. L'outil trouve les dossiers, les packages et les images disque, sur demande aussi dans tous les sous-dossiers.
2. Choisissez un modèle ou écrivez le vôtre. Les boutons insèrent les champs :

| Champ | Contenu |
| --- | --- |
| `{Title}` | Titre du jeu |
| `{Id}` | ID de titre |
| `{Region}` | Europe, USA, Japan, Asia, Korea ou China |
| `{Version}` | Version du jeu |
| `{Type}` | Game, Update ou Add-on |
| `{Console}` | PS3, PS4, etc. |
| `{ContentId}` | ID de contenu d'un package |
| `{Firmware}` | Firmware minimal |
| `{Redump}` | Nom du disque dans la base de données Redump, pour les images PS3 |
| `{Name}` | Le nom actuel |

3. La liste affiche chaque nouveau nom avant toute modification. Les noms qui existent déjà sont signalés et ignorés.
4. Cliquez sur **Renommer**.

Avec **Renommer aussi les jaquettes et les clés**, les fichiers qui portent le même nom reçoivent aussi le nouveau nom. Les fichiers CUE sont modifiés afin de toujours trouver leurs fichiers BIN. **Annuler la dernière opération** redonne leur ancien nom à tous les éléments, même après un redémarrage du programme.

## Gravure de disques

Grave des images ISO sur des CD, des DVD et des disques Blu-ray.

1. Insérez un disque vierge ou réinscriptible et choisissez le lecteur.
2. Choisissez l'image. La page indique si elle tient sur le disque.
3. Cliquez sur **Graver le disque**.

| Option | Signification |
| --- | --- |
| Vérifier le disque après la gravure | Relit le disque et le compare à l'image. Cela prend à peu près autant de temps que la gravure |
| Finaliser le disque | Rien ne peut être ajouté par la suite. Davantage de lecteurs et de consoles lisent les disques finalisés |
| Vitesse | Des vitesses plus faibles aident lorsque les disques sont mal lus |

Les disques réinscriptibles qui ont un contenu sont effacés après confirmation. **Effacer le disque** ne fait que cela.

Windows et macOS gravent avec leurs propres fonctions. Linux et FreeBSD ont besoin du paquet `xorriso`.

## Packages PS Classics

Crée un package pour la PS4 ou la PS5 à partir de votre propre jeu PS1, PS2 ou PSP. Le package contient un émulateur, qui ne fait pas partie du code source. La page indique le dossier où il doit se trouver : `Tools/PS4/emus`.

1. Choisissez la console du jeu et ajoutez les disques dans l'ordre.
2. Le titre et l'ID de titre proviennent du disque. Modifiez-les si nécessaire. Sur la console, deux packages avec le même ID de titre se remplacent l'un l'autre.
3. Choisissez l'icône et l'arrière-plan, ou conservez les images de l'émulateur.
4. Ne modifiez les paramètres de l'émulateur que si le jeu en a besoin. Pour de nombreux jeux PS2, la page propose des paramètres issus d'une base de données.
5. Choisissez un dossier de destination et cliquez sur **Créer le package**.

La console doit accepter les packages à signature factice, par exemple avec GoldHEN sur la PS4.

| Option | À utiliser pour |
| --- | --- |
| Compresser le package | Un package plus petit. Désactivez cette option si le jeu ne démarre pas |
| Valeur LibCrypt (PS1) | Les jeux PS1 européens avec cette protection contre la copie. Les valeurs connues sont renseignées automatiquement |
| Carte mémoire (PS2) | Vos propres sauvegardes sur les cartes mémoire du jeu |
| Patch écran large (PS2) | Une image en 16:9 pour les jeux qui ont un patch dans la base de données |
| Déchiffrer EBOOT.BIN (PSP) | La plupart des jeux PSP. L'émulateur ne lance que des programmes non chiffrés |

## Émulateurs

Affiche, pour chaque console, les émulateurs et le programme utilisé. PS Multi Tools trouve lui-même les émulateurs installés, ainsi que ceux de l'[archive avec les émulateurs](Installation.md#émulateurs). **Choisir le programme** en définit un autre.

Certains émulateurs ont besoin de fichiers de votre propre console avant de lancer des jeux. **Ajouter un fichier BIOS** copie un BIOS PS1 ou PS2 dans le bon dossier. Le firmware de la PS3 et de la PS Vita est installé la première fois que vous lancez un jeu.
