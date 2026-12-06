#if DEBUG
import Foundation
import NetworkExtension
import TunelyKit

/// Données fictives pour les captures d'écran dans le Simulateur, qui ne gère pas les VPN.
/// Activé uniquement en DEBUG, avec l'argument de lancement `-TunelyDemo`. Aucun tunnel réel n'est créé.
struct DemoData {
    struct Tunnel {
        let manager: NETunnelProviderManager
        let configuration: WireGuardConfiguration
    }

    static var isEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains("-TunelyDemo")
    }

    var tunnels: [Tunnel]
    var activeID: UUID?
    var connectedDate = Date().addingTimeInterval(-(42 * 60 + 17))

    init() {
        // Clés aléatoires, adresses de documentation (RFC 5737 / 3849) : rien de réel.
        let samples: [(String, String, String, [String])] = [
            ("Maison", "198.51.100.10:51820", "pXX/crasEdaLc5XHO0seW+/3ALMM30GTnubODcJ1YIQ=", ["0.0.0.0/0", "::/0"]),
            ("Bureau", "vpn.example.com:51820", "x499BnAIMdS14K07/6ztqK36lbKK4vTH93PdDB2JCGo=", ["10.20.0.0/16"]),
            ("Serveur Paris", "203.0.113.42:443", "hSDwCYkwp1R0i33ctD73Wg2/Og0mOBr066SpjqqbTmo=", ["0.0.0.0/0"]),
        ]
        tunnels = samples.enumerated().map { index, sample in
            var interface = WireGuardConfiguration.Interface(privateKey: "arzFiVrs3sNVnUdL1cr8M0DjC8BY4iX9cB4oM/YaKKo=")
            interface.addresses = ["10.8.0.\(index + 2)/32", "fd00:8::\(index + 2)/128"]
            interface.dnsServers = ["1.1.1.1"]
            var peer = WireGuardConfiguration.Peer(publicKey: sample.2)
            peer.endpoint = sample.1
            peer.allowedIPs = sample.3
            peer.persistentKeepalive = 25
            let configuration = WireGuardConfiguration(interface: interface, peers: [peer])

            let proto = NETunnelProviderProtocol()
            proto.providerBundleIdentifier = TunnelKind.wireGuard.providerBundleIdentifier
            proto.serverAddress = sample.1
            proto.providerConfiguration = ["tunnelID": UUID().uuidString, "kind": TunnelKind.wireGuard.rawValue]
            let manager = NETunnelProviderManager()
            manager.protocolConfiguration = proto
            manager.localizedDescription = sample.0
            return Tunnel(manager: manager, configuration: configuration)
        }
        activeID = tunnels.first?.manager.tunnelID
    }

    var stats: TunnelRuntimeStats {
        TunnelRuntimeStats(receivedBytes: 184_320_512, sentBytes: 23_871_204, lastHandshake: Date().addingTimeInterval(-38))
    }
}
#endif
