# DerrickSafe sur iPhone, sans Mac et sans compte payant

L'application iPhone se compile sur un Mac loué gratuitement par Codemagic, puis s'installe depuis Windows.

Il faut un iPhone sous **iOS 15 ou plus récent** (iPhone 6s et suivants).

## 1. Compiler (une fois par version)
1. Sur https://codemagic.io, créez un compte **personnel** avec GitHub. Pas d'équipe : les 250 minutes gratuites par mois sont réservées aux comptes personnels.
2. **Add application** → GitHub → **Next: Select repository** → `safelens-mobile`, type **Flutter**. Codemagic lit `codemagic.yaml`.
3. **Start new build** → branche `dev` → workflow **DerrickSafe iPhone**.
4. À la fin, téléchargez `DerrickSafe.ipa`.

Codemagic garde en mémoire la dernière branche choisie : vérifiez que c'est bien `dev`, sinon vous obtenez une ancienne version.
Si l'étape « Bibliothèques iPhone » échoue, la raison est écrite à la fin de son journal.

## 2. Installer
1. Sur le PC : installez iTunes et iCloud depuis le site d'Apple (pas ceux du Microsoft Store), puis Sideloadly depuis https://sideloadly.io.
2. Branchez l'iPhone, acceptez « Se fier à cet ordinateur ».
3. Dans Sideloadly : glissez `DerrickSafe.ipa`, saisissez votre identifiant Apple (gratuit ; un identifiant créé pour l'occasion évite d'utiliser le vôtre), puis **Start**.
4. Sur l'iPhone : Réglages → Confidentialité et sécurité → **Mode développeur** (l'iPhone redémarre), puis Réglages → Général → **VPN et gestion de l'appareil** → votre identifiant → **Faire confiance**.

## 3. Se connecter
1. Même Wi-Fi pour l'iPhone et le PC, serveurs démarrés.
2. Au premier lancement, DerrickSafe demande le serveur : **Chercher sur ce Wi-Fi**. Acceptez l'accès au réseau local ; si la première recherche échoue, relancez-la.
3. Sinon, saisissez l'adresse affichée dans l'onglet Backend (« Téléphone : http://192.168.x.x:3000 »).

## 4. Recevoir les alertes, application fermée
Apple réserve ses notifications aux comptes payants, mais pas celles des pages ajoutées à l'écran d'accueil (iOS 16.4 et suivants). DerrickSafe a donc sa propre page, **Alertes**. Gratuit, sans autre application.
1. Dans DerrickSafe : Profil → **Alertes sur le téléphone** → **Ouvrir la page**.
2. Dans Safari : **•••** → **Partager** → **Sur l'écran d'accueil** → **Ajouter**.
3. Ouvrez la nouvelle icône **Alertes** (fond blanc) : **Autoriser les alertes**, puis **Relier à mon compte**. DerrickSafe s'ouvre et demande de confirmer.
4. **Envoyer une alerte d'essai**, téléphone verrouillé.

- Gardez l'icône Alertes : la supprimer arrête les alertes. DerrickSafe le signale alors dans la même page.
- Toucher une alerte ouvre la page, qui propose d'ouvrir DerrickSafe.
- Le PC et l'iPhone doivent avoir Internet pour l'alerte ; pour lire le détail, l'iPhone doit joindre le PC (même Wi-Fi).
- L'iPhone respecte le mode silencieux et Concentration : ces alertes ne remplacent ni la sirène ni la radio du site.
- Elles ne contiennent ni nom, ni lieu, ni détail, et sont chiffrées pour ce seul téléphone.

## 5. Travailler sans réseau
À faire une fois, connecté au serveur en Wi-Fi :
1. Sur le PC : `npm run voice:get` dans `safelens-backend` (environ 300 Mo, une seule fois).
2. Dans DerrickSafe : Profil → **Mode hors ligne** → **Télécharger** votre langue.

Ensuite, sans réseau : les dangers des photos sont repérés, la note vocale devient un texte et remplit le rapport, les sites et vos rapports restent consultables. Le rapport est gardé sur le téléphone.
Au retour du réseau, il part tout seul : tout de suite si DerrickSafe est ouvert, sinon quand l'iPhone accorde un moment à l'application (Apple choisit ce moment). Le serveur relit alors la note et les photos pour le superviseur ; ce que l'inspecteur a écrit ne change pas.

« Au retour du réseau » veut dire : quand le téléphone peut joindre le PC (même Wi-Fi, ou réseau privé comme Tailscale).

| Sans réseau | Avec le serveur |
|---|---|
| Voix : FastConformer de NVIDIA (CC-BY 4.0), 12 % de mots faux en français, 11 % en anglais, 10 % en arabe standard (60 extraits FLEURS par langue) | Whisper large-v3-turbo : 6 % en français, 14 % en arabe |
| Photos : même modèle | Même modèle |
| Champs du rapport : règles écrites à la main | Modèle de langage Qwen 2.5 |

Le derja n'a pas été mesuré.

## Limites d'un identifiant Apple gratuit
- L'application s'ouvre pendant **7 jours**. Ensuite, recommencez l'étape 2.3 avec le même fichier et le même identifiant, sans supprimer l'application : les rapports gardés hors ligne restent.
- Trois applications installées de cette façon au plus.
- Pas d'App Store ni de TestFlight : il faut le programme Apple payant (99 $ par an).

## Dessin et gestes (iOS 26)

- Barres, boutons, feuilles et menus en « verre » : `lib/core/glass.dart`, `bars.dart`, `adaptive.dart`. Flutter dessine lui-même ce verre (flou, couleurs renforcées, reflet) : c'est une imitation du Liquid Glass d'Apple, sans la réfraction.
- Barre d'onglets et choix parmi 2 à 4 : la pastille se touche ou se fait glisser (`lens_row.dart`).
- Les ressorts sont dans `motion.dart` : pas de rebond sur ce qui apparaît seul, un léger rebond sur ce que le doigt a lancé.
- Réglages › Accessibilité, à essayer sur le téléphone : « Réduire les animations », « Réduire la transparence », « Augmenter le contraste ». Taille du texte : Réglages › Luminosité et affichage.
