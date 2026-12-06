import SwiftUI
import TunelyKit

/// Kill switch, réseau local et veille d'un tunnel.
struct NetworkOptionsView: View {
    @Environment(TunnelListModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let tunnelID: UUID

    @State private var options = TunnelNetworkOptions()
    @State private var loaded = false
    @State private var saving = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                Toggle("Forcer le tunnel (kill switch)", isOn: $options.forceTunnel)
            } footer: {
                Text("Tout le trafic de l'iPhone passe par le tunnel. S'il se coupe ou se reconnecte, plus rien ne sort jusqu'à son retour. Les notifications et les services de l'opérateur (appels, SMS) restent hors du tunnel.")
            }

            if options.forceTunnel {
                Section {
                    Toggle("Exclure le réseau local", isOn: $options.excludeLocalNetworks)
                } footer: {
                    Text("L'imprimante, AirPlay ou le NAS du réseau Wi-Fi restent joignables hors du tunnel. Sans kill switch, iOS les laisse déjà hors du tunnel.")
                }
            }

            Section {
                Toggle("Garder actif pendant la veille", isOn: $options.keepAliveOnSleep)
            } footer: {
                Text("Désactivé, iOS coupe le tunnel quand l'iPhone se met en veille et le reconnecte au réveil : un peu plus d'autonomie, mais une reconnexion à chaque réveil.")
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }

            Section {
                Label("Si le tunnel est connecté, iOS le redémarre pour appliquer les changements.", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .tint(.accentColor)
        .navigationTitle("Options réseau")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Enregistrer") { save() }
                    .disabled(saving || !loaded)
            }
        }
        .task {
            guard !loaded, let manager = model.tunnel(tunnelID)?.manager else { return }
            options = TunnelController.networkOptions(of: manager)
            loaded = true
        }
    }

    private func save() {
        saving = true
        errorMessage = nil
        Task {
            defer { saving = false }
            do {
                try await model.setNetworkOptions(tunnelID, options: options)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
