<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# Paramètres

Les modifications s'appliquent et sont enregistrées immédiatement.

## Apparence et système

| Paramètre | Effet |
| --- | --- |
| Langue | 18 langues. « Langue du système » suit votre ordinateur. Le changement s'applique immédiatement, les tâches en cours continuent |
| Thème | Minuit, Graphite, Bleu profond ou Clair |
| Utiliser le thème clair lorsque le système est en mode clair | Suit les modes clair et sombre du système |
| Ouvrir les fichiers .pkg avec PS Multi Tools | Un double-clic sur un package affiche son contenu. Uniquement sous Windows et Linux, pour l'utilisateur actuel |

## Adresses des consoles

Tous les outils qui se connectent à une console utilisent ces adresses. Vous trouvez l'adresse IP dans les paramètres réseau de la console.

| Champ | Valeur par défaut |
| --- | --- |
| Port FTP | 21 pour la PS3, 2121 pour la PS4 et la PS5 |
| Port des payloads | 9090 pour la PS4, 9021 pour la PS5 |
| Utilisateur et mot de passe FTP | `anonymous` |

Voir [Connecter une console](Connect-a-console.md) pour les services dont la console a besoin.

## Téléchargements

| Paramètre | Effet |
| --- | --- |
| Dossier de téléchargement | Le dossier où les fichiers sont enregistrés. « Réinitialiser » revient au dossier Téléchargements du système |
| Serveur de téléchargement | Votre propre adresse de serveur pour les anciens firmwares et les fichiers sans page officielle. Laissez le champ vide pour utiliser le serveur de cette version |
| Rechercher les nouvelles versions de PS Multi Tools au démarrage | Affiche un message lorsqu'une nouvelle version est disponible. Rien n'est installé sans votre confirmation |

## Bibliothèques

| Paramètre | Effet |
| --- | --- |
| Jouer la musique du jeu sélectionné | Lance la musique du jeu lorsque vous sélectionnez un élément |
| Télécharger les jaquettes manquantes depuis Internet | Les jaquettes proviennent du [dépôt de jaquettes](https://github.com/SvenGDK/PSMT-Covers) et sont conservées dans le cache |
| Volume | Pour la musique des jeux et les fichiers audio |
| Charger les icônes, charger les images d'arrière-plan | Désactivez ces options lorsqu'une bibliothèque PS5 se trouve sur un disque lent ou utilise une connexion lente. Il y a une paire d'options pour les backups sur cet ordinateur et une autre pour la console |
| Analyser le contenu des backups | Signale les backups PS5 auxquels il manque des fichiers |
| Dossiers à lire en même temps | Un nombre plus élevé est plus rapide sur un SSD et plus lent sur un disque dur |
| Parcourir usb2 à usb7, ext0, ext1 | Emplacements de la console où la bibliothèque recherche des backups |

## Espace de stockage

« Supprimer les fichiers temporaires » supprime les jaquettes et d'autres données que le programme peut télécharger à nouveau. « Ouvrir le dossier des paramètres » ouvre le dossier contenant `settings.json` et les journaux.
