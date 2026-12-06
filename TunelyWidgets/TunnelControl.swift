import AppIntents
import SwiftUI
import TunelyKit
import WidgetKit

@main
struct TunelyWidgetBundle: WidgetBundle {
    var body: some Widget {
        TunnelControl()
    }
}

/// Tuile du centre de contrôle : une tuile par tunnel, choisi à l'ajout.
struct TunnelControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(
            kind: TunelyConstants.tunnelControlKind,
            provider: TunnelControlValueProvider()
        ) { value in
            ControlWidgetToggle(
                value.title,
                isOn: value.isOn,
                action: ToggleTunnelIntent(tunnel: value.tunnel)
            ) { isOn in
                Label(
                    value.isWaiting ? "En attente" : isOn ? "Connecté" : "Déconnecté",
                    systemImage: isOn ? "lock.shield.fill" : "lock.shield"
                )
            }
            // Couleur du symbole à l'état actif (le rendu final reste décidé par iOS) :
            // bleu si connecté, jaune si armé à la demande mais en attente d'un réseau.
            .tint(value.isWaiting ? .yellow : .blue)
        }
        .displayName("Tunnel VPN")
        .description("Active ou coupe un tunnel Tunely.")
        .promptsForUserConfiguration()
    }
}

struct TunnelControlValue {
    var tunnel: TunnelEntity?
    var title: String
    var isOn: Bool
    var isWaiting = false
}

struct TunnelControlValueProvider: AppIntentControlValueProvider {
    func previewValue(configuration: SelectTunnelIntent) -> TunnelControlValue {
        TunnelControlValue(tunnel: configuration.tunnel, title: configuration.tunnel?.name ?? "Tunnel VPN", isOn: false)
    }

    func currentValue(configuration: SelectTunnelIntent) async throws -> TunnelControlValue {
        guard let selected = configuration.tunnel else {
            return TunnelControlValue(tunnel: nil, title: "Choisir un tunnel", isOn: false)
        }
        guard let summary = TunnelIndex.load().first(where: { $0.id == selected.id }) else {
            return TunnelControlValue(tunnel: selected, title: "Tunnel supprimé", isOn: false)
        }
        // État réel d'abord ; à défaut, dernier état écrit par l'app ou l'extension de tunnel.
        let live = await TunnelController.switchState(id: summary.id)
        let isOn = live?.isOn ?? TunnelStatusStore.isActive(summary.id) ?? false
        return TunnelControlValue(tunnel: TunnelEntity(summary: summary), title: summary.name, isOn: isOn,
                                  isWaiting: live?.isWaiting ?? false)
    }
}
