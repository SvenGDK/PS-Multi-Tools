<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# PS5

De nombreuses fonctions ont besoin d'un service sur la console, par exemple d'un serveur FTP ou d'un loader ELF. [Connecter une console](Connect-a-console.md) explique quel payload fournit quel service.

## Bibliothèque

Ajoutez un dossier contenant des backups. La bibliothèque trouve les jeux et les applications extraits, les packages (à signature factice, debug, officiels, de métadonnées et divisés) et les titres PS4. Les filtres séparent les jeux, les applications, les mises à jour, les extensions et les homebrews.

**Charger depuis la console** lit par FTP les titres de la PS5 : sur le disque interne, le SSD M.2 et les clés USB.

| Backup | Actions |
| --- | --- |
| Dossier sur cet ordinateur | Envoyer vers la console, modifier `param.json`, changer le titre, les versions, l'icône, l'arrière-plan et la musique, changer le type, créer un package, signer les programmes, backporter |
| Package | Envoyer vers la console, extraire, afficher les détails, fusionner les parties, rechercher des mises à jour |
| Titre sur la console | Lancer, copier sur cet ordinateur, déplacer vers un autre espace de stockage, modifier, calculer la taille, supprimer |

Si un envoi ou une copie s'interrompt, l'opération reprend là où elle s'est arrêtée. Avant une suppression sur la console, une question indique le nom du dossier. Les déplacements entre les espaces de stockage de la console passent par cet ordinateur, car le FTP ne permet pas de copier de l'un à l'autre.

**Lancer sur la console** nécessite le payload `websrv` et le programme `dump_runner.elf`. PS Multi Tools demande ce fichier s'il manque sur la console.

## Éditeurs

### Éditeur param.json et éditeur manifest.json

1. Ouvrez un fichier depuis cet ordinateur, depuis la console ou depuis un package, ou créez-en un nouveau.
2. **Valeurs** affiche chaque valeur connue avec sa signification, classée par groupe. **Ajouter** insère dans le fichier une valeur qui manque, la croix en retire une.
3. **Texte** affiche le fichier tel qu'il est écrit.
4. **Enregistrer** vérifie le fichier et le réécrit à son emplacement d'origine. Les valeurs que l'éditeur ne connaît pas restent inchangées.

Les fichiers qui font partie d'un package sont en lecture seule.

## Envoi de fichiers

### Envoi de payloads

Envoie des payloads (ELF, BIN, JAR, JS, LUA) à une PS4 ou une PS5. Les fichiers d'une liste sont envoyés l'un après l'autre, avec une pause entre eux si vous en définissez une. La liste est conservée pour la prochaine fois. Sur la PS4, GoldHEN désactive son BinLoader après chaque payload. La page attend alors que vous l'ayez réactivé.

L'onglet **Jeu PS2** envoie une image disque au loader de jeux réseau de mast1c0re. La console charge d'abord le loader, puis l'image et, si vous en avez un, un fichier de configuration.

### Envoi de PKG

Installe des packages sur une PS4 ou une PS5 par le réseau. La console les télécharge depuis un petit serveur web intégré à PS Multi Tools, ou directement depuis une adresse web.

1. Choisissez la console et vérifiez son adresse.
2. Lancez sur la console l'un des installateurs du tableau.
3. Ajoutez les packages : avec **Ajouter des fichiers**, en déposant des fichiers et des dossiers sur la page, ou avec **Ajouter une adresse** pour un fichier sur Internet.
4. Lancez l'envoi avec **Envoyer**.

| Installateur | Console | À faire sur la console |
| --- | --- | --- |
| Remote Package Installer | PS4 | Ouvrez l'application et laissez-la ouverte. C'est le seul installateur qui indique sa progression et peut se mettre en pause |
| GoldHEN (BinLoader Server) | PS4 | Activez « BinLoader Server » dans les paramètres de GoldHEN. PS Multi Tools lui envoie un petit installateur |
| etaHEN | PS5 | Activez le Direct Package Installer (V1 ou V2) dans la toolbox etaHEN, sous **Services** |
| Récepteur pkg-sender | PS5 | Rien, si un loader ELF est actif. PS Multi Tools y démarre le récepteur après confirmation. Il reste actif jusqu'au redémarrage de la PS5 |
| ezRemote | PS5 | Lancez son installateur de packages |

**Vérifier l'installateur** demande à la console quels installateurs répondent, sans rien envoyer.

- PS Multi Tools met les packages d'un jeu dans le bon ordre : d'abord le jeu, puis la mise à jour, puis les extensions.
- Ajoutez en même temps toutes les parties d'un package divisé (`name_0.pkg`, `name_1.pkg`, `name_sc.pkg`). La console les reçoit comme un seul fichier, et vous n'avez pas besoin de les fusionner auparavant.
- Si l'envoi d'un package échoue, les autres continuent. Le bouton **Réessayer** l'envoie à nouveau.
- Restez connecté au réseau jusqu'à ce qu'un package affiche **Envoyé**. Les notifications de la console indiquent la fin de l'installation.
- Si le pare-feu bloque la console, le menu **Pare-feu** ajoute une règle après confirmation et permet de la retirer.
- **Options** contient l'adresse de cet ordinateur, le port du serveur web et une option pour les consoles sans accès à Internet : avec elle, PS Multi Tools télécharge lui-même les packages depuis les adresses web et les transmet.

### Gestionnaire de homebrews

Installe des homebrews pour le payload `websrv`, modifie leur `homebrew.js` et les lance.

## Outils pour la console

| Outil | Fonction |
| --- | --- |
| Infos console et actions rapides | Lit le modèle, les versions, les températures et les données du disque, active et désactive kstuff, efface l'historique des erreurs |
| Vérification des ports | Indique quels services répondent |
| Journal du noyau | Affiche le journal en direct, avec des filtres et des mots en couleur |
| Dump par FTP | Copie le jeu en cours avec ses métadonnées, un disque, n'importe quel dossier, des programmes déchiffrés ou des bibliothèques système |
| Explorateur FTP | Voir [Outils pour toutes les consoles](Tools-for-all-consoles.md#explorateur-ftp) |
| Gestionnaire de notifications | Ajoute des raccourcis aux notifications, par exemple vers les paramètres de debug |
| Paramètres etaHEN | Modifie les paramètres d'etaHEN |
| Bloquer les mises à jour d'applications | Empêche la console de demander la mise à jour d'une application |
| Boîte à outils YouTube | Fichier de données, mise à jour par USB et installation pour Y2JB |
| Installation du navigateur web | Place le navigateur web caché sur l'écran d'accueil |
| Raccourci pour l'écran d'accueil | Crée un package qui ouvre une page web ou une application |

### Fonctions qui modifient des bases de données

**Gestionnaire de notifications**, **Bloquer les mises à jour d'applications** et **Installation du navigateur web** modifient des bases de données du système de la PS5. Ces fichiers sont utilisés pendant que la console fonctionne. Une base de données endommagée peut amener la console à supprimer des packages installés et des données sauvegardées.

PS Multi Tools réduit ce risque : il enregistre d'abord l'original sur cet ordinateur, vérifie le nouveau fichier, le relit après l'envoi et restaure l'original s'il y a une différence. Respectez tout de même ces règles :

1. Faites une copie de sécurité de vos données sauvegardées avant la première modification.
2. Fermez tous les jeux et attendez la fin des installations en cours.
3. Ouvrez les Paramètres de la PS5 et restez-y jusqu'à ce que la fonction soit terminée.
4. Redémarrez la console lorsque la page le demande.

**Restaurer une copie de sécurité** rétablit chaque original enregistré. Les copies de sécurité se trouvent dans le dossier `Backups`, à côté des paramètres du programme. **Paramètres > Ouvrir le dossier des paramètres** l'affiche.

## Mises à jour de jeux

**Mises à jour de jeux** trouve les mises à jour officielles d'un jeu sur prosperopatches.com d'après son ID de titre. Toutes les parties numérotées et le fichier `SC` forment une seule mise à jour. Les parties sont regroupées dans la liste **Téléchargements**. Lorsqu'elles sont toutes là, **Fusionner** les réunit en un seul package.

## Packages

### Créer un package PS5

Transforme une application extraite ou un projet GP5 en package à signature factice (`fPKG`). Pour l'installer et le lancer, la console a besoin d'un homebrew enabler avec `kstuff`.

1. Choisissez le dossier de l'application. Il doit contenir `eboot.bin` et `sce_sys/param.json`.
2. Choisissez où enregistrer le package.
3. Cliquez sur **Créer un package**.

Tous les programmes reçoivent leur signature lors de leur ajout au package. Les fichiers du dossier restent inchangés. Les programmes chiffrés ne peuvent pas démarrer. Les dumps en contiennent souvent des copies lisibles dans le dossier `decrypted`, et le package reçoit ces copies à la place. Le journal les indique.

| Option | Signification |
| --- | --- |
| Code d'accès | Chiffre les fichiers réseau et la licence du package. On utilise généralement 32 zéros |
| Créer avec | **PS Multi Tools** n'a besoin d'aucun autre programme. **Outils de publication** utilise votre propre `prospero-pub-cmd.exe`. Ses packages sont chiffrés et destinés uniquement aux consoles de développement, `kstuff` les refuse |
| Compresser les fichiers | Un package plus petit, comme avec les outils de publication. La création prend plus de temps |

PS Multi Tools place tous les fichiers dans un seul chunk. Les projets avec plusieurs chunks ont besoin des outils de publication.

Avant même la création, la page indique les programmes qui ne peuvent pas démarrer.

### Vérifier un package PS5

Indique si `kstuff` accepte un package, si l'application qu'il contient peut démarrer et si le fichier est endommagé. La réponse se trouve en haut, avec les différents résultats en dessous. Le journal contient tous les détails.

| Réponse | Que faire |
| --- | --- |
| kstuff accepte ce package | Installez-le |
| kstuff accepte ce package, mais son application ne peut pas démarrer | Les lignes en dessous indiquent les programmes. Créez à nouveau le package avec des programmes lisibles |
| kstuff refuse ce package | Créez-le à nouveau avec PS Multi Tools. Les packages des outils de publication ne fonctionnent que sur les consoles de développement |
| Le package provient du Store | Seule une console disposant de sa licence peut l'utiliser |
| Le package est endommagé | Téléchargez-le ou copiez-le à nouveau |
| C'est une partie d'un package divisé | Fusionnez d'abord les parties |

**Vérifier l'intégrité** lit le fichier en entier et le compare à ses sommes de contrôle. Les fichiers de jeu des packages du Store sont chiffrés, seule une console peut donc les vérifier.

**ID de contenu attendu** concerne les mises à jour. Elles doivent avoir l'ID de contenu du jeu installé.

### Vérifier une application PS5

Indique ce qui empêche l'application ou le jeu d'un dossier de démarrer. Utilisez cet outil avant de créer un package ou de copier le dossier sur la console. Il ne fait que lire les fichiers.

| Ligne | Signification |
| --- | --- |
| Chiffré | Ces programmes proviennent d'un disque ou du Store. Il en faut des copies lisibles, voir [Programmes et bibliothèques](#programmes-et-bibliothèques). Si un dump les contient dans le dossier `decrypted`, le package les reçoit |
| Non signé | Ces programmes sont signés lors de la création d'un package. Pour les lancer depuis le dossier, utilisez [Signature factice de programmes](#signature-factice-de-programmes) |
| eboot.bin | Le programme de l'application manque, ou le fichier est d'un autre type |
| param.json, param.sfo | La console a besoin de `param.json`. Elle ne lance pas les applications avec un `param.sfo` |

La vérification ne peut pas connaître votre console. Comparez son logiciel système au firmware que la page indique pour l'application. Pour une console dont le logiciel système est plus ancien, il faut un [backport](#backport).

### Backup de disque PS5

Le jeu d'un disque PS5 est un package en plusieurs parties. Le dossier `app/PPSA00000` contient `app_0.pkg` et `app_sc.pkg`, la liste `app.json` et les sommes de contrôle `app.crc`. Cette page assemble les parties en un seul package et compare au passage l'ensemble aux sommes de contrôle.

1. Choisissez le lecteur contenant le disque, ou une copie du disque. **Dump par FTP** peut copier un disque depuis la console.
2. Choisissez où enregistrer le package.
3. Cliquez sur **Assembler**.

**Vérifier seulement** n'écrit aucun package et indique chaque fichier endommagé. Copiez à nouveau un tel fichier depuis le disque.

De nombreux lecteurs Blu-ray d'ordinateur ne peuvent pas lire les disques PS5. Les jeux d'un disque sont chiffrés comme ceux du Store : les images et les détails peuvent être extraits, mais seule une console avec une licence peut utiliser le package.

### Extraire un package PS5

Extrait les packages à signature factice. Leur code d'accès n'est nécessaire que pour les fichiers réseau et les licences. Pour les packages des outils de publication, il est nécessaire pour tous les fichiers. Pour les packages du Store, seuls les images et les détails peuvent être enregistrés, car les fichiers de jeu sont chiffrés avec une clé que seule une console possède.

### Visionneuse de packages PS5

Affiche le titre, les images, `param.json`, les tables et les fichiers d'un package, et enregistre des parties individuelles.

### Éditeur de projets de packages

Crée et modifie des projets GP5. Ajoutez des fichiers et des dossiers ou reprenez un dossier d'application complet, définissez le code d'accès et le chunk de chaque fichier, puis créez le package. Une extension peut avoir une clé que son jeu demande. Pour toutes les autres extensions, des zéros conviennent.

### Raccourci pour l'écran d'accueil

Crée une petite application pour l'écran d'accueil. Elle ouvre une page web, un homebrew de `websrv`, une page du système telle que les paramètres de debug, ou n'importe quelle adresse. Choisissez le titre, l'icône, l'arrière-plan et la musique. L'image à gauche montre le résultat. Chaque raccourci sur la console doit avoir son propre ID de contenu.

### Fusionner des packages divisés

Les jeux et les mises à jour du Store sont livrés en plusieurs parties : `name_0.pkg`, `name_1.pkg` et `name_sc.pkg`. Certaines mises à jour n'ont que deux fichiers, `name.pkg` et `name_sc.pkg`. Choisissez le dossier contenant toutes les parties et cliquez sur **Fusionner**.

## Programmes et bibliothèques

Ces fonctions s'utilisent avec des programmes déchiffrés. Les payloads de déchiffrement se trouvent dans l'onglet **Téléchargements**.

### Déchiffreur SELF

Envoie un payload de déchiffrement à la console et affiche ses messages. Le payload enregistre les fichiers déchiffrés sur la console ou sur une clé USB.

### Backport

Abaisse la version du SDK dans les programmes déchiffrés pour qu'un jeu démarre sur un firmware plus ancien. Choisissez le dossier du jeu et le firmware de votre console. L'option **Patcher les bibliothèques système et les enregistrer avec une signature factice dans fakelib** prend aussi les bibliothèques dont ces jeux ont besoin, les modifie avec les patchs de `Tools/PS5/patches` et les place dans le dossier `fakelib`.

### Signature factice de programmes

Signe tous les programmes déchiffrés d'un dossier pour les consoles avec un homebrew enabler. Cet outil est destiné aux jeux qui démarrent depuis un dossier. Les packages n'en ont pas besoin, car leurs programmes sont toujours signés. Les originaux sont conservés avec l'extension `.esbak`. **Restaurer les originaux** les remet en place.

### Patcheur de bibliothèques

Applique et crée des patchs BPS. La page affiche les sommes de contrôle de la bibliothèque, ainsi que la console et la version pour lesquelles le patch a été créé.

### Compilation de payloads

Compile le déchiffreur SELF et le payload **Titres des applications** avec vos propres paramètres. La compilation s'exécute sur GitHub dans votre propre dépôt, qui doit contenir le code source et le workflow de ces payloads. La page a besoin d'un jeton d'accès avec les droits sur le contenu et les actions de ce dépôt. Ce jeton n'est envoyé qu'à GitHub et est oublié à la fermeture du programme.

## Sons, images et ressources

### Médias des jeux

Affiche et lit les vidéos, les sons, les images et les polices d'un jeu extrait et les enregistre dans des formats courants.

### Convertisseur AT9

Lit des sons AT9 et les enregistre en WAV. Pour créer des fichiers AT9, par exemple pour la musique d'un raccourci, il faut votre propre `at9tool.exe`.

### Fichiers de ressources (RCO)

Ouvre les fichiers de ressources des applications système de la PS Vita, de la PS4 et de la PS5, même directement depuis une PS5. Vous pouvez afficher et enregistrer les images, les sons et les textes.
