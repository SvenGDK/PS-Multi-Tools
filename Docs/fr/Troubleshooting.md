<!-- This guide comes from Translations/Guides/fr.po. Change its texts there, see Docs/Translations.md. -->

# Dépannage

## Le programme ne démarre pas

| Système | Que faire |
| --- | --- |
| Windows | Extrayez d'abord l'archive complète. Ne lancez pas le programme à l'intérieur de l'archive. |
| Linux | Exécutez le script d'installation de votre distribution, voir [Installation](Installation.md). Lancez le programme dans un terminal pour voir le message. `Couldn't find a valid ICU package` signifie qu'il manque le paquet `libicu`. |
| macOS | « Élément PSMultiTools.app non ouvert » : cliquez sur **Terminé**, puis sur **Ouvrir quand même** dans **Réglages Système > Confidentialité et sécurité**. « PSMultiTools.app est endommagé » apparaît lorsque des fichiers ont été ajoutés au programme avant son premier lancement. Supprimez la marque de téléchargement avec `xattr -dr com.apple.quarantine /Applications/PSMultiTools.app`. |
| FreeBSD | Vérifiez avec `kldstat` que le module `linux64.ko` est chargé. `service linux start` le charge. |
| Android | L'application nécessite Android 8 ou version ultérieure. « L'application n'a pas été installée, car le package est en conflit avec un package déjà présent » signifie que l'appareil contient une version avec une autre signature, par exemple votre propre build. Désinstallez d'abord cette version. |
| iPhone et iPad | « Développeur non approuvé » : approuvez votre compte Apple dans **Réglages > Général > VPN et gestion de l'appareil**. « Mode développeur requis » : activez-le dans **Réglages > Confidentialité et sécurité**. « Impossible de vérifier l'app » : connectez l'appareil à Internet et réessayez. « PS Multi Tools » n'est plus disponible : les 7 jours de votre signature sont écoulés, [renouvelez l'application](Installation.md#renouveler-ou-mettre-à-jour-lapplication). |

## L'application ne s'installe pas sur un iPhone ou un iPad

| Problème | Que faire |
| --- | --- |
| L'ordinateur ne trouve pas l'appareil | Déverrouillez l'appareil et touchez **Se fier**. Essayez un autre câble. Sous Windows, PS Multi Tools a besoin de l'app « Appareils Apple » du Microsoft Store. Ouvrez-la une fois. Pour Sideloadly, il faut en revanche iTunes et iCloud, à télécharger sur le site web d'Apple. |
| « This device has reached the maximum number of installed apps using a free developer profile » | Un compte Apple gratuit permet d'avoir trois applications installées par sideloading sur un appareil. Supprimez l'une des autres. |
| « Your maximum App ID limit has been reached » | Un compte Apple gratuit peut signer dix applications différentes en 7 jours. Attendez quelques jours ou utilisez un autre compte Apple. |
| « Could not find AltServer » | Lancez AltServer sur l'ordinateur. L'appareil doit être connecté au même réseau Wi-Fi ou branché avec un câble. |
| La connexion avec votre compte Apple échoue | Vérifiez le mot de passe sur [account.apple.com](https://account.apple.com). Mettez ensuite à jour PS Multi Tools ou l'autre programme. Apple modifie de temps en temps sa procédure de connexion. |
| « Apple a verrouillé ce compte » | Déverrouillez-le sur [iforgot.apple.com](https://iforgot.apple.com) ou utilisez un autre compte. Apple verrouille les comptes par exemple après la saisie de mots de passe incorrects ou après une longue période sans connexion. |
| « Aucun des serveurs qui identifient cet ordinateur auprès d'Apple n'est disponible pour le moment » | Ces serveurs sont gérés par des bénévoles. Réessayez plus tard ou utilisez un autre programme. |
| Votre compte a trop de certificats | PS Multi Tools affiche les certificats de votre compte. Choisissez un ancien certificat qu'il peut remplacer. Les applications installées avec ce certificat ne fonctionneront plus tant qu'elles n'auront pas été réinstallées. |

[Installation](Installation.md#iphone-et-ipad) décrit chaque étape.

## L'application ne s'installe pas sur un appareil Android branché avec un câble

| Problème | Que faire |
| --- | --- |
| L'ordinateur ne trouve pas l'appareil | Activez **Débogage USB** dans les options pour les développeurs et utilisez un câble qui transfère aussi les données. Certains fabricants proposent un pilote pour Windows sur leur site. |
| « Autorisez le débogage USB sur l'appareil » | Déverrouillez l'appareil et confirmez la demande. Si elle n'apparaît pas, débranchez le câble et rebranchez-le. |
| « Votre utilisateur n'a pas les droits d'accès à cet appareil » sous Linux | Installez le paquet qui contient les règles udev, par exemple `android-sdk-platform-tools-common` sous Debian et Ubuntu ou `android-udev` sous Arch. Rebranchez ensuite l'appareil. |
| « L'appareil n'a pas autorisé l'installation » | Confirmez la demande sur l'appareil. Sur les appareils Xiaomi, activez **Installer via USB** dans les options pour les développeurs. |

## Un outil indique qu'un programme ou un fichier manque

Le message indique le fichier et son dossier. Copiez-y le fichier, ou téléchargez la version complète, qui contient plus de fichiers qu'une mise à jour.
Certains programmes appartiennent à Sony et ne font pas partie de PS Multi Tools. Voir [Programmes externes](External-programs.md).

Un antivirus peut supprimer certains des programmes, car ils modifient des fichiers exécutables ou des disques. Restaurez le fichier et ajoutez une exception pour le dossier de PS Multi Tools.

## Pas de son ni de vidéo sous Linux et FreeBSD

Sous Linux, installez VLC, voir [Installation](Installation.md). PS Multi Tools utilise ses bibliothèques. Sans elles, les sons sont lus avec `mpv`, `ffplay` ou `cvlc` si l'un d'eux est installé.
Sous FreeBSD, installez `ffmpeg` ou `mpv`. Les vidéos ne peuvent pas y être lues dans le programme.

## macOS indique qu'un programme a besoin de Rosetta

Wine et certains émulateurs sont conçus pour les processeurs Intel. Saisissez une fois `softwareupdate --install-rosetta` dans le terminal.

## macOS lance le programme depuis un dossier temporaire

Cela se produit tant que vous n'avez pas déplacé `PSMultiTools.app` avec le Finder. Quittez le programme, déplacez-le dans le dossier `Applications` et lancez-le à partir de là. Sinon, les mises à jour et les fichiers dans `Tools` ne fonctionnent pas.

## Des pages restent vides dans le programme

Ces pages ont besoin du composant web du système : WebView2 sous Windows (inclus dans Windows 11, disponible auprès de [Microsoft](https://developer.microsoft.com/microsoft-edge/webview2/) pour Windows 10), WebKitGTK sous Linux. Sans lui, et toujours sous FreeBSD, la page affiche un bouton qui ouvre votre navigateur.

## Un téléchargement échoue

- « Le fichier n'est plus disponible sur le serveur » : le projet a supprimé le fichier. Ouvrez la page du projet avec le bouton en forme de flèche.
- « Cette version n'a pas d'adresse pour le serveur de téléchargement » : saisissez une adresse dans **Paramètres > Téléchargements**, ou utilisez la version officielle.
- « La somme de contrôle du fichier téléchargé est incorrecte » : le transfert a été endommagé. Relancez-le.

## Signaler un problème

1. Ouvrez **À propos > Fichiers journaux**. Le fichier le plus récent porte la date du jour. L'application pour Android vous permet de l'enregistrer ou de le partager, celle pour iPhone et iPad vous permet de le partager.
2. Ouvrez **À propos > Signaler un problème** et décrivez les étapes, votre système et la version.
3. Joignez le fichier journal. Il contient des chemins de vos fichiers, supprimez donc ce que vous ne voulez pas partager.
