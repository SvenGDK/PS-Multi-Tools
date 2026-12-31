<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# PSP

## Bibliothèque

Ajoutez un dossier contenant des images disque (`.iso`, `.cso`, `.zso`), des disques extraits, des homebrews (`EBOOT.PBP`) ou des packages. La bibliothèque présente l'icône, l'arrière-plan, la musique, la version et le firmware requis.

Le grand bouton lance le jeu avec un émulateur. La première fois, vous choisissez le programme, généralement PPSSPP. La page **Émulateurs** permet d'en changer plus tard.

## Outils

### Convertisseur CSO

Compresse des images disque et les décompresse à nouveau.

| Option | Signification |
| --- | --- |
| CSO | Fonctionne avec tous les custom firmwares et tous les émulateurs |
| ZSO | Se charge plus vite, nécessite un custom firmware plus récent ou PPSSPP |
| Niveau de compression | 1 est rapide, 9 donne le fichier le plus petit |
| Taille des blocs | 2 Ko fonctionne partout. Des blocs plus grands donnent des fichiers plus petits, mais tous les programmes ne les lisent pas |

La décompression lit les formats CSO, ZSO et DAX.

### Créateur de PBP

- **Décompresser un PBP** enregistre les parties d'un `EBOOT.PBP` : PARAM.SFO, icône, arrière-plan, son et données du programme.
- **Créer un PBP** crée un fichier PBP à partir de fichiers individuels. Seul PARAM.SFO est nécessaire, les champs vides sont ignorés.

### Convertisseur PBP et ISO

Place une image disque dans un `EBOOT.PBP` signé et extrait l'image d'un tel fichier. La conversion utilise le programme IsoPbpConverter et ne fonctionne que sous Windows.
