<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# PS3

## Bibliothèque

Ajoutez un dossier contenant des backups. La bibliothèque trouve :

- les images disque (`.iso`), même divisées (`.iso.0`, `.iso.1`)
- les dossiers de jeu avec `PS3_GAME`
- les packages (`.pkg`)
- les backups PS1, PS2 et PSP dans les dossiers `PSXISO`, `PS2ISO` et `PSPISO`

Les détails indiquent l'ID, la version et le firmware requis, et précisent si une image est chiffrée.

### Backups sur la console

**Charger depuis la console** lit les backups de la PS3 : sur le disque dur, sur les clés USB et dans tous les dossiers réseau que webMAN MOD utilise. La PS3 doit être allumée et webMAN MOD doit être actif. Saisissez d'abord l'adresse de la PS3 sur la page **Console**.

S'il y a des backups aux deux endroits, les filtres **Cet ordinateur** et **Sur la console** apparaissent.

### Actions

| Backup | Actions |
| --- | --- |
| Image ou dossier sur cet ordinateur | Jouer avec RPCS3, créer ou extraire un fichier ISO, patcher, diviser, déchiffrer, copier sur la PS3 |
| Package | Extraire, afficher les détails, copier sur la PS3 |
| Backup sur la console | Monter et jouer, monter, lancer, installer, copier sur cet ordinateur |

Une image ISO est montée comme lecteur pour RPCS3, car RPCS3 lit des dossiers de jeu. RPCS3 a besoin du firmware PS3, que vous choisissez une seule fois.

## Outils

### Outils ISO PS3

| Action | Fonction | À choisir |
| --- | --- | --- |
| Créer | Crée une image à partir d'un dossier de jeu | Le dossier qui contient `PS3_GAME` |
| Extraire | Écrit tous les fichiers d'une image dans un dossier | Le fichier ISO |
| Patcher | Abaisse le firmware que le jeu demande | Le fichier ISO et le firmware minimal |
| Diviser | Découpe une image en parties pour les supports en FAT32 | Le fichier ISO |
| Assembler | Réunit à nouveau les parties | La partie qui se termine par `.iso.0` ou `.66600` |
| Déchiffrer | Déchiffre une image disque | Le fichier ISO chiffré et sa clé de disque |

#### Déchiffrer une image

1. Choisissez **Déchiffrer** et le fichier ISO chiffré.
2. PS Multi Tools recherche la clé de disque : dans les fichiers `.dkey` et `.key` à côté de l'image et dans la liste `Tools/dkeydb.html`, si elle existe. Si une clé est trouvée, le champ est rempli automatiquement.
3. Si aucune clé n'est trouvée, saisissez vous-même les 32 caractères ou choisissez le fichier de clé.
4. Cliquez sur **Déchiffrer**. Le fichier d'origine est conservé, la nouvelle image reçoit un autre nom.

Le programme essaie la clé avant d'écrire l'image. Si les fichiers du jeu restent illisibles, il signale que la clé est incorrecte et n'écrit rien.

### Extracteur de packages PS3 et PSP

Extrait tous les fichiers d'un package, y compris pour les packages de homebrew. Les fichiers des jeux du Store restent chiffrés avec leur licence (EDAT, SDAT).

### Partage avec la PS3

Démarre `ps3netsrv` pour que la PS3 lance les backups de cet ordinateur par le réseau.

1. Choisissez un dossier. La PS3 recherche les backups dans ses sous-dossiers `GAMES`, `PS3ISO`, `PS2ISO`, `PSXISO` et `PSPISO`. **Créer les sous-dossiers** ajoute ceux qui manquent.
2. Cliquez sur **Démarrer le partage**. Windows demande une fois si le programme peut utiliser le réseau. Autorisez-le pour les réseaux privés.
3. Ouvrez la configuration de webMAN MOD sur la PS3, activez un serveur réseau (net0 à net4) et saisissez l'adresse et le port que la page affiche.
4. Laissez webMAN MOD rechercher des jeux. Les backups apparaissent sur le XMB.

Si les backups se trouvent sur plusieurs lecteurs, utilisez **Listes de dossiers pour ps3netsrv** et partagez les listes au lieu d'un seul dossier. Sur un Mac avec processeur Intel, un seul dossier peut être partagé, car seule une ancienne version de `ps3netsrv` existe pour ces Mac.

### webMAN MOD

Envoie des commandes à la PS3 : lancer, éjecter et démonter des disques, enregistrer une vidéo, rechercher des jeux, ouvrir une page web, installer des packages et des thèmes, afficher les températures, redémarrer et éteindre. L'onglet **Interface web** affiche les pages de webMAN MOD dans le programme.

**Télécharger un package** permet à la PS3 de télécharger elle-même un package depuis une adresse. webMAN MOD coupe les adresses au caractère `&`, de telles adresses ne fonctionnent donc pas.

### Outils CoreOS

Cet outil traite le CoreOS d'un firmware PS3 : déchiffrer, décompresser, recréer et chiffrer. Des fichiers de firmware modifiés peuvent rendre une console inutilisable. Après le chiffrement, PS Multi Tools déchiffre à nouveau le nouveau package et le compare. Si un package est endommagé, il est supprimé et un message s'affiche.

### Autres outils

- L'**Extracteur de firmware PS3** décompresse `PS3UPDAT.PUP` avec toutes les archives qu'il contient.
- **Fichiers de ressources PS3 et PSP** décompose les fichiers RCO en XML, en images et en sons, et les recrée.
- **Réparation de TAR** corrige les données de propriétaire dans les archives TAR pour le programme de mise à jour de la PS3.
- L'**Analyseur SELF** affiche l'en-tête des programmes signés.
- **Éditeur PARAM.SFO**, **Infos sur le package** et **Explorateur FTP** : voir [Outils pour toutes les consoles](Tools-for-all-consoles.md).
