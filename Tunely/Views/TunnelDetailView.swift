import SwiftUI
import TunelyKit

struct TunnelDetailView: View {
    @Environment(TunnelListModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let tunnelID: UUID

    @State private var configuration: WireGuardConfiguration?
    @State private var openVPN: OpenVPNProfile?
    @State private var stats: TunnelRuntimeStats?
    @State private var showRename = false
    @State private var newName = ""
    @State private var showEditor = false
    @State private var confirmDelete = false
    @State private var confirmNewKeys = false
    @State private var newPublicKey: String?
    @State private var confirmExport = false
    @State private var fileExport: TunnelExport?
    @State private var qrExport: TunnelExport?

    var body: some View {
        if let tunnel = model.tunnel(tunnelID) {
            content(tunnel)
        } else {
            // Tunnel supprimé ailleurs (autre appareil via iCloud, Réglages iOS) : retour à l'accueil.
            ContentUnavailableView("Tunnel introuvable", systemImage: "questionmark.circle")
                .task { dismiss() }
        }
    }

    @ViewBuilder
    private func content(_ tunnel: TunnelItem) -> some View {
        Form {
            Section("État") {
                Toggle(isOn: Binding(
                    get: { tunnel.isSwitchedOn },
                    set: { active in Task { await model.setActive(tunnel.id, active) } }
                )) {
                    Text(tunnel.statusTitle)
                }
                .tint(tunnel.switchTint)
                .disabled(tunnel.status == .disconnecting)

                if tunnel.status == .connected, let since = tunnel.connectedDate {
                    LabeledContent("Durée") {
                        Text(timerInterval: since...Date.distantFuture, countsDown: false)
                            .monospacedDigit()
                    }
                }
                if tunnel.status == .connected, let stats {
                    LabeledContent("Reçu", value: Int64(clamping: stats.receivedBytes).formatted(.byteCount(style: .file)))
                    LabeledContent("Envoyé", value: Int64(clamping: stats.sentBytes).formatted(.byteCount(style: .file)))
                    if tunnel.kind == .wireGuard {
                        LabeledContent("Dernier handshake") {
                            if let handshake = stats.lastHandshake {
                                Text(handshake.formatted(.relative(presentation: .named)))
                            } else {
                                Text("Aucun")
                            }
                        }
                    }
                }
            }

            if let configuration {
                InterfaceSection(configuration: configuration)
                ForEach(Array(configuration.peers.enumerated()), id: \.offset) { index, peer in
                    PeerSection(index: index, peer: peer)
                }
            }
            if let openVPN {
                OpenVPNSection(profile: openVPN)
            }

            Section {
                NavigationLink {
                    NetworkOptionsView(tunnelID: tunnel.id)
                } label: {
                    LabeledContent("Options réseau", value: TunnelController.networkOptions(of: tunnel.manager).summary)
                }
                NavigationLink {
                    OnDemandView(tunnelID: tunnel.id)
                } label: {
                    LabeledContent("Activation à la demande") {
                        if tunnel.manager.isOnDemandWanted, let settings = tunnel.manager.onDemandSettings {
                            Text(settings.summary)
                        } else {
                            Text("Désactivée")
                        }
                    }
                }
            }

            Section {
                Button("Renommer", systemImage: "pencil") {
                    newName = tunnel.name
                    showRename = true
                }
                if configuration != nil {
                    // Dialogues attachés à leur bouton : sur iOS 26 ils s'affichent en bulle ancrée à l'élément.
                    Button("Générer une nouvelle paire de clés", systemImage: "key.viewfinder") { confirmNewKeys = true }
                        .confirmationDialog("Générer une nouvelle paire de clés ?", isPresented: $confirmNewKeys, titleVisibility: .visible) {
                            Button("Générer", role: .destructive) {
                                Task {
                                    do {
                                        newPublicKey = try await model.regenerateKeys(tunnelID)
                                    } catch {
                                        model.alert = AlertItem(title: "Génération impossible", message: error.localizedDescription)
                                    }
                                }
                            }
                        } message: {
                            Text("L'ancienne clé privée sera effacée. Le tunnel ne fonctionnera plus tant que la nouvelle clé publique n'aura pas été déclarée sur le serveur (champ PublicKey du pair).")
                        }
                }
                Button("Exporter", systemImage: "square.and.arrow.up") { confirmExport = true }
                    .confirmationDialog("Exporter « \(tunnel.name) » ?", isPresented: $confirmExport, titleVisibility: .visible) {
                        #if os(macOS)
                        Button("Enregistrer le fichier .\(tunnel.kind == .wireGuard ? "conf" : "ovpn")…") {
                            if let export = model.export(tunnelID) { ExportSaver.save(export) }
                        }
                        #else
                        Button("Partager le fichier .\(tunnel.kind == .wireGuard ? "conf" : "ovpn")") { fileExport = model.export(tunnelID) }
                        #endif
                        if tunnel.kind == .wireGuard {
                            Button("Afficher le QR code") { qrExport = model.export(tunnelID) }
                        }
                        Button("Annuler", role: .cancel) {}
                    } message: {
                        if tunnel.kind == .wireGuard {
                            Text("La configuration contient la clé privée du tunnel : toute personne qui la reçoit peut se connecter à votre place.")
                        } else {
                            Text("Le fichier contient les certificats et la clé privée. L'identifiant, le mot de passe et la phrase de passe ne sont pas exportés.")
                        }
                    }
                Button("Modifier la configuration", systemImage: "slider.horizontal.3") {
                    if let openVPN {
                        model.openVPNDraft = OpenVPNDraft(name: tunnel.name, profile: openVPN, existingID: tunnel.id)
                    } else {
                        showEditor = true
                    }
                }
                .disabled(configuration == nil && openVPN == nil)
            }

            Section {
                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    Label("Supprimer le tunnel", systemImage: "trash")
                        .foregroundStyle(.red)
                }
                .confirmationDialog("Supprimer « \(tunnel.name) » ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Supprimer", role: .destructive) {
                        // Retour à l'accueil d'abord : une fois le tunnel supprimé, cet écran n'a plus de contenu
                        // et ne pourrait plus se fermer lui-même.
                        let id = tunnelID
                        dismiss()
                        Task { await model.delete(id) }
                    }
                } message: {
                    Text("La configuration et ses clés seront effacées de cet appareil.")
                }
            }
        }
        .navigationTitle(tunnel.name)
        .inlineNavigationTitle()
        .task(id: tunnel.manager.protocolConfiguration?.passwordReference) {
            if tunnel.kind == .openVPN {
                openVPN = model.openVPNProfile(tunnelID)
            } else {
                configuration = model.wireGuardConfiguration(tunnelID)
            }
        }
        .task(id: tunnel.status) {
            // Les statistiques viennent de l'extension : interrogée chaque seconde tant que l'écran est visible.
            stats = nil
            while tunnel.status == .connected, !Task.isCancelled {
                stats = await model.stats(tunnelID)
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .alert("Renommer le tunnel", isPresented: $showRename) {
            TextField("Nom", text: $newName)
            Button("Annuler", role: .cancel) {}
            Button("Renommer") { Task { await model.rename(tunnelID, to: newName) } }
        }
        #if os(iOS)
        .sheet(item: $fileExport) { export in
            ExportFileSheet(export: export) { fileExport = nil }
                .presentationDetents([.medium, .large])
        }
        #endif
        .sheet(item: $qrExport) { export in
            QRCodeSheet(export: export)
        }
        .alert("Nouvelle clé publique", isPresented: Binding(get: { newPublicKey != nil }, set: { if !$0 { newPublicKey = nil } })) {
            Button("Copier") { Clipboard.string = newPublicKey }
            Button("OK", role: .cancel) {}
        } message: {
            Text("Déclarez-la sur le serveur à la place de l'ancienne :\n\(newPublicKey ?? "")")
        }
        .sheet(isPresented: $showEditor) {
            if let configuration {
                ConfigEditorView(title: "Modifier", name: tunnel.name, text: configuration.wgQuickConfig(), showsName: false) { _, text in
                    try await model.updateConfiguration(tunnelID, text: text)
                }
                .sheetFrame(width: 560, height: 600)
            }
        }
    }
}

private struct InterfaceSection: View {
    let configuration: WireGuardConfiguration

    var body: some View {
        Section("Interface") {
            if let publicKey = configuration.interfacePublicKey {
                PublicKeyRow(publicKey: publicKey)
            }
            LabeledContent("Adresses", value: list(configuration.interface.addresses))
            LabeledContent("DNS", value: list(configuration.interface.dnsServers + configuration.interface.dnsSearchDomains))
            if let port = configuration.interface.listenPort {
                LabeledContent("Port d'écoute", value: String(port))
            }
            if let mtu = configuration.interface.mtu {
                LabeledContent("MTU", value: String(mtu))
            }
        }
    }
}

private struct OpenVPNSection: View {
    let profile: OpenVPNProfile

    var body: some View {
        let info = profile.info
        Section("OpenVPN") {
            ForEach(Array(info.remotes.enumerated()), id: \.offset) { index, remote in
                LabeledContent(info.remotes.count > 1 ? "Serveur \(index + 1)" : "Serveur") {
                    Text([remote.host, remote.port.map(String.init), remote.proto?.uppercased()]
                        .compactMap { $0 }.joined(separator: " · "))
                }
            }
            LabeledContent("Identifiant", value: profile.username.isEmpty ? "—" : profile.username)
            LabeledContent("Mot de passe", value: profile.password.isEmpty ? "Non" : "Enregistré")
            LabeledContent("Code à usage unique", value: profile.otpMethod.displayName)
            if info.hasEncryptedKey {
                LabeledContent("Phrase de passe", value: profile.passphrase.isEmpty ? "Manquante" : "Enregistrée")
            }
            LabeledContent("Certificats intégrés", value: list(info.inlineBlocks.sorted()))
        }
    }
}

/// Clé publique de l'appareil, à déclarer sur le serveur : copiable d'un geste.
private struct PublicKeyRow: View {
    let publicKey: String
    @State private var copied = false

    var body: some View {
        LabeledContent("Clé publique") {
            HStack(spacing: 8) {
                Text(publicKey).font(.caption.monospaced()).textSelection(.enabled)
                Button {
                    Clipboard.string = publicKey
                    copied = true
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(copied ? "Clé publique copiée" : "Copier la clé publique")
            }
        }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}

private struct PeerSection: View {
    let index: Int
    let peer: WireGuardConfiguration.Peer

    var body: some View {
        Section("Pair \(index + 1)") {
            LabeledContent("Clé publique") {
                Text(peer.publicKey).font(.caption.monospaced()).textSelection(.enabled)
            }
            LabeledContent("Endpoint", value: peer.endpoint ?? "—")
            LabeledContent("IP autorisées", value: list(peer.allowedIPs))
            LabeledContent("Clé partagée", value: peer.presharedKey == nil ? "Non" : "Oui")
            if let keepalive = peer.persistentKeepalive {
                LabeledContent("Keepalive", value: "\(keepalive) s")
            }
        }
    }
}

private func list(_ values: [String]) -> String {
    values.isEmpty ? "—" : values.joined(separator: ", ")
}
