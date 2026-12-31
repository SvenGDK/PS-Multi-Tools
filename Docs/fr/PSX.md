<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# PSX DVR

La PSX (DESR) est la PS2 avec un enregistreur à disque dur. PS Multi Tools installe des jeux et des homebrews sur son disque dur et modifie des fichiers de son menu.

Votre PSX doit pouvoir lancer des programmes non signés, par exemple avec une carte mémoire FreeMcBoot.

## Connecter le disque dur

Il y a deux méthodes :

| Méthode | Ce qu'il vous faut |
| --- | --- |
| Par le réseau | Un serveur NBD sur la PSX. Open PS2 Loader en contient un. Windows a aussi besoin du pilote NBD, la page **Projets** l'installe. Linux a besoin de `nbd-client`. macOS n'a pas de pilote pour cela |
| Directement | Le disque dur de la PSX, connecté à l'ordinateur avec un adaptateur SATA ou IDE |

1. Ouvrez **PSX DVR > Projets**.
2. Pour le réseau, saisissez l'adresse IP de la PSX et cliquez sur **Se connecter**. Pour un disque dur, cliquez sur **Rechercher un disque dur**.
3. Le système demande les droits d'administrateur, car les programmes ne peuvent pas ouvrir de disques durs sans eux. Seule une petite partie de PS Multi Tools obtient ces droits.
4. Choisissez le disque dur. La question indique son modèle et sa taille.

PS Multi Tools n'accepte que les disques durs qui ont été formatés par une PS2 ou une PSX. Les disques avec des partitions d'ordinateur et le disque du système en cours d'utilisation ne sont jamais proposés. Avant chaque modification, le programme vérifie à nouveau qu'il s'agit toujours du même disque dur. Aucune fonction ne formate de disque dur.

Faites une copie du disque dur avant la première modification. Sinon, les enregistrements et les jeux qu'il contient ne pourront pas être restaurés.

## Projets

Un projet est un dossier contenant un jeu ou un programme, avec ses textes et ses images pour le menu de la PSX.

1. Cliquez sur **Nouveau projet** et choisissez **Jeu PS2**, **Jeu PS1** ou **Homebrew**.
2. Choisissez l'image disque ou le programme. Les jeux PS2 sont des fichiers ISO ou CUE, les jeux PS1 doivent être des fichiers VCD. Le [convertisseur POPS](PS1.md#convertisseur-pops) les crée.
3. **Charger les données** récupère le titre, les textes et les images depuis psxdatacenter.com. Vous pouvez tout modifier.
4. Enregistrez le projet et cliquez sur **Préparer**. Cette étape encapsule le programme de démarrage et crée les fichiers pour le menu.
5. Ouvrez **Installer un projet**, connectez le disque dur et cliquez sur **Installer**.

La même page permet de mettre à jour et de retirer les projets installés. Un projet qui n'a été installé qu'en partie est signalé.

### Fichiers à fournir vous-même

Ces fichiers appartiennent à d'autres développeurs et ne font pas partie du code source. Si un fichier manque, la page l'indique avec son dossier.

| Fichier | Utilisation |
| --- | --- |
| `KRYPTO.KHN` | Encapsulation de programmes pour la PSX |
| `EXECUTE.KELF` ou `OPL-Launcher.elf` | Lancement de jeux PS2. La page propose le téléchargement |
| `POPSTARTER.KELF`, `POPS.ELF`, `IOPRP252.IMG` | Lancement de jeux PS1 |

## Partitions du disque dur

Affiche toutes les partitions, les jeux installés et les fichiers contenus dans les partitions.

- Copiez des fichiers dans les deux sens, créez des dossiers, renommez et supprimez.
- Créez, renommez et supprimez des partitions. Les partitions du système sont protégées.
- **Modifier le jeu** définit le titre, les modes de compatibilité et le mode de transfert d'un jeu PS2.
- **Ouvrir comme lecteur** affiche une partition dans le gestionnaire de fichiers. Pour cela, Windows a besoin de [Dokan](https://github.com/dokan-dev/dokany/releases). Les autres modifications du disque dur attendent que la partition soit fermée.
- L'onglet **Fichiers pour POPS et OPL** vérifie si POPS et Open PS2 Loader ont tout ce dont ils ont besoin.

## Fichiers du menu

Ces pages fonctionnent avec une copie du menu. Copiez d'abord le dossier `xosd` ou `_system` depuis le disque dur avec **Partitions du disque dur**, conservez une copie intacte et recopiez à la fin les fichiers modifiés.

| Page | Fonction |
| --- | --- |
| Fichiers du menu | Affiche les images, les vidéos, les sons, les polices et les textes, et les remplace. **Restaurer** rétablit l'original |
| Textes du menu | Modifie les fichiers XML et DIC et les traduit avec un serveur LibreTranslate. Saisissez l'adresse d'un serveur que vous avez le droit d'utiliser |
| Couleurs des images | Remplace une couleur ou décale toutes les couleurs d'une image |
