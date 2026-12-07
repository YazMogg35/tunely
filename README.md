<p align="center">
  <img src="docs/images/logo.png" alt="Tunely" width="96">
</p>

<h1 align="center">Tunely</h1>

<p align="center">
  Client VPN WireGuard et OpenVPN pour iPhone, iPad et Mac.
</p>

---

Tunely connecte l'appareil à **vos propres serveurs** WireGuard et OpenVPN. Il ne fournit aucun serveur ni service VPN, ne collecte aucune donnée et ne contient ni publicité ni suivi.

<p align="center">
  <img src="docs/images/capture-liste.jpg" alt="Liste des tunnels" width="250">
  <img src="docs/images/capture-detail.jpg" alt="Détail d'un tunnel connecté" width="250">
  <img src="docs/images/capture-options.jpg" alt="Configuration et actions d'un tunnel" width="250">
</p>

<p align="center"><sub>Captures réalisées avec des tunnels fictifs.</sub></p>

## À quoi sert l'app

- Importer un tunnel depuis un fichier `.conf` ou `.ovpn`, un QR code, ou en collant la configuration.
- Se connecter d'un geste, depuis l'app, le Centre de contrôle ou la barre des menus du Mac.
- Se connecter automatiquement selon le réseau (activation à la demande).
- Régler quelques options réseau : forcer le tunnel, exclure le réseau local, rester actif pendant la veille.
- Exporter un tunnel WireGuard et gérer ses clés.
- Synchroniser ses tunnels entre ses appareils par iCloud, de façon facultative.

## Comment ça marche

- **WireGuard** : [WireGuardKit](https://git.zx2c4.com/wireguard-apple) dans une extension de tunnel (Network Extension).
- **OpenVPN** : [Partout](https://github.com/passepartoutvpn/partout), dans une seconde extension de tunnel.
- **Stockage** : les configurations, clés et mots de passe sont conservés dans le Keychain de l'appareil.
- **iCloud (facultatif)** : chaque tunnel est copié dans la base privée de l'utilisateur, avec ses champs sensibles chiffrés de bout en bout.
- **Journal** : un journal technique reste sur l'appareil, il n'est jamais envoyé.

Le projet est écrit en Swift et SwiftUI (iOS 18, macOS 26). Le projet Xcode est généré par [XcodeGen](https://github.com/yonaskolb/XcodeGen) à partir de `project.yml`. Les identifiants de bundle, le groupe d'apps et le conteneur iCloud sont à remplacer par les vôtres pour compiler.

## Confidentialité et assistance

<https://yazmogg35.github.io/tunely/>

## Licence

GPLv3, voir [LICENSE](LICENSE). Tunely utilise Partout, sous GPLv3.
