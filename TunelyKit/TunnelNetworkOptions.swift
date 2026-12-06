import Foundation
import NetworkExtension

/// Options réseau d'un tunnel, propres à l'appareil (non synchronisées).
/// Elles sont portées directement par la configuration VPN (`NETunnelProviderProtocol`).
public struct TunnelNetworkOptions: Equatable, Sendable {
    /// Kill switch : tout le trafic de l'appareil passe par le tunnel (`includeAllNetworks`).
    public var forceTunnel: Bool
    /// Avec le kill switch, le réseau local (imprimante, AirPlay, NAS) reste joignable hors du tunnel.
    /// Sans kill switch, iOS le laisse déjà hors du tunnel : l'option est alors sans effet.
    public var excludeLocalNetworks: Bool
    /// Le tunnel reste actif quand l'iPhone est en veille (inverse de `disconnectOnSleep`).
    public var keepAliveOnSleep: Bool

    /// Valeurs par défaut d'iOS pour une nouvelle configuration.
    public init(forceTunnel: Bool = false, excludeLocalNetworks: Bool = true, keepAliveOnSleep: Bool = true) {
        self.forceTunnel = forceTunnel
        self.excludeLocalNetworks = excludeLocalNetworks
        self.keepAliveOnSleep = keepAliveOnSleep
    }

    public init(_ proto: NETunnelProviderProtocol) {
        self.init(
            forceTunnel: proto.includeAllNetworks,
            excludeLocalNetworks: proto.excludeLocalNetworks,
            keepAliveOnSleep: !proto.disconnectOnSleep
        )
    }

    public func apply(to proto: NETunnelProviderProtocol) {
        proto.includeAllNetworks = forceTunnel
        proto.excludeLocalNetworks = excludeLocalNetworks
        proto.disconnectOnSleep = !keepAliveOnSleep
        // Notifications push et services de l'opérateur (appels Wi-Fi, SMS) restent hors du tunnel,
        // comme le veut iOS par défaut : sinon ils se coupent dès que le VPN est indisponible.
        proto.excludeAPNs = true
        proto.excludeCellularServices = true
    }

    /// Résumé affiché dans le détail du tunnel.
    public var summary: String {
        var parts: [String] = []
        if forceTunnel { parts.append("Kill switch") }
        if forceTunnel, excludeLocalNetworks { parts.append("réseau local exclu") }
        if !keepAliveOnSleep { parts.append("Coupé en veille") }
        return parts.isEmpty ? "Par défaut" : parts.joined(separator: ", ")
    }
}
