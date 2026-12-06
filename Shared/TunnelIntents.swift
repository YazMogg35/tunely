import AppIntents
import TunelyKit

// Ce fichier est compilé dans l'app ET dans l'extension widget : iOS peut ainsi exécuter
// l'action de la tuile dans le processus de l'app (lancée en arrière-plan), qui a le droit
// d'enregistrer les préférences VPN.

/// Un tunnel tel que le voient les tuiles et Raccourcis. Lu depuis l'index de l'App Group :
/// identifiant, nom et type, jamais de secret.
struct TunnelEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Tunnel VPN"
    static let defaultQuery = TunnelEntityQuery()

    let id: UUID
    let name: String
    let kind: TunnelKind

    init(summary: TunnelSummary) {
        id = summary.id
        name = summary.name
        kind = summary.kind
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(kind.displayName)")
    }
}

struct TunnelEntityQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [TunnelEntity] {
        TunnelIndex.load().filter { identifiers.contains($0.id) }.map(TunnelEntity.init(summary:))
    }

    func suggestedEntities() async throws -> [TunnelEntity] {
        TunnelIndex.load()
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map(TunnelEntity.init(summary:))
    }
}

/// Configuration d'une tuile : le tunnel qu'elle pilote.
struct SelectTunnelIntent: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Choisir le tunnel"
    static let isDiscoverable = false

    @Parameter(title: "Tunnel")
    var tunnel: TunnelEntity?

    init() {}

    func perform() async throws -> some IntentResult { .result() }
}

/// Action de la tuile : active ou coupe le tunnel choisi.
struct ToggleTunnelIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Activer ou couper un tunnel"

    @Parameter(title: "Tunnel")
    var tunnel: TunnelEntity?

    @Parameter(title: "Activé")
    var value: Bool

    init() {}

    init(tunnel: TunnelEntity?) {
        self.tunnel = tunnel
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let tunnel else { throw TunnelControllerError.notFound }
        LogStore.shared.log("Tuile : \(value ? "activation" : "arrêt") de « \(tunnel.name) ».", source: "tuile")
        if value {
            try await TunnelController.start(id: tunnel.id)
        } else {
            try await TunnelController.stop(id: tunnel.id)
        }
        return .result()
    }
}
