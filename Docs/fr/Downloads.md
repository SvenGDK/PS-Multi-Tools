<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# Téléchargements

L'onglet **Téléchargements** d'une console propose des homebrews, des payloads, des exploits, des firmwares et des programmes pour ordinateur.

| Colonne | Signification |
| --- | --- |
| Nom | Nom, auteur et une courte remarque |
| Catégorie | Aussi disponible sous forme de boutons de filtre |
| Version et source | GitHub, Sony, RetroArch ou Miroir |
| Taille | Taille de la version connue |
| Flèche | Ouvre la page du projet |

**Télécharger** lance immédiatement le téléchargement. La progression s'affiche sur la page **Activité**. Lorsqu'une archive est téléchargée, le message propose de l'extraire.

## Version téléchargée

- **GitHub** : le programme recherche la dernière version qui contient le fichier. Si GitHub est inaccessible, il télécharge la version de la liste.
- **Sony** : « Dernier logiciel système » lit la liste de mises à jour que la console utilise elle-même et télécharge le fichier depuis Sony.
- **Miroir** : les anciens firmwares et les fichiers sans page officielle proviennent du serveur de l'auteur.

Les téléchargements reprennent après une interruption si le serveur le permet. Les fichiers de GitHub sont vérifiés avec leur somme de contrôle SHA-256.

## Firmware

Les fichiers de firmware portent le même nom sur chaque serveur. Le programme les enregistre avec leur version, par exemple `PS4UPDATE 9.00 recovery.PUP`. Renommez le fichier avant de le copier sur une clé USB :

| Console | Dossier sur la clé USB | Nom du fichier |
| --- | --- | --- |
| PS3 | `PS3/UPDATE` | `PS3UPDAT.PUP` |
| PS4 | `PS4/UPDATE` | `PS4UPDATE.PUP` |
| PS5 | `PS5/UPDATE` | `PS5UPDATE.PUP` |

L'installation d'un firmware plus récent peut supprimer la possibilité de lancer des homebrews. Avant la mise à jour, vérifiez quel firmware votre exploit prend en charge.

## Votre propre serveur

Si vous exploitez votre propre miroir avec les mêmes dossiers, saisissez son adresse dans les paramètres, sous **Téléchargements**.
