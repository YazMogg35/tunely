import SwiftUI
import TunelyKit

struct SettingsView: View {
    @Environment(TunnelListModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var confirmEnable = false
    #if os(macOS)
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var launchError: String?
    #endif

    var body: some View {
        NavigationStack {
            Form {
                #if os(macOS)
                Section {
                    Toggle("Ouvrir à l'ouverture de session", isOn: Binding(
                        get: { launchAtLogin },
                        set: { enabled in
                            do {
                                try LaunchAtLogin.set(enabled)
                                launchError = nil
                            } catch {
                                launchError = error.localizedDescription
                            }
                            launchAtLogin = LaunchAtLogin.isEnabled
                        }
                    ))
                    if let launchError {
                        Label(launchError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text("Mac")
                } footer: {
                    Text("Tunely reste dans la barre des menus pour connecter un tunnel en un clic, même fenêtre fermée.")
                }
                #endif

                Section {
                    Toggle("Synchroniser via iCloud", isOn: Binding(
                        get: { model.iCloudSyncEnabled },
                        set: { enabled in
                            if enabled {
                                confirmEnable = true
                            } else {
                                Task { await model.setICloudSync(false) }
                            }
                        }
                    ))
                    .tint(.accentColor)

                    if model.iCloudSyncEnabled {
                        LabeledContent("Dernière synchronisation") {
                            if let date = model.lastICloudSync {
                                Text(date.formatted(.relative(presentation: .named)))
                            } else {
                                Text("Jamais")
                            }
                        }
                        if let error = model.lastICloudError {
                            Label(error, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                        }
                        Button("Synchroniser maintenant", systemImage: "arrow.triangle.2.circlepath") {
                            Task { await model.syncICloud() }
                        }
                        .disabled(model.isSyncing)
                    }
                } header: {
                    Text("iCloud")
                } footer: {
                    Text("""
                    Les tunnels, clés comprises, sont copiés dans votre iCloud privé, chiffrés de bout en bout : \
                    Apple ne peut pas les lire. Ouvrez Tunely sur vos autres appareils pour y recréer les tunnels. \
                    Réglage propre à cet appareil, désactivé par défaut.
                    """)
                }

                Section("Bon à savoir") {
                    Label("Ne connectez pas deux appareils en même temps avec la même configuration WireGuard : ils partagent la même clé et se coupent mutuellement.", systemImage: "exclamationmark.triangle")
                    Label("iCloud doit être activé pour Tunely dans Réglages › [votre nom] › iCloud. Le chiffrement de bout en bout s'appuie sur le trousseau iCloud.", systemImage: "key.icloud")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)

                Section {
                    LabeledContent("Version", value: Self.version)
                }
            }
            .navigationTitle("Réglages")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
            .confirmationDialog("Activer la synchronisation iCloud ?", isPresented: $confirmEnable, titleVisibility: .visible) {
                Button("Activer") { Task { await model.setICloudSync(true) } }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Les clés privées de vos tunnels quitteront cet appareil pour votre iCloud (chiffrées de bout en bout) et vos autres appareils.")
            }
        }
    }

    /// Version affichée (MARKETING_VERSION), sans le numéro de build.
    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }
}
