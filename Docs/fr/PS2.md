<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# PS2

## Bibliothèque

Ajoutez un dossier contenant des images disque : ISO, CSO, ZSO ou BIN avec CUE. Les titres proviennent de l'ID de titre du disque, les jaquettes et les données des jeux proviennent de psxdatacenter.com.

- Le grand bouton lance le jeu avec PCSX2.
- **Envoyer vers PS4 ou PS5** ouvre l'envoi de payloads avec le jeu. La console le lance avec mast1c0re et son loader de jeux réseau, voir [PS5](PS5.md#envoi-de-payloads).
- **Créer un projet PSX** prépare le jeu pour le disque dur de la PSX DVR.
- **Autres actions** permet de compresser, de convertir et de copier le jeu.

## Outils

### Patcheur ESR

Avec ESR, une PS2 sans puce de modification lance des jeux gravés. Grâce au patch, la console lit le disque comme un DVD vidéo.

1. Choisissez l'ISO d'un jeu sur DVD. Les jeux sur CD ne fonctionnent pas avec ESR.
2. Cliquez sur **Ajouter le patch**. Activez **Conserver l'original et modifier une copie** si le fichier lui-même doit rester inchangé.
3. Gravez l'image sur un DVD-R et lancez-le avec ESR sur la PS2.

**Retirer le patch** restaure l'image à l'identique.

### Créateur de KELF

Place un programme PS2 (`.elf`) dans le conteneur que peuvent lancer le disque dur de la PS2 et le menu de la PSX. Choisissez la console à laquelle le fichier est destiné. La PSX et la PS2 recherchent le nom `EXECUTE.KELF`.

### Archives PAK et packages STAR

Les deux pages fonctionnent de la même manière. **Ouvrir une archive** affiche les fichiers et permet d'en extraire un, plusieurs ou tous. **Créer une archive** en crée une nouvelle :

- Une archive PAK a besoin d'un manifeste, un fichier texte avec une ligne par fichier. **Enregistrer le manifeste** l'écrit pour une archive existante.
- Un package STAR a besoin de `metadata.xml` et de `install.txt` dans le dossier choisi.

### Convertisseur de codes de triche

Convertit les codes de triche PNACH de PCSX2 en codes RAW pour Open PS2 Loader, et inversement. Collez le texte ou ouvrez un fichier, le résultat s'affiche immédiatement.

**Lire le nom depuis le jeu** lit l'ID et la somme de contrôle d'une image disque. PCSX2 et Open PS2 Loader trouvent un fichier de codes de triche grâce à ce nom.

### Cartes mémoire

Lit et écrit des cartes mémoire PS2. Deux types sont possibles :

| Carte | Fonctionnement |
| --- | --- |
| Fichiers image de PCSX2 (`.ps2`), de la PS3 (`.vm2`) et d'Open PS2 Loader (`.bin`) | Ouvrez-les, ou créez une carte vide avec **Nouvelle image** |
| Cartes réelles | Nécessitent l'adaptateur pour cartes mémoire de la PS3 (CECHZM1) et une carte PS2 d'origine de 8 Mo |

Lorsqu'une carte est ouverte, vous pouvez y ajouter des fichiers et des dossiers, en extraire, créer des dossiers, supprimer et formater. **Carte > Enregistrer la carte comme image** conserve une copie de sécurité d'une carte réelle. Faites-le avant de modifier une carte.

**Installer FreeMcBoot 1.94** copie FreeMcBoot sur la carte. Cela prend 4 à 5 minutes. Ne débranchez pas l'adaptateur pendant ce temps.

Sous Windows, l'adaptateur a besoin d'un pilote. La page le propose s'il manque. Linux a besoin d'une règle qui autorise l'utilisation de l'adaptateur, la page affiche la ligne à copier.

Une carte PS1 insérée dans l'adaptateur peut être enregistrée comme image. L'écriture sur des cartes PS1 n'est pas possible.

### Autres outils

- **Convertisseur BIN/CUE** et **Convertisseur POPS** : voir [PS1](PS1.md#outils).
- **Convertisseur CSO** : voir [PSP](PSP.md#convertisseur-cso). Open PS2 Loader lit les fichiers ZSO, mais pas les fichiers CSO.
- **Gravure de disques** : voir [Outils pour toutes les consoles](Tools-for-all-consoles.md#gravure-de-disques).
