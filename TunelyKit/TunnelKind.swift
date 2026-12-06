import Foundation

public enum TunnelKind: String, Codable, Sendable, CaseIterable {
    case wireGuard = "wireguard"
    case openVPN = "openvpn"

    public var displayName: String {
        switch self {
        case .wireGuard: "WireGuard"
        case .openVPN: "OpenVPN"
        }
    }

    public var providerBundleIdentifier: String {
        switch self {
        case .wireGuard: TunelyConstants.wireGuardExtensionID
        case .openVPN: TunelyConstants.openVPNExtensionID
        }
    }

    /// Devine le type d'une configuration d'après l'extension du fichier, puis d'après son contenu.
    public static func detect(fileExtension: String?, contents: String) -> TunnelKind? {
        switch fileExtension?.lowercased() {
        case "conf": return .wireGuard
        case "ovpn": return .openVPN
        default: break
        }
        let lines = contents.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        if lines.contains("[interface]") { return .wireGuard }
        if lines.contains(where: { $0 == "client" || $0.hasPrefix("remote ") || $0 == "<ca>" }) { return .openVPN }
        return nil
    }
}

/// Résumé non secret d'un tunnel, recopié dans l'App Group pour l'extension widget.
public struct TunnelSummary: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public var name: String
    public var kind: TunnelKind

    public init(id: UUID, name: String, kind: TunnelKind) {
        self.id = id
        self.name = name
        self.kind = kind
    }
}

/// Index des tunnels dans l'App Group : aucun secret, seulement l'identifiant, le nom et le type.
public enum TunnelIndex {
    private static let key = "tunnelIndex"

    public static func load() -> [TunnelSummary] {
        guard let data = TunelyConstants.sharedDefaults?.data(forKey: key),
              let items = try? JSONDecoder().decode([TunnelSummary].self, from: data) else { return [] }
        return items
    }

    public static func save(_ items: [TunnelSummary]) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        TunelyConstants.sharedDefaults?.set(data, forKey: key)
    }
}
