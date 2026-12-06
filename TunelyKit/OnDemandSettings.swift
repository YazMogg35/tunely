import Foundation

/// Réglages d'activation à la demande d'un tunnel. Propres à l'appareil (non synchronisés),
/// désactivés par défaut. Aucun secret : stockés dans la configuration VPN.
public struct OnDemandSettings: Codable, Equatable, Sendable {
    public enum Policy: String, Codable, Sendable, CaseIterable {
        /// VPN sur tous les réseaux.
        case allNetworks
        /// VPN uniquement sur les réseaux choisis.
        case including
        /// VPN partout sauf sur les réseaux choisis.
        case excluding

        public var displayName: String {
            switch self {
            case .allNetworks: "Tous les réseaux"
            case .including: "Seulement sur…"
            case .excluding: "Partout sauf sur…"
            }
        }
    }

    public var policy: Policy
    public var cellular: Bool
    /// Tous les réseaux Wi-Fi (la liste des SSID est alors sans effet).
    public var anyWiFi: Bool
    public var ssids: [String]

    public init(policy: Policy = .allNetworks, cellular: Bool = false, anyWiFi: Bool = false, ssids: [String] = []) {
        self.policy = policy
        self.cellular = cellular
        self.anyWiFi = anyWiFi
        self.ssids = ssids
    }

    /// Réseaux choisis, sans doublons ni SSID vides.
    public var cleanedSSIDs: [String] {
        var seen = Set<String>()
        return ssids.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Au moins un réseau choisi quand la politique en demande.
    public var isValid: Bool {
        policy == .allNetworks || cellular || anyWiFi || !cleanedSSIDs.isEmpty
    }

    /// Résumé affiché dans le détail du tunnel.
    public var summary: String {
        guard policy != .allNetworks else { return policy.displayName }
        var parts: [String] = []
        if cellular { parts.append("cellulaire") }
        if anyWiFi {
            parts.append("tout Wi-Fi")
        } else {
            parts.append(contentsOf: cleanedSSIDs)
        }
        let list = parts.joined(separator: ", ")
        return policy == .including ? "Seulement sur : \(list)" : "Sauf sur : \(list)"
    }

    /// Règles dans l'ordre d'évaluation d'iOS (la première qui correspond s'applique).
    public var rules: [OnDemandRule] {
        switch policy {
        case .allNetworks:
            return [OnDemandRule(action: .connect, interface: .any)]
        case .including:
            return matchingRules(action: .connect) + [OnDemandRule(action: .disconnect, interface: .any)]
        case .excluding:
            return matchingRules(action: .disconnect) + [OnDemandRule(action: .connect, interface: .any)]
        }
    }

    private func matchingRules(action: OnDemandRule.Action) -> [OnDemandRule] {
        var rules: [OnDemandRule] = []
        if cellular { rules.append(OnDemandRule(action: action, interface: .cellular)) }
        if anyWiFi {
            rules.append(OnDemandRule(action: action, interface: .wiFi))
        } else if !cleanedSSIDs.isEmpty {
            rules.append(OnDemandRule(action: action, interface: .wiFi, ssids: cleanedSSIDs))
        }
        return rules
    }

    /// Décision d'iOS sur un réseau donné : la première règle qui correspond l'emporte.
    /// `ssid` est `nil` si le nom du Wi-Fi est inconnu (dans ce cas une règle par SSID ne correspond pas).
    public func action(on interface: OnDemandRule.Interface, ssid: String?) -> OnDemandRule.Action? {
        rules.first { rule in
            switch rule.interface {
            case .any: true
            case .cellular: interface == .cellular
            case .wiFi: interface == .wiFi && (rule.ssids.isEmpty || ssid.map(rule.ssids.contains) == true)
            }
        }?.action
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }

    public static func decode(_ data: Data?) -> OnDemandSettings? {
        data.flatMap { try? JSONDecoder().decode(OnDemandSettings.self, from: $0) }
    }
}

/// Règle indépendante de NetworkExtension (testable), traduite en `NEOnDemandRule` par `TunnelController`.
public struct OnDemandRule: Equatable, Sendable {
    public enum Action: Equatable, Sendable { case connect, disconnect }
    public enum Interface: Equatable, Sendable { case any, wiFi, cellular }

    public var action: Action
    public var interface: Interface
    public var ssids: [String] = []

    public init(action: Action, interface: Interface, ssids: [String] = []) {
        self.action = action
        self.interface = interface
        self.ssids = ssids
    }
}
