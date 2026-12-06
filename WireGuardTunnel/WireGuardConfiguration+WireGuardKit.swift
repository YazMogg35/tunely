import Foundation
import TunelyKit
import WireGuardKit

extension WireGuardConfiguration {
    /// Convertit le modèle Tunely (déjà validé par le parseur) en configuration WireGuardKit.
    func wireGuardKitConfiguration() throws -> TunnelConfiguration {
        guard let privateKey = PrivateKey(base64Key: interface.privateKey) else {
            throw TunnelProviderError.invalidConfiguration("clé privée")
        }
        var wgInterface = InterfaceConfiguration(privateKey: privateKey)
        wgInterface.addresses = try interface.addresses.map {
            guard let range = IPAddressRange(from: $0) else { throw TunnelProviderError.invalidConfiguration("adresse \($0)") }
            return range
        }
        wgInterface.dns = try interface.dnsServers.map {
            guard let server = DNSServer(from: $0) else { throw TunnelProviderError.invalidConfiguration("DNS \($0)") }
            return server
        }
        wgInterface.dnsSearch = interface.dnsSearchDomains
        wgInterface.listenPort = interface.listenPort
        wgInterface.mtu = interface.mtu

        let wgPeers: [PeerConfiguration] = try peers.enumerated().map { index, peer in
            guard let publicKey = PublicKey(base64Key: peer.publicKey) else {
                throw TunnelProviderError.invalidConfiguration("clé publique du pair \(index + 1)")
            }
            var wgPeer = PeerConfiguration(publicKey: publicKey)
            if let psk = peer.presharedKey {
                guard let key = PreSharedKey(base64Key: psk) else {
                    throw TunnelProviderError.invalidConfiguration("clé partagée du pair \(index + 1)")
                }
                wgPeer.preSharedKey = key
            }
            wgPeer.allowedIPs = try peer.allowedIPs.map {
                guard let range = IPAddressRange(from: $0) else { throw TunnelProviderError.invalidConfiguration("IP autorisée \($0)") }
                return range
            }
            if let endpoint = peer.endpoint {
                guard let parsed = Endpoint(from: endpoint) else {
                    throw TunnelProviderError.invalidConfiguration("endpoint du pair \(index + 1)")
                }
                wgPeer.endpoint = parsed
            }
            wgPeer.persistentKeepAlive = peer.persistentKeepalive
            return wgPeer
        }
        return TunnelConfiguration(name: nil, interface: wgInterface, peers: wgPeers)
    }
}
