# SafeLens sur iPhone, sans Mac et sans compte payant

L'application iPhone se compile sur un Mac loué gratuitement par Codemagic, puis s'installe depuis Windows.

Il faut un iPhone sous **iOS 15 ou plus récent** (iPhone 6s et suivants).

## 1. Compiler (une fois par version)
1. Sur https://codemagic.io, créez un compte **personnel** avec GitHub. Pas d'équipe : les 250 minutes gratuites par mois sont réservées aux comptes personnels.
2. **Add application** → GitHub → **Next: Select repository** → `safelens-mobile`, type **Flutter**. Codemagic lit `codemagic.yaml`.
3. **Start new build** → branche `dev` → workflow **SafeLens iPhone**.
4. À la fin, téléchargez `SafeLens.ipa`.

## 2. Installer
1. Sur le PC : installez iTunes et iCloud depuis le site d'Apple (pas ceux du Microsoft Store), puis Sideloadly depuis https://sideloadly.io.
2. Branchez l'iPhone, acceptez « Se fier à cet ordinateur ».
3. Dans Sideloadly : glissez `SafeLens.ipa`, saisissez votre identifiant Apple (gratuit ; un identifiant créé pour l'occasion évite d'utiliser le vôtre), puis **Start**.
4. Sur l'iPhone : Réglages → Confidentialité et sécurité → **Mode développeur** (l'iPhone redémarre), puis Réglages → Général → **VPN et gestion de l'appareil** → votre identifiant → **Faire confiance**.

## 3. Se connecter
1. Même Wi-Fi pour l'iPhone et le PC, serveurs démarrés.
2. Au premier lancement, SafeLens demande le serveur : **Chercher sur ce Wi-Fi**. Acceptez l'accès au réseau local ; si la première recherche échoue, relancez-la.
3. Sinon, saisissez l'adresse affichée dans l'onglet Backend (« Téléphone : http://192.168.x.x:3000 »).

## 4. Recevoir les alertes, application fermée
Apple réserve ses notifications aux comptes payants. SafeLens affiche donc lui-même ses alertes quand il est ouvert, et passe par **ntfy** (gratuit, sans compte) quand il est fermé.
1. Dans SafeLens : Profil → **Alertes sur le téléphone** → activez.
2. Installez ntfy depuis l'App Store, touchez **+**, collez le canal copié dans SafeLens.
3. Touchez **Envoyer une alerte** pour essayer.

Ces messages traversent le serveur public ntfy.sh : ils ne contiennent ni nom, ni lieu, ni détail. Le PC doit avoir Internet.

## Limites d'un identifiant Apple gratuit
- L'application s'ouvre pendant **7 jours**. Ensuite, recommencez l'étape 2.3 avec le même fichier et le même identifiant, sans supprimer l'application : les rapports gardés hors ligne restent.
- Trois applications installées de cette façon au plus.
- Pas d'App Store ni de TestFlight : il faut le programme Apple payant (99 $ par an).
