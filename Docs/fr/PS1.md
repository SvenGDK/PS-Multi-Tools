<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# PS1

## Bibliothèque

Ajoutez un dossier contenant des images disque : BIN avec CUE, ISO et fichiers VCD pour POPS. Un jeu avec plusieurs fichiers BIN correspond à un seul élément.

- Le titre et la région proviennent de l'ID de titre du disque. La jaquette et les données du jeu proviennent de psxdatacenter.com et sont conservées pour plus tard.
- Le grand bouton lance le jeu avec un émulateur. La première fois, vous choisissez le programme, par exemple DuckStation. La page **Émulateurs** permet d'en changer plus tard.
- **Autres actions** permet de convertir le jeu, d'afficher sa page web, de copier les fichiers et de créer un projet pour la PSX DVR.
- Si un disque n'a pas d'ID de titre à l'endroit habituel, **Rechercher l'ID dans tout le fichier** lit l'image complète.

## Outils

### Convertisseur BIN/CUE

| Action | Résultat |
| --- | --- |
| Pistes en ISO et WAV | Chaque piste dans son propre fichier, les données en ISO et le son en WAV |
| Fusionner en un seul BIN | Un seul fichier BIN avec toutes les pistes et un nouveau fichier CUE |
| Diviser en pistes | Un fichier BIN par piste et un nouveau fichier CUE |
| Créer le TOC | Le fichier TOC dont les packages PS1 pour la PS4 ont besoin pour les jeux avec des pistes musicales |

Choisissez les fichiers CUE, ils permettent de trouver les fichiers BIN. Un fichier BIN sans fichier CUE compte comme une seule piste de données. Si aucun dossier n'est choisi, les nouveaux fichiers sont écrits à côté de la source.

### Convertisseur POPS

Crée des fichiers VCD, le format de l'émulateur PS1 POPS sur la PS2 et la PSX, et les reconvertit en BIN et CUE.

| Option | À utiliser pour |
| --- | --- |
| Début des pistes | Les jeux qui jouent la musique trop tôt ou trop tard |
| Passer le mode vidéo en NTSC et déplacer l'image (vmode) | Les jeux PAL dont l'image est décalée ou noire |
| Activer les codes de triche (trainer) | Le menu de test caché de trois versions connues |

Sur un disque dur, POPS exige le nom de fichier `IMAGE0.VCD`. POPStarter accepte n'importe quel nom.

### Autres outils

- **Cartes mémoire** enregistre comme image une carte PS1 insérée dans l'adaptateur pour cartes mémoire de la PS3, voir [PS2](PS2.md#cartes-mémoire).
- **Packages PS Classics** crée un package pour la PS4 ou la PS5, voir [Outils pour toutes les consoles](Tools-for-all-consoles.md#packages-ps-classics).
- **Gravure de disques** écrit une image sur un CD-R, voir [Outils pour toutes les consoles](Tools-for-all-consoles.md#gravure-de-disques).
