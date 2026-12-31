<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# PS Vita

## Bibliothèque

Ajoutez un dossier contenant des dossiers d'application (par exemple `PCSB00360`) ou des packages. Les jaquettes proviennent du dépôt de jaquettes, l'arrière-plan et la musique proviennent du backup.

Le grand bouton lance le jeu avec l'émulateur Vita3K. La page **Émulateurs** permet de changer de programme.

## Outils

### Extracteur de packages PS Vita

Extrait un package avec le programme pkg2zip. Un jeu Vita a besoin de sa clé zRIF pour être utilisable. Vous la saisissez vous-même, PS Multi Tools ne recherche pas les clés. Les packages contenant des jeux PSP, des jeux PS1 ou des thèmes n'ont pas besoin de clé.

### Déchiffrer un contenu PFS

Déchiffre les fichiers protégés d'un dossier de jeu avec le programme psvpfsparser. Le dossier doit contenir `sce_pfs`. Saisissez la clé zRIF du jeu, même pour les dumps réalisés avec NoNpDrm. Seuls les dossiers qui contiennent leur propre fichier de clé (`sealedkey`) n'en ont pas besoin.

psvpfsparser demande au service `cma.henkaku.xyz` une clé qui dépend des fichiers. Ce service appartient à d'autres personnes et peut être hors ligne. Le programme fonctionne sous Windows et Linux.

### Fichiers de ressources (RCO)

Affiche et enregistre les images, les sons et les textes des fichiers RCO, voir [PS5](PS5.md#fichiers-de-ressources-rco).
