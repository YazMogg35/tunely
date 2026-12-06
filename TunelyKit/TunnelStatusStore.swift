import Foundation
import WidgetKit

/// Dernier état connu de chaque tunnel, recopié dans l'App Group.
/// Écrit par l'extension de tunnel (démarrage, arrêt) et par l'app ; lu par les tuiles
/// quand l'état réel n'est pas accessible. Aucun secret : identifiant et booléen.
public enum TunnelStatusStore {
    private static let key = "tunnelActive"

    public static func setActive(_ active: Bool, for id: UUID) {
        guard let defaults = TunelyConstants.sharedDefaults else { return }
        var states = defaults.dictionary(forKey: key) as? [String: Bool] ?? [:]
        states[id.uuidString] = active
        defaults.set(states, forKey: key)
    }

    public static func isActive(_ id: UUID) -> Bool? {
        (TunelyConstants.sharedDefaults?.dictionary(forKey: key) as? [String: Bool])?[id.uuidString]
    }

    public static func remove(_ id: UUID) {
        guard let defaults = TunelyConstants.sharedDefaults else { return }
        var states = defaults.dictionary(forKey: key) as? [String: Bool] ?? [:]
        states[id.uuidString] = nil
        defaults.set(states, forKey: key)
    }
}

/// Demande à iOS de redessiner toutes les tuiles Tunely du centre de contrôle.
public enum ControlRefresher {
    public static func reloadTunnelControls() {
        ControlCenter.shared.reloadControls(ofKind: TunelyConstants.tunnelControlKind)
    }
}
