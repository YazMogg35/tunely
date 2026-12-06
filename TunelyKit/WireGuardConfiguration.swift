import Foundation
import CryptoKit

/// Configuration WireGuard au format wg-quick, indépendante de WireGuardKit
/// (pour pouvoir la tester et la manipuler dans l'app sans compiler wireguard-go).
public struct WireGuardConfiguration: Equatable, Sendable {
    public struct Interface: Equatable, Sendable {
        public var privateKey: String
        public var addresses: [String] = []
        public var dnsServers: [String] = []
        public var dnsSearchDomains: [String] = []
        public var listenPort: UInt16?
        public var mtu: UInt16?

        public init(privateKey: String) {
            self.privateKey = privateKey
        }
    }

    public struct Peer: Equatable, Sendable {
        public var publicKey: String
        public var presharedKey: String?
        public var allowedIPs: [String] = []
        public var endpoint: String?
        public var persistentKeepalive: UInt16?

        public init(publicKey: String) {
            self.publicKey = publicKey
        }
    }

    public var interface: Interface
    public var peers: [Peer]

    public init(interface: Interface, peers: [Peer]) {
        self.interface = interface
        self.peers = peers
    }

    /// Premier endpoint trouvé, affiché comme « serveur » dans les Réglages iOS.
    public var primaryEndpoint: String? {
        peers.lazy.compactMap(\.endpoint).first
    }

    /// Clé publique dérivée de la clé privée (X25519).
    public var interfacePublicKey: String? {
        guard let raw = Data(base64Encoded: interface.privateKey), raw.count == 32,
              let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw) else { return nil }
        return key.publicKey.rawRepresentation.base64EncodedString()
    }

    /// Nouvelle clé privée X25519 aléatoire (générateur sécurisé du système), encodée en base64.
    public static func generatePrivateKey() -> String {
        Curve25519.KeyAgreement.PrivateKey().rawRepresentation.base64EncodedString()
    }

    /// Copie de la configuration avec une nouvelle paire de clés. Le reste (adresses, pairs) est inchangé :
    /// la nouvelle clé publique doit être déclarée sur le serveur.
    public func withNewKeyPair() -> WireGuardConfiguration {
        var copy = self
        copy.interface.privateKey = Self.generatePrivateKey()
        return copy
    }

    /// Sérialise au format wg-quick.
    public func wgQuickConfig() -> String {
        var lines = ["[Interface]", "PrivateKey = \(interface.privateKey)"]
        if !interface.addresses.isEmpty {
            lines.append("Address = \(interface.addresses.joined(separator: ", "))")
        }
        let dns = interface.dnsServers + interface.dnsSearchDomains
        if !dns.isEmpty {
            lines.append("DNS = \(dns.joined(separator: ", "))")
        }
        if let port = interface.listenPort { lines.append("ListenPort = \(port)") }
        if let mtu = interface.mtu { lines.append("MTU = \(mtu)") }

        for peer in peers {
            lines.append("")
            lines.append("[Peer]")
            lines.append("PublicKey = \(peer.publicKey)")
            if let psk = peer.presharedKey { lines.append("PresharedKey = \(psk)") }
            if !peer.allowedIPs.isEmpty {
                lines.append("AllowedIPs = \(peer.allowedIPs.joined(separator: ", "))")
            }
            if let endpoint = peer.endpoint { lines.append("Endpoint = \(endpoint)") }
            if let keepalive = peer.persistentKeepalive { lines.append("PersistentKeepalive = \(keepalive)") }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func isValidKey(_ string: String) -> Bool {
        string.count == 44 && Data(base64Encoded: string)?.count == 32
    }
}
