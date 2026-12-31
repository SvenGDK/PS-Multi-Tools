<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# Connecter une console

L'ordinateur et la console doivent se trouver sur le même réseau. Saisissez une seule fois l'adresse IP de la console dans **Paramètres > Adresses des consoles**. Tous les outils l'utilisent.

Vous trouvez l'adresse sur la console :

| Console | Menu |
| --- | --- |
| PS3 | Paramètres > Paramètres réseau > Liste des paramètres et de l'état de la connexion |
| PS4 | Paramètres > Réseau > Afficher l'état de la connexion |
| PS5 | Paramètres > Réseau > État de la connexion > Afficher l'état de la connexion |

Attribuez à la console une adresse fixe dans votre routeur, sinon l'adresse peut changer après un redémarrage.

[Rechercher des consoles](Tools-for-all-consoles.md#rechercher-des-consoles) parcourt le réseau et renseigne l'adresse pour vous.

## Services sur la console

Une console ne répond que si un service y est actif. Ces services font partie d'un custom firmware ou de payloads.

### PS3

| Service | Port | Fourni par |
| --- | --- | --- |
| FTP | 21 | webMAN MOD, multiMAN, IRISMAN |
| Interface web | 80 | webMAN MOD |

### PS4

| Service | Port | Fourni par |
| --- | --- | --- |
| Récepteur de payloads | 9090 | GoldHEN (BinLoader Server). Il s'arrête après chaque payload et doit être réactivé |
| Récepteur de payloads | 9020, 9021 | Hôtes d'exploits, loader ELF |
| FTP | 2121 | GoldHEN |
| Installateur de packages | 12800 | Remote Package Installer |

### PS5

| Service | Port | Fourni par |
| --- | --- | --- |
| Loader ELF | 9020, 9021 | Exploit, elfldr |
| FTP | 1337 | etaHEN, FTPS5 |
| FTP | 2121 | ftpsrv |
| Journal du noyau | 3232, 9081 | klogsrv, etaHEN |
| Installateur de packages | 9090, 12800 | etaHEN |
| Installateur de packages | 12800 | Récepteur pkg-sender |
| Installateur de packages | 9040 | ezRemote |
| Interface web | 8080 | websrv |
| Shell | 2323 | shsrv |
| Gestionnaire de payloads | 8084 | Payload Manager |

L'outil **Vérification des ports** de la page PS5 indique lesquels répondent.

## Ordre des étapes sur la PS5

1. Lancez l'exploit pour votre firmware. L'onglet **Guides** contient les liens.
2. Envoyez un loader ELF ou etaHEN si l'exploit n'en lance pas.
3. Envoyez `ftpsrv` ou etaHEN avant d'utiliser un outil qui a besoin du FTP.
4. Ouvrez l'outil dans PS Multi Tools.

Les payloads se trouvent dans l'onglet **Téléchargements**. L'outil **Envoi de payloads** les envoie.

## Services sur l'ordinateur

Certaines fonctions marchent dans l'autre sens, la console se connecte à l'ordinateur :

| Fonction | Port de l'ordinateur |
| --- | --- |
| Serveur réseau PS3 (ps3netsrv) | 38008 |
| Envoi de PKG | 19397, et 19398 pour le passage par GoldHEN. Vous pouvez modifier le premier sur la page de l'outil |

Le pare-feu doit autoriser ces connexions. Windows pose la question au premier démarrage du service : choisissez les réseaux privés. Sous Linux, autorisez le port, par exemple avec `sudo ufw allow 38008/tcp`.

## La console ne répond pas

1. Vérifiez que le service est actif. Après un redémarrage de la console, il faut le relancer.
2. Vérifiez l'adresse IP sur la console. Elle a peut-être changé.
3. Ouvrez **Vérification des ports** pour la PS5, ou l'interface web de webMAN MOD pour la PS3.
4. Le mode repos désactive les services réseau.
5. Sous macOS, autorisez PS Multi Tools dans Réglages Système > Confidentialité et sécurité > Réseau local. Sur iPhone et iPad, autorisez l'application dans Réglages > Confidentialité et sécurité > Réseau local.
6. Un VPN sur l'ordinateur, le téléphone ou la tablette peut masquer le réseau domestique. Désactivez-le pour faire un essai.
