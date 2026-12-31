<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# Nouveautés de la version 17

## Version 17.1

### Nouveau

- Une [application pour iPhone et iPad](iOS.md) apporte la plupart des outils, tous les téléchargements et tous les guides sous iOS 17 et versions ultérieures. Elle est aussi adaptée à l'iPhone Duo. L'application n'est pas disponible sur l'App Store : vous [l'installez avec votre propre compte Apple](Installation.md#iphone-et-ipad).
- Une [application pour Android](Android.md) les apporte sur les téléphones, les appareils pliables et les tablettes sous Android 8 et versions ultérieures.
- PS Multi Tools [installe ces applications](Tools-for-all-consoles.md#application-pour-téléphone-et-tablette) sur votre appareil. Il signe l'application pour iPhone et iPad avec votre compte Apple, vous n'avez donc besoin d'aucun autre programme. Pour les appareils Android, un câble ou un code QR suffit.
- L'outil [Envoi de PKG](PS5.md#envoi-de-pkg) installe aussi des packages sur une PS4. Il fonctionne avec Remote Package Installer, GoldHEN, etaHEN, ezRemote et le récepteur de pkg-sender. Il envoie plusieurs packages à la suite et assemble au passage les packages divisés.
- L'outil [Rechercher des consoles](Tools-for-all-consoles.md#rechercher-des-consoles) trouve une PS3, une PS4 ou une PS5 sur votre réseau et renseigne son adresse.
- L'outil [Captures d'écran et vidéos](Tools-for-all-consoles.md#captures-décran-et-vidéos) copie vos captures depuis une PS4 ou une PS5 et convertit les captures d'écran HDR en JPG.
- PS Multi Tools affiche les images JPEG XR (`.jxr`).
- Tous les guides sont disponibles en 18 langues, dans ce dépôt et sur [psmulti.tools](https://psmulti.tools).
- Les scripts d'installation pour Linux et FreeBSD affichent leurs messages dans la langue de votre système.

### Problèmes corrigés

PS5 et PS4 :

- La bibliothèque PS5 ouvre **Autres actions** pour les dossiers de jeu. Auparavant, le programme se fermait à cet endroit. [moisesbueno](https://github.com/moisesbueno) a trouvé ce problème et envoyé un correctif.
- **Créer un package PS5** intègre tous les fichiers d'un dossier. Auparavant, les fichiers situés à côté d'un programme manquaient dans le package si une copie lisible de ce programme se trouvait dans le dossier `decrypted`.
- **Extraire un package PS5** lit une forme supplémentaire de fichiers compressés, que les packages d'autres outils peuvent contenir.
- **Vérifier un package PS5** affiche aussi son rapport lorsque l'ID de contenu du package est endommagé.
- **Fusionner des packages divisés** trouve tous les autres packages d'un dossier lorsque l'un d'eux est endommagé, et reconnaît toute dernière partie incomplète.
- **Mises à jour de jeux** et **Fusionner des packages divisés** assemblent aussi les mises à jour qui n'ont que deux fichiers, par exemple celle de YouTube.
- La bibliothèque PS5 et **Renommer des backups** gardent ensemble les deux fichiers d'une telle mise à jour.
- **Mises à jour de jeux** redemande votre accord lorsqu'un serveur présente un autre certificat que celui que vous avez accepté.
- Le **Gestionnaire de homebrews** lit et enregistre des chemins tels que `${window.workingDir}/media` dans `homebrew.js`. Il affiche aussi les variables d'environnement des scripts qui les nomment `ENV`. Les ROM et les fichiers multimédias peuvent se trouver en dehors du dossier du homebrew, par exemple dans `/mnt/usb0/roms`. Les commentaires dans les arguments n'endommagent plus le script lorsque vous l'enregistrez.
- L'**Éditeur param.json** et l'**Éditeur manifest.json** vous indiquent quoi faire lorsqu'un fichier contient un texte à la place d'une liste. Ils demandent confirmation avant qu'un nouveau fichier n'en remplace un autre.
- Le **Journal du noyau** ne filtre que d'après le texte visible. Les numéros de priorité masqués ne comptent plus.
- **Compilation de payloads** patiente lorsque GitHub connaît une brève perturbation. Auparavant, l'outil signalait une erreur alors que la compilation continuait.
- L'**Extracteur de PUP** signale chaque partie dont la somme de contrôle est incorrecte.
- **Fichiers de ressources (RCO)** signale les éléments endommagés et les ignore. Auparavant, l'outil enregistrait leurs octets compressés sans message.

Autres consoles :

- Les **Outils ISO PS3** signalent une partie manquante d'un fichier divisé lorsque vous créez une image ou assemblez ses parties. Auparavant, la nouvelle image était incomplète, sans aucun message.
- Les **Outils ISO PS3** déchiffrent les images sans le programme ps3dec. Sous Windows, celui-ci endommageait certains secteurs en dehors des zones chiffrées. La page affiche désormais la progression et détecte une clé incorrecte avant d'écrire l'image.
- Les **Outils ISO PS3** suppriment les anciennes parties ou l'ancien fichier complet lorsqu'ils extraient un fichier du même nom. Auparavant, d'anciens et de nouveaux morceaux se mélangeaient. Une nouvelle image ne contient plus deux fichiers du même nom.
- **Réparation de TAR** écrit le même propriétaire que dans les archives de Sony. Auparavant, l'ID d'utilisateur était incorrect.
- **webMAN MOD** n'affiche plus les températures d'une autre console sous une nouvelle adresse.
- Le **Convertisseur BIN/CUE** vous prévient lorsque ses options ne correspondent à aucune piste d'un disque, puis passe au disque suivant.
- Le **Convertisseur BIN/CUE** et le **Convertisseur POPS** traitent un fichier CUE et les fichiers BIN voisins comme un seul disque lorsque vous les ajoutez ensemble. Auparavant, chaque fichier devenait une tâche distincte.
- Le **Convertisseur CSO** choisit le bon sens de conversion lorsque vous déposez un fichier sur la page.
- **Cartes mémoire** calcule et libère correctement l'espace des cartes endommagées lorsque deux éléments mènent au même dossier. Les noms avec un espace au début ou à la fin mènent au bon fichier.
- L'**Explorateur FTP** conserve les espaces à la fin d'un nom. La suppression de `/data/a ` ne touche plus à `/data/a`. Renommer un fichier n'en écrase jamais un autre.
- Les images DAX, les disques UDF, les archives PAK et les fichiers CUE endommagés donnent lieu à un message clair.

Toutes les pages :

- Un fichier que vous déposez deux fois sur une liste ne retire plus les autres fichiers de la liste.
- Un message clair s'affiche lorsqu'un dossier porte déjà le nom d'un nouveau fichier.
- Les champs pour les fichiers et les dossiers acceptent les chemins qui se terminent par un espace, ce qui est important sous Linux et macOS.
- Les bibliothèques affichent les jaquettes dès que vous les activez dans les paramètres.
- Le bouton **Tester**, à côté de l'adresse d'une console, n'affiche la réponse que pour l'adresse visible.

## Nouveautés de la version 17.0

- Une seule fenêtre avec une barre latérale au lieu de nombreuses fenêtres séparées. Chaque console réunit sur une page sa bibliothèque, ses outils, ses téléchargements, sa connexion et ses guides.
- 18 langues, y compris celles qui s'écrivent de droite à gauche. Le programme démarre dans la langue du système.
- Quatre thèmes : Minuit, Graphite, Bleu profond et Clair.
- Recherche dans tous les outils, les téléchargements et les consoles avec Ctrl+K, ou Cmd+K sous macOS.
- Les fichiers et les dossiers peuvent être déposés n'importe où. Le programme les reconnaît à leur contenu.
- Chaque tâche affiche sa progression, un journal et un bouton d'annulation. La page Activité présente toutes les tâches et tous les téléchargements.
- Les téléchargements suivent la dernière version sur GitHub, reprennent après une interruption et sont vérifiés avec SHA-256.
- Dernier logiciel système pour PS3, PS4, PS5 et PS Vita directement depuis Sony.
- Les bibliothèques mémorisent leurs dossiers, enregistrent les jaquettes à côté des backups pour webMAN MOD et enregistrent la liste sous forme de tableau.
- Les liens vers des fichiers et des dossiers fonctionnent dans toutes les bibliothèques et tous les outils, par exemple vers des jeux sur un autre disque.
- Les fichiers `.pkg` peuvent être ouverts d'un double-clic.
- Une archive séparée avec des émulateurs pour Windows, Linux et macOS.
- Les packages PS5 sont créés sans les outils de publication. Ils reçoivent, avec tous leurs programmes, une signature factice pour les consoles avec `kstuff`.
- Les packages PS5 et les dossiers d'application peuvent être vérifiés avant leur transfert vers la console. La vérification indique les programmes qui ne peuvent pas démarrer et détecte les fichiers endommagés.
- Les parties d'un disque PS5 sont assemblées en un seul package et vérifiées à l'aide des sommes de contrôle du disque.
- Le site web [psmulti.tools](https://psmulti.tools) présente tous les outils et la documentation.
- Le programme se met à jour lui-même sur tous les systèmes. En cas de problème, l'ancienne version reste intacte.

## Changements techniques de la version 17.0

- .NET 10 avec C# 14 et Avalonia 12.
- Le runtime .NET fait partie du programme. Sous Windows et macOS, vous n'avez rien à installer avant le premier lancement.
- La plupart des programmes externes sont remplacés par du code intégré, voir [Programmes externes](External-programs.md) pour ceux qui restent. Les fonctions sont ainsi les mêmes sur tous les systèmes.
- Le navigateur Chromium intégré a disparu. Les pages utilisent le composant web du système.
- Les paramètres se trouvent dans le dossier de l'utilisateur et non plus à côté du programme. Les anciens paramètres sont repris.

## Problèmes corrigés dans la version 17.0

| Problème | Solution |
| --- | --- |
| [#8](https://github.com/SvenGDK/PS-Multi-Tools/issues/8) Jaquettes et dossiers réseau sur la PS3 | Les bibliothèques enregistrent les jaquettes sous forme d'images à côté des backups. La bibliothèque PS3 lit depuis la console le disque dur, les clés USB et les dossiers réseau de ps3netsrv. Une nouvelle page renomme les backups |
| [#20](https://github.com/SvenGDK/PS-Multi-Tools/issues/20), [#24](https://github.com/SvenGDK/PS-Multi-Tools/issues/24) Plantage du créateur de PS Classics | Le créateur a été réécrit et n'a plus besoin du programme `crc` |
| [#23](https://github.com/SvenGDK/PS-Multi-Tools/issues/23) La version macOS ne démarre pas | La version macOS utilisait des éléments prévus pour Linux. C'est désormais une application Mac complète pour Apple Silicon et Intel, avec une signature, son propre menu et les raccourcis de macOS |
| [#27](https://github.com/SvenGDK/PS-Multi-Tools/issues/27) Packages PS5 au format FIH | Pris en charge dans la bibliothèque, la visionneuse et les infos sur le package |
| [#28](https://github.com/SvenGDK/PS-Multi-Tools/issues/28) Champs peu clairs lors du déchiffrement d'une image PS3 | Chaque opération a sa propre page avec des champs nommés |

### Ensemble du programme

- La recherche de mises à jour affichait toujours « Mise à jour trouvée », et « à jour » en l'absence de connexion.
- Les fichiers, les dossiers et le fichier de paramètres n'étaient trouvés que si le programme était lancé depuis son propre dossier.
- Un seul dossier illisible ou un seul fichier endommagé fermait le programme pendant le chargement d'une bibliothèque. Ces éléments sont désormais signalés comme ignorés, avec la raison.
- La copie d'un backup annonçait toujours « réussite », même après une erreur. Sous Linux et macOS, la copie arrivait au mauvais endroit.
- Le chargement des bibliothèques, la recherche de packages et les transferts FTP bloquaient la fenêtre pendant des secondes ou des minutes.
- La musique continuait après la fermeture d'une fenêtre, et l'absence de lecteur multimédia fermait le programme.
- Les téléchargements continuaient de façon invisible après la fermeture de leur fenêtre, ou remplaçaient un fichier sans demander.
- Les paramètres modifiés étaient perdus lorsque le fichier de paramètres n'existait pas encore.
- Sous Linux et macOS, les programmes n'avaient plus le droit d'exécution après une mise à jour.
- Sous FreeBSD, le programme n'avait pas de son, et ses pages indiquaient des paquets que FreeBSD ne propose pas. Le son, les clés USB, la gravure, le serveur réseau pour la PS3 et les programmes Windows y fonctionnent désormais.

### PS1, PS2 et cartes mémoire

- La recherche approfondie d'ID de titre n'en trouvait jamais. Les disques avec d'autres noms de dossiers ou avec des ID japonais, coréens et asiatiques restaient sans titre.
- Les images CSO étaient affichées sans ID, sans titre et sans jaquette.
- « Envoyer vers PS4 ou PS5 » plaçait le jeu dans le champ des payloads.
- Les fichiers BIOS étaient copiés au mauvais endroit : ePSXe les redemandait donc à chaque démarrage.
- Le convertisseur POPS écrivait des temps incorrects pour certains disques et laissait des données aléatoires dans le silence qu'il ajoute.

### PS3

- Le déchiffrement d'images ne fonctionnait jamais sous Linux.
- L'extracteur de firmware s'arrêtait au milieu des fichiers de firmware récents.
- Le programme `fwpkg` inclus coupait la fin des packages CoreOS lorsqu'il les chiffrait.
- Il manquait à l'extracteur de ressources ses fichiers de définition, il ne pouvait donc pas fonctionner.
- Les listes de dossiers pour ps3netsrv n'affichaient que le premier dossier sur la console.

### PS4

- Les packages de homebrew et les packages d'autres consoles faisaient planter la bibliothèque.
- « Arrêter PPPwn » lançait un deuxième PPPwn. Sous Linux et macOS, PPPwn ne pouvait pas fonctionner du tout.
- Sous Linux et macOS, l'extracteur de packages ne pouvait pas démarrer.
- Créateur de PS Classics : il ne fonctionnait pas sous Windows, prenait les mauvais fichiers pour la carte mémoire et la configuration, perdait des paramètres, intégrait des images déformées et annonçait au hasard une réussite ou un échec.

### PS5

- Renommer un jeu ou changer son type supprimait de `param.json` toutes les valeurs que le programme ne connaissait pas.
- Les packages au format FIH étaient ignorés, et la fenêtre de progression restait ouverte.
- Un seul backup endommagé empêchait la bibliothèque de charger les autres.
- « Bloquer les mises à jour d'applications », « Gestionnaire de notifications » et « Installation du navigateur web » supprimaient la base de données de la console avant l'arrivée de la nouvelle. Après une perte de connexion, la console pouvait se retrouver sans base de données.
- « Vérifier avant l'installation », dans l'installation du navigateur web, et le dump par FTP ne parvenaient pas à se connecter.
- Les créateurs de raccourcis et de packages annonçaient « PKG créé ! » après un échec.
- Dans un projet de package, un dossier recevait le nom de son dossier parent.

### PSX DVR

- Les pages PSX n'avaient aucune fonction dans la version 16. Toutes les fonctions de la version 15 sont de retour, désormais aussi pour Linux.
- La version 15 prenait le premier disque dur qui semblait convenir. Désormais, vous choisissez le disque dur, et il est vérifié à nouveau avant chaque modification.
- L'installation continuait après une erreur d'un programme externe. Désormais, elle s'arrête et affiche le message.

### PSP et PS Vita

- Les nombres des fichiers PARAM.SFO étaient mal lus, par exemple la région.
- `pspdecrypt`, dont les packages PSP pour la PS4 ont besoin, ne démarrait pas sur les distributions Linux actuelles.
- `pkg2zip` pour Linux ne démarrait que sur les distributions à partir de 2023.
- Sur les Mac avec processeur Apple, `pkg2zip` et `rcomage` avaient besoin de Rosetta.

## Supprimé dans la version 17.0

- Navigateur NoPayStation avec licences automatiques et recherche en ligne de clés zRIF. L'extracteur de packages PS Vita utilise une clé zRIF que vous saisissez.
- Patcheur DNAS pour les jeux PS2.
- Page des images de sauvegarde PS Vita (`.psvimg`), qui affichait seulement « Pas encore prêt ».
- Téléchargements qui n'existent plus nulle part.
- Programmes inclus ffplay, npcap et Chromium. Le programme lit lui-même les sons, et Npcap provient de sa page officielle.
