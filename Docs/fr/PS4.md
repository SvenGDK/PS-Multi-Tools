<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# PS4

## Bibliothèque

Ajoutez un dossier contenant des packages (`.pkg`) ou des applications extraites. Les filtres séparent les jeux, les mises à jour et les extensions.

- Le grand bouton extrait le package ou lance un jeu extrait avec un émulateur.
- **Détails du Store** affiche la fiche PlayStation Store.
- **Autres actions** contient les infos sur le package, l'éditeur PARAM.SFO, la copie, le renommage et les autres fonctions pour l'élément.
- La musique du jeu sélectionné est jouée s'il en a une.

## Outils

### Extracteur de packages PS4

Extrait les fichiers des packages à signature factice. Un package officiel nécessite les 32 caractères du code d'accès utilisé lors de sa création. Sans dossier de destination, les fichiers sont placés dans un dossier à côté du package.

| Structure des dossiers | Résultat |
| --- | --- |
| Un seul dossier | Les fichiers tels que la PS4 les utilise, avec `sce_sys` à l'intérieur. Les émulateurs et la bibliothèque reconnaissent cette structure |
| Image0 et Sc0 | Les fichiers du programme et les fichiers système dans des dossiers séparés, comme les écrit l'outil de Sony |

### Packages PS Classics

Crée un package à partir de votre propre jeu PS1, PS2 ou PSP. Voir [Outils pour toutes les consoles](Tools-for-all-consoles.md#packages-ps-classics).

### PPPwn

Lance l'exploit réseau PPPwn pour les firmwares 7.50 à 11.00.

1. Reliez la PS4 à cet ordinateur avec un câble réseau, directement ou via un switch.
2. Choisissez la carte Ethernet et le firmware de la PS4.
3. Cliquez sur **Lancer PPPwn**.
4. Sur la PS4, ouvrez Paramètres > Réseau > Configurer la connexion Internet > Par câble réseau (LAN) > Personnalisé > PPPoE. Saisissez un nom d'utilisateur et un mot de passe quelconques, puis testez la connexion.

Windows a besoin du pilote [Npcap](https://npcap.com/#download). La page ouvre le téléchargement s'il manque. Sous Linux et macOS, lancez PS Multi Tools avec les droits d'administrateur pour cette fonction. Elle n'est pas disponible sous FreeBSD.

Activez **Réessayer jusqu'à la réussite** si les premières tentatives échouent. Au premier démarrage, GoldHEN doit se trouver sur une clé USB. Les boutons en bas de la page permettent de le copier ou de le télécharger.

### Écriture sur clé USB

Écrit une image telle que `exfathax.img` sur une clé USB et compare le résultat à l'image.

- Seules les clés USB amovibles sont affichées. Les disques durs, les SSD et le disque du système en cours d'utilisation n'apparaissent jamais.
- Tout le contenu de la clé USB est effacé. La question indique le nom de la clé et sa taille.
- Les droits d'administrateur sont demandés au début de l'écriture.

### Extracteur de PUP

Sépare un fichier de mise à jour déchiffré (`.PUP.dec` ou `.PUP`) de la PS4 ou de la PS5 en ses différentes parties. Le fichier doit d'abord être déchiffré sur une console.

### Détails du Store

Affiche le titre, la description, le prix et l'image d'un produit d'après son ID de contenu. Choisissez le Store de la région à laquelle le produit appartient.

## Console

L'onglet **Console** contient [Envoi de PKG](PS5.md#envoi-de-pkg), [Envoi de payloads](PS5.md#envoi-de-payloads), [Explorateur FTP](Tools-for-all-consoles.md#explorateur-ftp) et [Captures d'écran et vidéos](Tools-for-all-consoles.md#captures-décran-et-vidéos). GoldHEN fournit les services pour tous ces outils, voir [Connecter une console](Connect-a-console.md).
