import NetworkExtension
import SwiftUI
import TunelyKit

/// Réglage de l'activation à la demande d'un tunnel (désactivée par défaut).
struct OnDemandView: View {
    @Environment(TunnelListModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let tunnelID: UUID

    @State private var enabled = false
    @State private var settings = OnDemandSettings()
    @State private var loaded = false
    @State private var saving = false
    @State private var errorMessage: String?
    @State private var newSSID = ""
    @State private var showAddSSID = false
    @State private var currentSSID: String?

    var body: some View {
        Form {
            Section {
                Toggle("Activation à la demande", isOn: $enabled)
                    .tint(.accentColor)
            } footer: {
                Text("Quand l'interrupteur du tunnel est activé, iOS le connecte et le déconnecte tout seul selon le réseau ; il devient jaune quand il attend un réseau autorisé. Couper l'interrupteur (app, tuile ou Réglages) suspend l'activation à la demande jusqu'à sa réactivation.")
            }

            if enabled {
                Section {
                    Picker("Politique", selection: $settings.policy) {
                        ForEach(OnDemandSettings.Policy.allCases, id: \.self) { policy in
                            Text(policy.displayName).tag(policy)
                        }
                    }
                } footer: {
                    Text(policyFooter)
                }

                if settings.policy != .allNetworks {
                    Section("Réseaux") {
                        #if os(iOS)
                        Toggle("Cellulaire", isOn: $settings.cellular)
                        #endif
                        Toggle("Tous les réseaux Wi-Fi", isOn: $settings.anyWiFi)
                    }
                    .tint(.accentColor)

                    if !settings.anyWiFi {
                        Section {
                            ForEach(settings.ssids, id: \.self) { ssid in
                                Label(ssid, systemImage: "wifi")
                            }
                            .onDelete { settings.ssids.remove(atOffsets: $0) }
                            if let currentSSID, !settings.ssids.contains(currentSSID) {
                                Button("Ajouter « \(currentSSID) » (réseau actuel)", systemImage: "plus.circle") {
                                    settings.ssids.append(currentSSID)
                                }
                            }
                            Button("Ajouter un SSID", systemImage: "plus") {
                                newSSID = ""
                                showAddSSID = true
                            }
                        } header: {
                            Text("Wi-Fi")
                        } footer: {
                            Text("Nom exact du réseau, majuscules comprises.")
                        }
                    }
                }
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }

            Section("Bon à savoir") {
                Label("iOS n'applique l'activation à la demande qu'à un seul tunnel : l'activer ici la retire des autres.", systemImage: "info.circle")
                Label("Un tunnel OpenVPN qui demande un code à usage unique ne peut pas s'activer à la demande.", systemImage: "key")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .navigationTitle("À la demande")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Enregistrer") { save() }
                    .disabled(saving || !loaded || (enabled && !settings.isValid))
            }
        }
        .alert("Ajouter un SSID", isPresented: $showAddSSID) {
            TextField("Nom du réseau", text: $newSSID)
                .autocorrectionDisabled()
                .plainTextInput()
            Button("Annuler", role: .cancel) {}
            Button("Ajouter") {
                let ssid = newSSID.trimmingCharacters(in: .whitespaces)
                if !ssid.isEmpty, !settings.ssids.contains(ssid) { settings.ssids.append(ssid) }
            }
        }
        .task {
            guard !loaded, let manager = model.tunnel(tunnelID)?.manager else { return }
            settings = manager.onDemandSettings ?? OnDemandSettings()
            enabled = manager.isOnDemandWanted
            loaded = true
            currentSSID = await CurrentNetwork.currentSSID()
        }
    }

    private var policyFooter: String {
        switch settings.policy {
        case .allNetworks: "Le tunnel reste connecté sur tous les réseaux."
        case .including: "Le tunnel se connecte sur les réseaux choisis et se coupe ailleurs."
        case .excluding: "Le tunnel se connecte partout, sauf sur les réseaux choisis (par exemple le Wi-Fi de la maison)."
        }
    }

    private func save() {
        saving = true
        errorMessage = nil
        Task {
            defer { saving = false }
            do {
                try await model.setOnDemand(tunnelID, settings: settings, enabled: enabled)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
