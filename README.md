# Tunely

Client VPN natif (SwiftUI) pour WireGuard et OpenVPN : app iPhone avec une tuile par tunnel dans le centre de contrôle, et app Mac avec connexion rapide depuis la barre des menus.

> **État : étape 4 (activation à la demande).** WireGuard, la tuile, la synchronisation iCloud et OpenVPN sont validés sur iPhone ; l'activation à la demande est à valider.

## Prérequis

| Outil | Version testée | Installation |
|---|---|---|
| Xcode | 27.2 | App Store |
| XcodeGen | 2.46 | `brew install xcodegen` |
| Go | 1.27 | `brew install go` (compile wireguard-go) |
| Compte Apple Developer | **payant** | L'équipe personnelle gratuite n'a pas accès à Network Extensions |

## Structure

| Dossier / cible | Rôle |
|---|---|
| `Tunely/` | App SwiftUI : liste, import (Fichiers, partage, QR code, texte), détail, journal |
| `TunelyKit/` | Framework partagé : modèles, parseur wg-quick, Keychain, journal masqué, `TunnelController` |
| `WireGuardTunnel/` | Extension Packet Tunnel (`NEPacketTunnelProvider` + WireGuardKit) |
| `OpenVPNTunnel/` | Extension Packet Tunnel OpenVPN (`NEPacketTunnelProvider` + Partout) |
| `OpenVPNShared/` | Pont vers Partout (construction du profil, messages d'erreur), compilé dans l'app et l'extension OpenVPN |
| `TunelyWidgets/` | Extension widget : tuile `ControlWidgetToggle` configurable (une par tunnel) |
| `Shared/` | App Intents (entité tunnel, configuration et action de la tuile), compilés dans l'app et le widget |
| `WireGuardGoBridge` | Cible « External Build System » : compile `libwg-go.a` avec `make` |
| `TunelyMac`, `WireGuardTunnelMac`, `OpenVPNTunnelMac`, `WireGuardGoBridgeMac` | Mêmes sources, compilées pour macOS 26 (mêmes identifiants de bundle). `Tunely/Mac/` contient le menu de la barre des menus |
| `TunelyKitTests/` | Tests (Swift Testing) du parseur, des statistiques et du masquage |
| `Vendor/wireguard-apple/` | Copie locale de WireGuardKit (MIT). Deux correctifs pour Xcode 27, décrits dans son `Package.swift` |
| `Vendor/TunelyPartout/` | Paquet qui fige Partout 0.176.3 (GPLv3) et son cœur natif précompilé `PartoutNative.xcframework`, vérifié par somme SHA-256 |

Le fichier `Tunely.xcodeproj` est **généré** à partir de `project.yml` : ne le modifiez pas à la main.

## Configuration Xcode

```bash
xcodegen generate
open Tunely.xcodeproj
```

Signature : indiquez votre équipe Apple (`DEVELOPMENT_TEAM`) dans `project.yml`, sous `settings.base`, puis relancez `xcodegen generate`. Les identifiants de bundle (`fr.antho88.*`), le groupe d'apps et le conteneur iCloud sont à remplacer par les vôtres : les capacités réseau (Network Extension) et iCloud demandent un compte développeur payant.

Capabilities (déclarées dans `project.yml`, appliquées par la signature automatique) :

| Capability | App | WireGuardTunnel | OpenVPNTunnel | TunelyWidgets |
|---|---|---|---|---|
| Network Extensions → Packet Tunnel | ✓ | ✓ | ✓ | ✓ (lecture de l'état) |
| App Groups → `group.fr.antho88.tunely` | ✓ | ✓ | ✓ | ✓ |
| Keychain Sharing → `fr.antho88.tunely.shared` | ✓ | ✓ | ✓ | ✓ |
| iCloud → CloudKit `iCloud.fr.antho88.tunely` | ✓ | | | |
| Access Wi-Fi Information | ✓ | | | |

## Tests

```bash
xcodebuild test -project Tunely.xcodeproj -scheme TunelyKit -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

## Installation sur iPhone

1. Branchez l'iPhone et activez le **mode développeur** (Réglages › Confidentialité et sécurité).
2. Dans Xcode, choisissez le schéma **Tunely** et votre iPhone, puis ⌘R.
3. Au premier tunnel enregistré, iOS demande l'autorisation d'**ajouter des configurations VPN** : acceptez.

La première compilation télécharge les modules Go de wireguard-go ainsi que Partout et son framework natif (≈ 38 Mo) : une connexion réseau est nécessaire.

## App Mac

Schéma **TunelyMac** (macOS 26 ou plus) :

```bash
xcodebuild build -scheme TunelyMac -destination 'platform=macOS' -allowProvisioningUpdates
```

- **Barre des menus** : le tunnel du logo, vide (inactif), à demi éclairé (connexion), éclairé (connecté). Le menu affiche l'état, un interrupteur par tunnel, « Gérer les tunnels… », l'import de fichiers et « Quitter ».
- **Fenêtre** : mêmes écrans que sur iPhone. L'icône du Dock n'apparaît que fenêtre ouverte ; fenêtre fermée, Tunely reste dans la barre des menus.
- **Ouvrir à l'ouverture de session** : dans Réglages (élément de connexion macOS).
- **iCloud** : avec la synchronisation activée des deux côtés, les tunnels de l'iPhone apparaissent sur le Mac. Ne connectez pas le même tunnel WireGuard sur les deux appareils à la fois (même clé).
- **Export** : panneau Enregistrer (fichier lisible par vous seul) ou QR code. Pas de scanner de QR code sur Mac.
- La première compilation enregistre le Mac dans le compte développeur (profils de développement).

## Clés WireGuard

- Détail du tunnel › section Interface : la **clé publique** (dérivée de la clé privée) se copie d'un geste, pour la déclarer sur le serveur.
- **Générer une nouvelle paire de clés** remplace la clé privée (X25519, générateur aléatoire du système via CryptoKit) après confirmation. Le tunnel ne fonctionne plus tant que la nouvelle clé publique n'est pas déclarée sur le serveur ; elle s'affiche aussitôt, prête à copier. Si la synchronisation iCloud est active, la nouvelle clé part aussi sur les autres appareils.

## Export

Détail du tunnel › **Exporter**, après une confirmation qui rappelle que les clés quittent l'app :

- **Fichier** `.conf` (WireGuard) ou `.ovpn` (OpenVPN, fichier d'origine), via la feuille de partage. Le fichier temporaire est protégé (`completeFileProtection`) et supprimé dès la feuille fermée. Pour OpenVPN, identifiant, mot de passe et phrase de passe ne sont pas exportés.
- **QR code** (WireGuard) : lisible par Tunely ou l'app WireGuard sur un autre appareil. Il contient la clé privée : à ne montrer qu'à l'appareil à configurer.

## OpenVPN

- Import d'un `.ovpn` depuis Fichiers, la feuille de partage ou par collage. Les certificats et clés doivent être **intégrés** au fichier (blocs `<ca>`, `<cert>`, `<key>`, `<tls-auth>`, `<tls-crypt>`…) : un chemin vers un fichier externe est refusé avec un message.
- Avant l'enregistrement, Tunely affiche les serveurs et demande ce qui manque : identifiant et mot de passe (`auth-user-pass`), phrase de passe d'une clé chiffrée, méthode OTP. La configuration est ensuite analysée par Partout (algorithmes, options, phrase de passe).
- **OTP** : « ajouté au mot de passe » ou « challenge SCRV1 » (`static-challenge`). Le code est demandé à chaque connexion depuis l'app et transmis à l'extension au démarrage, sans jamais être enregistré.
- Statistiques : durée et trafic. Le « dernier handshake » est propre à WireGuard.
- Mode TAP, scripts (`up`, `down`…) et fichiers d'identifiants externes ne sont pas pris en charge (avertissement ou erreur à l'import).

## Activation à la demande

Détail du tunnel › **Activation à la demande**. Désactivée par défaut, réglage propre à l'appareil (non synchronisé).

| Politique | Comportement |
|---|---|
| Tous les réseaux | Le tunnel reste connecté partout |
| Seulement sur… | Connecté sur les réseaux choisis (cellulaire, tout Wi-Fi, SSID), coupé ailleurs |
| Partout sauf sur… | Connecté partout sauf sur les réseaux choisis (par exemple le Wi-Fi de la maison) |

- Les règles sont traduites en `NEOnDemandRuleConnect` / `NEOnDemandRuleDisconnect` (`OnDemandSettings.rules`, testé), évaluées par iOS dans l'ordre.
- « Ajouter le réseau actuel » lit le SSID avec `NEHotspotNetwork.fetchCurrent()` (capability *Access Wi-Fi Information*). iOS ne donne le SSID qu'à une app qui a une configuration VPN active ; sinon, saisissez-le à la main.
- Comme dans l'app WireGuard officielle, l'**interrupteur** du tunnel (app et tuile) arme l'activation à la demande : il reste activé tant qu'elle est armée, en **bleu** si le tunnel est connecté, en **jaune** (« En attente d'un réseau ») si le réseau actuel est exclu par les règles.
- Couper l'interrupteur (app, tuile, Réglages iOS) désarme l'activation à la demande, sinon iOS relancerait aussitôt le tunnel ; les règles sont conservées et le prochain allumage la réarme.

## Options réseau

Détail du tunnel › **Options réseau**. Réglages propres à l'appareil, portés par la configuration VPN :

| Option | Propriété iOS | Par défaut |
|---|---|---|
| Forcer le tunnel (kill switch) | `includeAllNetworks` | Non |
| Exclure le réseau local (avec le kill switch) | `excludeLocalNetworks` | Oui |
| Garder actif pendant la veille | `disconnectOnSleep` (inversé) | Oui |

- Avec le kill switch, les notifications push (`excludeAPNs`) et les services de l'opérateur (`excludeCellularServices`) restent hors du tunnel, comme le prévoit iOS.
- Sans kill switch, iOS laisse déjà le réseau local hors du tunnel : l'option n'est proposée qu'avec le kill switch.
- Modifier ces options redémarre le tunnel s'il est connecté.

## Tuile du centre de contrôle

1. Ouvrez Tunely au moins une fois après l'import des tunnels : l'app publie la liste des tunnels dans l'App Group.
2. Centre de contrôle › **+** › Ajouter une commande › **Tunely – Tunnel VPN**, puis choisissez le tunnel. Répétez pour chaque tunnel.
3. Toucher la tuile active ou coupe le tunnel ; activer un tunnel coupe celui en cours.

Synchronisation des tuiles :
- l'extension de tunnel redessine toutes les tuiles à chaque démarrage et arrêt, y compris quand le changement vient des Réglages iOS ou d'une autre tuile, app fermée ;
- l'app fait de même à chaque changement d'état qu'elle observe ;
- la tuile lit l'état réel du VPN ; à défaut, le dernier état enregistré dans l'App Group.

## Synchronisation iCloud (optionnelle)

Réglages (roue dentée) › **Synchroniser via iCloud**. Désactivée par défaut, réglage propre à chaque appareil.

- Chaque tunnel est un enregistrement **CloudKit** dans la base privée de l'utilisateur (conteneur `iCloud.fr.antho88.tunely`, zone `Tunnels`, type `Tunnel`). Nom, type et configuration (clés comprises) sont dans `encryptedValues` : **chiffrés de bout en bout**, illisibles par Apple. Seule la date de modification (`modifiedAt`) est en clair.
- Tunely apparaît dans Réglages › [votre nom] › iCloud › Applications utilisant iCloud ; couper Tunely à cet endroit suspend la synchro (message d'erreur dans les Réglages de l'app).
- Les clés de chiffrement CloudKit dépendent du trousseau iCloud : si celui-ci est réinitialisé, les copies iCloud deviennent illisibles. Les tunnels locaux ne sont pas touchés ; ils sont renvoyés à la synchro suivante.
- Une suppression faite hors ligne est mise en attente et retentée à la synchro suivante.
- **Avant la publication sur l'App Store**, déployer le schéma CloudKit en production : [CloudKit Console](https://icloud.developer.apple.com) › conteneur `iCloud.fr.antho88.tunely` › Schema › Deploy Schema Changes. Les builds de développement utilisent l'environnement Development, créé automatiquement au premier envoi.
- iOS ne synchronise pas les configurations VPN : chaque appareil recrée ses tunnels quand Tunely passe au premier plan. Ajouts, modifications et suppressions ne s'appliquent donc qu'à l'ouverture de l'app.
- Conflit : la modification la plus récente l'emporte (`SyncPlanner`, testé).
- Désactiver la synchro sur un appareil ne supprime pas les copies iCloud (les autres appareils en dépendent).
- **Une même configuration WireGuard ne doit pas être connectée sur deux appareils en même temps** : même clé, connexions qui se coupent.

## Sécurité

- Les configurations complètes (clés, mots de passe) sont stockées dans le Keychain partagé, avec `AfterFirstUnlockThisDeviceOnly` : pas de sauvegarde. Le système n'en garde qu'une référence persistante (`passwordReference`). Seule la synchronisation iCloud, si vous l'activez, en place une copie chiffrée de bout en bout dans CloudKit.
- L'App Group ne contient que des données non secrètes : l'index des tunnels (identifiant, nom, type) et le journal.
- Le journal passe par `Redactor`, qui masque clés, blocs PEM, mots de passe et OTP. L'extension ne renvoie à l'app que des compteurs, jamais la sortie UAPI brute.
- Une configuration reçue via « Ouvrir dans Tunely » est supprimée de `Documents/Inbox` après l'import.
- Aucune télémétrie, aucune connexion réseau hors du tunnel lui-même.

## Limites d'iOS

- **Simulateur** : iOS n'y exécute pas les tunnels, et wireguard-go ne se compile que pour un appareil réel. L'app se teste sur iPhone ; les tests du framework tournent sur le Simulateur.
- **Un seul VPN actif à la fois** : activer un tunnel coupe d'abord celui en cours.
- **Apparence de la tuile** : iOS impose le rendu. Tunely choisit le titre (nom du tunnel), le symbole selon l'état et la teinte bleue de l’état actif. En petite taille, iOS n'affiche que le symbole, sans le nom.
- **Tuile et arrêt brutal** : si iOS tue l'extension de tunnel (mémoire, plantage), aucun code ne s'exécute ; la tuile se corrige au prochain affichage du centre de contrôle.
- **Statistiques** (trafic, dernier handshake) : disponibles seulement quand l'app est ouverte, via `sendProviderMessage`.
- **Kill switch** : tant que le tunnel se connecte ou se reconnecte, aucun trafic ne sort (c'est le but). Certaines fonctions qui passent par le réseau local, comme AirDrop ou CarPlay sans fil, peuvent être gênées si le réseau local n'est pas exclu.
- **Activation à la demande sur un seul tunnel** : iOS ne l'applique qu'à la configuration VPN active. L'activer sur un tunnel la retire des autres, et activer un autre tunnel à la main la suspend.
- **OpenVPN avec OTP** : ni la tuile ni l'activation à la demande ne peuvent demander un code. Activer un tel tunnel depuis la tuile affiche une erreur invitant à ouvrir Tunely.
- **Directives wg-quick** `PreUp`, `PostUp`, `PreDown`, `PostDown`, `Table`, `SaveConfig`, `FwMark` : ignorées avec un avertissement, car iOS n'exécute pas de scripts.

## Limites de macOS

- **SSID** : macOS ne donne le nom du Wi-Fi qu'aux apps autorisées à utiliser la localisation. Tunely ne la demande pas : saisissez les SSID à la main dans l'activation à la demande. Les règles elles-mêmes fonctionnent (macOS les évalue).
- **Cellulaire** : pas de règle cellulaire sur Mac.
- **Pas de tuile** pour l'instant dans le centre de contrôle du Mac : la barre des menus la remplace.

## Licences et App Store

- WireGuardKit et wireguard-go : MIT.
- OpenVPN : **Partout 0.176.3, GPLv3** (le code de Tunely qui l'utilise relève donc aussi de la GPLv3). Selon son README, la GPL est incompatible avec une distribution sur l'App Store : il faudra une **licence commerciale** Partout avant de publier.
- La règle 5.4 de l'App Store impose qu'une app VPN soit publiée par un compte développeur **organisation**, pas individuel.

## Licence

Tunely est distribué sous licence GNU GPL v3 (voir `LICENSE`), en cohérence avec Partout (GPLv3) qui fournit le support OpenVPN. WireGuardKit est sous licence MIT.

Assistance et politique de confidentialité : <https://yazmogg35.github.io/tunely/>
