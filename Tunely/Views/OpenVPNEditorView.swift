import SwiftUI
import TunelyKit

/// Brouillon d'un tunnel OpenVPN : import d'un .ovpn ou modification d'un tunnel existant.
struct OpenVPNDraft: Identifiable {
    let id = UUID()
    var name: String
    var profile: OpenVPNProfile
    /// Tunnel modifié ; `nil` pour un nouveau tunnel.
    var existingID: UUID?
}

/// Saisie des secrets d'un tunnel OpenVPN, avec la configuration .ovpn modifiable.
struct OpenVPNEditorView: View {
    @Environment(TunnelListModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let draft: OpenVPNDraft
    @State private var name: String
    @State private var profile: OpenVPNProfile
    @State private var errorMessage: String?
    @State private var warnings: [String] = []
    @State private var saving = false
    @State private var showConfiguration = false

    init(draft: OpenVPNDraft) {
        self.draft = draft
        _name = State(initialValue: draft.name)
        _profile = State(initialValue: draft.profile)
        // Méthode OTP proposée d'office quand le fichier contient un static-challenge.
        if draft.existingID == nil, draft.profile.info.hasStaticChallenge, draft.profile.otpMethod == .none {
            _profile = State(initialValue: { var p = draft.profile; p.otpMethod = .encode; return p }())
        }
    }

    private var info: OpenVPNConfigInfo { profile.info }

    var body: some View {
        NavigationStack {
            Form {
                if draft.existingID == nil {
                    Section("Nom") {
                        TextField("Nom du tunnel", text: $name)
                    }
                }

                Section("Serveur") {
                    if info.remotes.isEmpty {
                        Text("Aucun serveur").foregroundStyle(.secondary)
                    }
                    ForEach(Array(info.remotes.enumerated()), id: \.offset) { _, remote in
                        LabeledContent(remote.host) {
                            Text([remote.port.map(String.init), remote.proto?.uppercased()].compactMap { $0 }.joined(separator: " · "))
                        }
                    }
                    LabeledContent("Certificats intégrés") {
                        Text(info.inlineBlocks.sorted().joined(separator: ", ").nilIfEmpty ?? "Aucun")
                    }
                }

                Section {
                    TextField("Identifiant", text: $profile.username)
                        .textContentType(.username)
                        .autocorrectionDisabled()
                        .plainTextInput()
                    SecureField("Mot de passe", text: $profile.password)
                        .textContentType(.password)
                    Picker("Code à usage unique", selection: $profile.otpMethod) {
                        ForEach(OpenVPNOTPMethod.allCases, id: \.self) { method in
                            Text(method.displayName).tag(method)
                        }
                    }
                } header: {
                    Text("Authentification")
                } footer: {
                    if info.requiresCredentials {
                        Text("Ce serveur demande un identifiant et un mot de passe (auth-user-pass).")
                    }
                    if profile.requiresOTP {
                        Text("Le code est demandé à chaque connexion et n'est jamais enregistré. Ce tunnel ne pourra pas être activé depuis la tuile ni à la demande.")
                    }
                }

                if info.hasEncryptedKey || !profile.passphrase.isEmpty {
                    Section {
                        SecureField("Phrase de passe", text: $profile.passphrase)
                    } header: {
                        Text("Clé privée chiffrée")
                    } footer: {
                        Text("Nécessaire pour déchiffrer la clé privée intégrée au fichier.")
                    }
                }

                Section {
                    DisclosureGroup("Configuration .ovpn", isExpanded: $showConfiguration) {
                        TextEditor(text: $profile.ovpn)
                            .font(.system(.caption, design: .monospaced))
                            .frame(minHeight: 280)
                            .autocorrectionDisabled()
                            .plainTextInput()
                    }
                } footer: {
                    Text("Identifiants, phrase de passe et configuration sont enregistrés dans le trousseau de cet appareil.")
                }

                if !info.errors.isEmpty || errorMessage != nil {
                    Section {
                        ForEach(info.errors + [errorMessage].compactMap { $0 }, id: \.self) { message in
                            Label(message, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                        }
                    }
                }
                if !info.warnings.isEmpty {
                    Section("Avertissements") {
                        ForEach(info.warnings, id: \.self) { message in
                            Label(message, systemImage: "info.circle")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle(draft.existingID == nil ? "Tunnel OpenVPN" : "Modifier")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { save() }
                        .disabled(saving || !info.isValid)
                }
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private func save() {
        saving = true
        errorMessage = nil
        Task {
            defer { saving = false }
            do {
                try await model.saveOpenVPN(profile, name: name, existingID: draft.existingID)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
