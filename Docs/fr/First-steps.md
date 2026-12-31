<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# Premiers pas

## La fenêtre

- **Barre latérale** : Accueil, Activité, une entrée par console, Paramètres et À propos.
- **Page d'une console** : chaque console a les mêmes onglets.
  - **Bibliothèque** affiche vos backups. La PSX a l'onglet **Projets** à la place.
  - **Outils** affiche tous les outils pour cette console, classés par usage.
  - **Téléchargements** propose des homebrews, des payloads, des firmwares, etc.
  - **Console** contient l'adresse de la console et les outils qui communiquent avec elle.
  - **Guides** contient des liens vers des exploits, des hôtes web et des serveurs DNS.
- **Retour** : le bouton en haut à gauche d'un outil, ou Alt+Flèche gauche. Un outil conserve ses valeurs jusqu'à ce que vous fermiez le programme.

Cette page décrit le programme pour ordinateur. Les applications ont leurs propres pages : [Android](Android.md), [iPhone et iPad](iOS.md).

## Ouvrir un fichier

Déposez un fichier ou un dossier n'importe où sur la fenêtre, ou choisissez-le sur la page Accueil. Le programme le reconnaît à son contenu et ouvre l'outil adapté. Si plusieurs outils conviennent, vous en choisissez un.

| Fichier | Ouvre |
| --- | --- |
| PKG | Infos sur le package, extracteur, fusion |
| ISO, BIN/CUE, CSO | Outils pour images disque |
| PARAM.SFO | Éditeur PARAM.SFO |
| param.json, manifest.json | Éditeurs PS5 |
| PBP | Outils PBP |
| RCO | Extracteur RCO |
| ELF, BIN, JAR, JS | Envoi de payloads |
| PUP | Extracteur de firmware |
| BPS | Patcheur BPS |
| Dossier d'un jeu | Les outils pour cette console |

Vous pouvez aussi déposer un fichier sur l'icône du programme ou lancer le programme avec un chemin en argument.

## Rechercher

Ctrl+K, ou Cmd+K sous macOS, ouvre la recherche. Elle trouve les outils, les téléchargements et les consoles par leur nom, par exemple « webman », « iso » ou « kstuff ». Les touches fléchées permettent de choisir, Entrée ouvre, Échap ferme.

## Bibliothèques

1. Ouvrez une console et cliquez sur **Ajouter un dossier**. Le programme parcourt tous les sous-dossiers et mémorise le dossier pour le prochain démarrage.
2. Sélectionnez un élément pour afficher ses détails. Le grand bouton correspond à l'action la plus courante, les autres se trouvent dans **Autres actions** et dans le menu contextuel.
3. Les boutons de filtre affichent les jeux, les mises à jour et d'autres groupes. Le champ en haut à droite filtre par titre ou par ID.
4. Le bouton à côté de « Ajouter un dossier » affiche les dossiers de la bibliothèque. Vous pouvez y relire ou retirer des dossiers, enregistrer toutes les jaquettes sous forme d'images ou enregistrer la liste sous forme de tableau.

Rien ne change dans vos dossiers tant que vous ne choisissez pas une action qui l'indique. Retirer un dossier de la bibliothèque ne supprime aucun fichier.

Sur la PS3, webMAN MOD affiche les jaquettes qui se trouvent à côté d'un backup et portent le même nom, par exemple `Game.iso` et `Game.jpg`. « Enregistrer les jaquettes » les crée.

## Tâches

Chaque outil affiche sur sa page sa progression, un journal et un bouton d'annulation. **Activité** présente toutes les tâches et tous les téléchargements de la session. Vous pouvez quitter une page pendant que sa tâche est en cours. Un message vous prévient lorsqu'elle est terminée.

Un fichier ne reçoit son nom définitif que lorsqu'il est complet. Les tâches annulées ne laissent aucun fichier partiel.

## Clavier

| Windows, Linux, FreeBSD | macOS | Action |
| --- | --- | --- |
| Ctrl+K | Cmd+K | Rechercher |
| Alt+Flèche gauche | Cmd+[ | Retour |
| Ctrl+Entrée | Cmd+Entrée | Lancer l'outil |
| Ctrl+S | Cmd+S | Enregistrer, dans les éditeurs |
| Suppr | Cmd+Retour arrière | Supprimer les fichiers sélectionnés sur la console ou la carte mémoire |
| | Cmd+, | Paramètres |
| Échap | Échap | Fermer une boîte de dialogue ou la recherche |
