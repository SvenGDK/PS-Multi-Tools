<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# iPhone et iPad

PS Multi Tools fonctionne sur iPhone, iPhone Duo et iPad sous iOS 17 ou iPadOS 17 et versions ultérieures. L'application propose la plupart des outils du programme pour ordinateur, tous les téléchargements et tous les guides, dans les mêmes 18 langues. Elle n'est pas disponible sur l'App Store. Depuis votre ordinateur, PS Multi Tools l'installe avec votre propre compte Apple, et [Installation](Installation.md#iphone-et-ipad) décrit chaque étape.

![Page d'accueil, outils et téléchargements sur un iPhone](../images/ios-phone.png)

## Premiers pas

- **Accueil** réunit les actions les plus courantes, le bouton pour les fichiers, votre bibliothèque et les consoles.
- **Outils** regroupe tout par usage, **Téléchargements** contient les homebrews, les payloads et les firmwares, **Activité** affiche les tâches en cours et terminées.
- La page d'une console contient son adresse, ses outils, ses téléchargements et ses guides.
- La recherche trouve des outils, des téléchargements et des consoles, par exemple avec « webman », « iso » ou « kstuff ».
- Sur l'écran d'accueil, appuyez longuement sur l'icône de l'application pour ouvrir directement **Envoi des packages**, **Envoi des payloads**, **Fichiers de la console** ou **Partage de jeux**.

Les pages principales se trouvent en bas de l'écran et, sur l'iPhone Duo, sur le côté. À partir d'iPadOS 18, un iPad les affiche en haut ou dans une barre latérale. Les grands écrans, comme celui d'un iPad ou l'écran interne de l'iPhone Duo, utilisent deux colonnes : vos saisies à gauche, la progression et les résultats à droite. Tout ce que vous avez saisi est conservé lorsque vous pliez l'appareil, le faites pivoter ou ouvrez une autre page.

![Page d'accueil et téléchargements sur l'écran interne de l'iPhone Duo](../images/ios-duo.png)

## Autoriser le réseau local

À la première connexion à une console, iOS demande si l'application peut rechercher des appareils sur votre réseau local. Autorisez-la. Sans cette autorisation, l'application ne peut accéder à aucune console.

Vous pouvez modifier votre réponse plus tard dans les réglages d'iOS : **Réglages > Confidentialité et sécurité > Réseau local > PS Multi Tools**.

## Envoi des packages

L'outil [Envoi de PKG](PS5.md#envoi-de-pkg) installe des jeux, des mises à jour et des extensions sur une PS4 ou une PS5. L'appareil et la console doivent utiliser le même réseau.

1. Lancez un installateur sur la console, par exemple Remote Package Installer sur la PS4 ou etaHEN sur la PS5. Le [tableau](PS5.md#envoi-de-pkg) les présente tous.
2. Ouvrez **Envoi des packages** et saisissez une seule fois l'adresse de la console. Le bouton avec l'antenne parabolique la trouve pour vous.
3. Touchez **Ajouter des fichiers** et choisissez des packages sur l'appareil, sur une clé USB ou dans le cloud. Vous pouvez aussi partager des packages avec PS Multi Tools depuis l'app Fichiers.
4. Lancez l'envoi avec **Envoyer**.

La console télécharge les packages depuis l'appareil. Restez connecté au réseau et laissez l'application ouverte jusqu'à ce que la page affiche **Envoyé**, car iOS peut mettre le transfert en pause en arrière-plan.

## Ouvrir un fichier

| Depuis | Comment |
| --- | --- |
| PS Multi Tools | **Ouvrir un fichier** ou **Ouvrir le dossier** sur la page d'accueil |
| L'app Fichiers ou une autre application | **Partager** ou **Ouvrir dans**, puis **PS Multi Tools** |
| Une deuxième fenêtre à l'écran | Faites glisser les fichiers dans la fenêtre de PS Multi Tools |

L'application analyse le contenu du fichier et ouvre l'outil adapté. Si plusieurs outils conviennent, vous en choisissez un.

iOS ne donne à l'application que les fichiers que vous choisissez, et non ceux qui se trouvent à côté. Choisissez le dossier entier lorsqu'un outil a besoin de plusieurs fichiers ou modifie leurs noms. Un fichier CUE, par exemple, a besoin de ses fichiers BIN : choisissez-les tous ensemble ou ouvrez leur dossier.

## Emplacement des fichiers

- Les nouveaux fichiers sont enregistrés dans l'app Fichiers : **Sur mon iPhone > PS Multi Tools** ou, sur un iPad, **Sur mon iPad > PS Multi Tools**. **Paramètres > Fichiers** permet de changer de dossier, par exemple pour utiliser une clé USB, un partage réseau ou iCloud Drive.
- Chaque résultat comporte des boutons pour ouvrir le dossier, partager le fichier et l'ouvrir avec un autre outil.
- L'application ne voit que les fichiers et les dossiers que vous choisissez. Elle mémorise les dossiers de la bibliothèque et du serveur réseau jusqu'à ce que vous les retiriez.
- Avant de remplacer un fichier, un outil vous demande confirmation.
- iOS supprime le dossier **PS Multi Tools** en même temps que l'application. Déplacez les fichiers que vous voulez conserver avant de supprimer l'application. Ce n'est pas nécessaire pour une nouvelle version : [installez-la par-dessus l'ancienne](Installation.md#renouveler-ou-mettre-à-jour-lapplication).

## Bibliothèque

La bibliothèque réunit les jeux, les packages et les images disque de toutes les consoles, avec les jaquettes, les ID, les versions et les tailles. Touchez **Ajouter un dossier** et choisissez un dossier sur l'appareil, sur une clé USB ou sur un partage réseau. L'application lit aussi ses sous-dossiers.

- Les boutons en haut filtrent par console et par groupe, le champ filtre par titre ou par ID.
- Touchez une jaquette pour afficher les détails et les outils adaptés, par exemple Envoi de PKG.
- Dans les détails, **Ouvrir avec** transmet un jeu PS1, PS2 ou PSP à une autre application, par exemple un émulateur.
- Les titres des jeux PS1 et PS2 proviennent des fichiers `ps1ids.txt` et `ps2ids.txt`. Si **Paramètres > Listes de titres** n'indique aucun nombre de jeux pour ces fichiers, ajoutez-y les vôtres. La version complète du programme pour ordinateur les contient dans son dossier `Tools`.

## Tâches

Les transferts, les téléchargements et les conversions continuent lorsque vous quittez la page. Si vous ouvrez une autre application, la suite dépend de la version d'iOS :

| Version | Ce qui se passe |
| --- | --- |
| iOS 26 et versions ultérieures | La tâche continue. iOS affiche sa progression et vous permet de l'arrêter |
| iOS 17 et 18 | iOS met l'application en pause au bout d'environ une demi-minute. La tâche reprend lorsque vous rouvrez l'application |

L'application garde l'écran allumé pendant qu'une tâche est en cours, car iOS la met en pause peu après l'extinction de l'écran. iOS peut aussi mettre une tâche en pause pour économiser de l'énergie. Un message vous en informe, et la tâche reprend lorsque vous ouvrez l'application. Si une console ou un serveur a fermé la connexion entre-temps, touchez **Réessayer** : les téléchargements reprennent là où ils se sont arrêtés.

L'application enregistre chaque erreur dans un fichier journal. **Paramètres > À propos de PS Multi Tools > Fichiers journaux** permet de le partager pour [signaler un problème](Troubleshooting.md#signaler-un-problème).

## Outils

Les liens mènent à la description de chaque outil. Les étapes sont les mêmes que sur un ordinateur. Les vidéos WebM, par exemple celles que la PS5 enregistre, nécessitent iOS 17.4 ou version ultérieure.

### Connexion à la console

| Outil | Consoles | Fonction |
| --- | --- | --- |
| [Rechercher des consoles](Tools-for-all-consoles.md#rechercher-des-consoles) | PS3, PS4, PS5 | Parcourt le réseau et enregistre les adresses pour tous les outils |
| [Envoi de PKG](PS5.md#envoi-de-pkg) | PS4, PS5 | Installe des packages par le réseau |
| [Envoi de payloads](PS5.md#envoi-de-payloads) | PS4, PS5 | Envoie des payloads, ainsi que des jeux PS2 au loader mast1c0re |
| [Explorateur FTP](Tools-for-all-consoles.md#explorateur-ftp) | PS3, PS4, PS5 | Copie, renomme et supprime des fichiers sur la console |
| [Captures d'écran et vidéos](Tools-for-all-consoles.md#captures-décran-et-vidéos) | PS4, PS5 | Les copie sur l'appareil ou dans votre photothèque et enregistre les images HDR en JPG |
| [Partage avec la PS3](PS3.md#partage-avec-la-ps3) | PS3 | Permet à la PS3 de lancer les backups de l'appareil tant que l'application est ouverte |
| [webMAN MOD](PS3.md#webman-mod) | PS3 | Lance et éjecte des jeux, installe des packages, ouvre l'interface web |
| [Infos console et actions rapides](PS5.md#outils-pour-la-console) | PS5 | Lit les versions et les températures, désactive et active kstuff |
| [Vérification des ports](PS5.md#outils-pour-la-console) | PS5 | Indique quels services répondent |
| [Journal du noyau](PS5.md#outils-pour-la-console) | PS5 | Affiche le journal en direct, avec des filtres |
| [Dump par FTP](PS5.md#outils-pour-la-console) | PS5 | Copie le jeu en cours, un disque, n'importe quel dossier ou des bibliothèques système |
| [Gestionnaire de homebrews](PS5.md#gestionnaire-de-homebrews) | PS5 | Installe et modifie les homebrews du payload websrv |
| [Gestionnaire de notifications](PS5.md#fonctions-qui-modifient-des-bases-de-données) | PS5 | Ajoute des raccourcis aux notifications |
| [Paramètres etaHEN](PS5.md#outils-pour-la-console) | PS5 | Modifie les paramètres d'etaHEN |
| [Bloquer les mises à jour d'applications](PS5.md#fonctions-qui-modifient-des-bases-de-données) | PS5 | Empêche la PS5 de demander la mise à jour d'une application |
| [Boîte à outils YouTube](PS5.md#outils-pour-la-console) | PS5 | Fichier de données, mise à jour par USB, installation et payloads pour Y2JB |
| [Installation du navigateur web](PS5.md#fonctions-qui-modifient-des-bases-de-données) | PS5 | Place le navigateur web sur l'écran d'accueil |
| [Déchiffreur SELF](PS5.md#déchiffreur-self) | PS5 | Envoie un payload de déchiffrement et affiche ses messages |
| [Compilation de payloads](PS5.md#compilation-de-payloads) | PS5 | Compile deux payloads avec vos paramètres sur GitHub |

### Packages

| Outil | Consoles | Fonction |
| --- | --- | --- |
| [Infos sur le package](Tools-for-all-consoles.md#infos-sur-le-package) | Toutes | Affiche le titre, les versions, les images, les fichiers et les trophées |
| [Fusionner des packages divisés](PS5.md#fusionner-des-packages-divisés) | PS4, PS5 | Réunit les parties d'un jeu ou d'une mise à jour |
| [Créer un package PS5](PS5.md#créer-un-package-ps5) | PS5 | Transforme le dossier d'une application en package à signature factice |
| [Raccourci pour l'écran d'accueil](PS5.md#raccourci-pour-lécran-daccueil) | PS5 | Crée un package qui ouvre une page web ou une application |
| [Visionneuse de packages PS5](PS5.md#visionneuse-de-packages-ps5) | PS5 | Affiche le contenu d'un package et en enregistre certaines parties |
| [Extraire un package PS5](PS5.md#extraire-un-package-ps5) | PS5 | Extrait les packages à signature factice, et les autres avec leur code d'accès |
| [Vérifier un package PS5](PS5.md#vérifier-un-package-ps5) | PS5 | Indique si kstuff accepte un package |
| [Vérifier une application PS5](PS5.md#vérifier-une-application-ps5) | PS5 | Indique ce qui empêche une application de démarrer |
| [Backup de disque PS5](PS5.md#backup-de-disque-ps5) | PS5 | Assemble les parties d'un disque en un seul package |
| [Mises à jour de jeux](PS5.md#mises-à-jour-de-jeux) | PS5 | Trouve, télécharge et fusionne les mises à jour officielles |
| [Extracteur de packages PS4](PS4.md#extracteur-de-packages-ps4) | PS4 | Extrait les packages à signature factice, et les autres avec leur code d'accès |
| [Détails du Store](PS4.md#détails-du-store) | PS4 | Affiche la fiche Store d'un package |
| [Extracteur de packages PS3 et PSP](PS3.md#extracteur-de-packages-ps3-et-psp) | PS3, PSP | Extrait tous les fichiers |
| [Extracteur de packages PS Vita](PS-Vita.md#extracteur-de-packages-ps-vita) | PS Vita | Extrait les jeux, les mises à jour, les extensions et les thèmes |
| [Créateur de PBP](PSP.md#créateur-de-pbp) | PSP | Sépare un fichier PBP en ses différentes parties et en crée un nouveau |
| [Archives PAK et packages STAR](PS2.md#archives-pak-et-packages-star) | PS2, PSX | Les affiche, les extrait et en crée |

### Images disque et éditeurs

| Outil | Consoles | Fonction |
| --- | --- | --- |
| [Convertisseur BIN/CUE](PS1.md#convertisseur-bincue) | PS1, PS2 | Convertit en ISO et WAV, fusionne et sépare des pistes |
| [Convertisseur POPS](PS1.md#convertisseur-pops) | PS1, PS2 | Convertit des images PS1 en fichiers VCD, et inversement |
| [Convertisseur CSO](PSP.md#convertisseur-cso) | PSP | Compresse des images en CSO ou ZSO, et inversement |
| [Patcheur ESR](PS2.md#patcheur-esr) | PS2 | Prépare des images de DVD pour ESR |
| [Outils ISO PS3](PS3.md#outils-iso-ps3) | PS3 | Crée, extrait, patche, divise, assemble et déchiffre des images |
| [Éditeur PARAM.SFO](Tools-for-all-consoles.md#éditeur-paramsfo) | PS3, PS4, PSP, PS Vita | Crée et modifie des fichiers PARAM.SFO |
| [Éditeur param.json et éditeur manifest.json](PS5.md#éditeur-paramjson-et-éditeur-manifestjson) | PS5 | Crée et modifie ces deux fichiers |
| [Convertisseur de codes de triche](PS2.md#convertisseur-de-codes-de-triche) | PS2 | Convertit des codes de triche PNACH en codes RAW, et inversement |

### Fichiers et fichiers système

| Outil | Consoles | Fonction |
| --- | --- | --- |
| [Renommer des backups](Tools-for-all-consoles.md#renommer-des-backups) | Toutes | Renomme des dossiers, des packages et des images d'après un modèle |
| [Médias des jeux](PS5.md#médias-des-jeux) | PS5 | Affiche et lit les vidéos, les sons, les images et les polices d'un jeu |
| [Sons AT9](PS5.md#convertisseur-at9) | PS4, PS5 | Lit des fichiers AT9 et les enregistre en WAV |
| [Fichiers de ressources (RCO)](PS5.md#fichiers-de-ressources-rco) | PS4, PS5, PS Vita | Affiche et enregistre des images, des sons et des textes |
| [Cartes mémoire](PS2.md#cartes-mémoire) | PS2 | Ouvre, crée et modifie des images de cartes mémoire |
| [Backport](PS5.md#backport) | PS5 | Abaisse la version du SDK pour qu'un jeu démarre sur un firmware plus ancien |
| [Signature factice de programmes](PS5.md#signature-factice-de-programmes) | PS5 | Signe des programmes déchiffrés pour les homebrew enablers |
| [Patcheur de bibliothèques](PS5.md#patcheur-de-bibliothèques) | PS5 | Applique et crée des patchs BPS |
| [Extracteur de PUP](PS4.md#extracteur-de-pup) | PS4, PS5 | Sépare une mise à jour déchiffrée en ses différentes parties |
| [Extracteur de firmware PS3, Réparation de TAR et Analyseur SELF](PS3.md#autres-outils) | PS3 | Extrait les mises à jour, corrige les archives TAR, affiche l'en-tête des programmes |

## Fonctions réservées au programme pour ordinateur

| Fonction | Raison |
| --- | --- |
| Écriture sur clé USB | L'outil écrit sur la clé USB elle-même. iOS ne permet aux applications que d'utiliser les fichiers d'une clé USB. L'[application Android](Android.md) propose cet outil |
| Gravure de disques | iOS n'a pas de fonctions pour les lecteurs de disques |
| Disque dur et menu de la PSX | Ces outils ont besoin d'un accès direct au disque dur. iOS ne le donne pas aux applications |
| PPPwn | L'outil envoie des trames Ethernet. iOS ne le permet pas aux applications |
| Émulateurs | PS Multi Tools lance des émulateurs pour ordinateur. Dans la bibliothèque de l'application, **Ouvrir avec** transmet un jeu PS1, PS2 ou PSP à une application d'émulation |
| Éditeur de projets de packages | Un projet GP5 décrit les dossiers d'un ordinateur |
| Packages PS Classics | Ils nécessitent des fichiers d'émulateur que seule la version complète pour ordinateur contient |
| Créateur de KELF, outils CoreOS, fichiers de ressources de la PS3, contenu PFS de la PS Vita, convertisseur PBP et ISO | Ces outils lancent d'autres programmes. iOS ne le permet pas aux applications |
| Création de sons AT9 | L'encodeur est un programme Windows. L'application lit les fichiers AT9 et les convertit en WAV |
| Adaptateur pour cartes mémoire de la PS3 | iOS ne permet pas à l'application de communiquer avec des appareils USB. L'application fonctionne avec des images de cartes mémoire |
| Extraction d'archives RAR | La licence du code RAR n'est pas compatible avec celle de l'application |
| Musique, arrière-plans et exportation de la liste dans la bibliothèque, backups sur la console | La bibliothèque de l'application affiche les fichiers de votre appareil et reste simple pour les petits écrans |
