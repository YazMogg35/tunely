import Foundation
import NetworkExtension
import Observation
import SwiftUI
import TunelyKit

struct TunnelItem: Identifiable {
    let id: UUID
    let name: String
    let kind: TunnelKind
    let status: NEVPNStatus
    let connectedDate: Date?
    let manager: NETunnelProviderManager

    /// Position de l'interrupteur : connecté, ou armé à la demande (comme l'app WireGuard).
    var isSwitchedOn: Bool { status.isOn || manager.isOnDemandActive }

    /// Armé à la demande mais déconnecté : le réseau actuel est exclu par les règles.
    var isWaitingForOnDemand: Bool { manager.isOnDemandActive && !status.isOnOrTransitioning }

    var statusTitle: String {
        isWaitingForOnDemand ? "En attente d'un réseau" : status.localizedTitle
    }

    /// Bleu (couleur de l'app) quand le tunnel est connecté, jaune quand il attend un réseau.
    var switchTint: Color { isWaitingForOnDemand ? .yellow : .accentColor }
}

struct AlertItem: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// Code à usage unique demandé avant de connecter un tunnel OpenVPN.
struct OTPRequest: Identifiable {
    let id: UUID
    let name: String
    let prompt: String?
}

/// Brouillon de configuration à relire avant enregistrement (QR code, texte collé).
struct ConfigDraft: Identifiable {
    let id = UUID()
    var name: String
    var text: String
}

@MainActor
@Observable
final class TunnelListModel {
    private(set) var managers: [NETunnelProviderManager] = []
    private(set) var statuses: [UUID: NEVPNStatus] = [:]
    var alert: AlertItem?
    var draft: ConfigDraft?
    var openVPNDraft: OpenVPNDraft?
    var otpRequest: OTPRequest?
    private(set) var iCloudSyncEnabled = SyncSettings.isEnabled
    private(set) var lastICloudSync = SyncSettings.lastSync
    private(set) var lastICloudError = SyncSettings.lastError
    private(set) var isSyncing = false

    @ObservationIgnored private var observers: [Task<Void, Never>] = []
    #if DEBUG
    private var demo: DemoData? = DemoData.isEnabled ? DemoData() : nil
    #endif

    init() {
        observers.append(Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NEVPNStatusDidChange) {
                self?.refreshStatuses()
            }
        })
        // Modification faite ailleurs (Réglages iOS, tuile, autre instance).
        observers.append(Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NEVPNConfigurationChange) {
                await self?.reload()
            }
        })
    }

    var tunnels: [TunnelItem] {
        managers.compactMap { manager in
            guard let id = manager.tunnelID, let kind = manager.tunnelKind else { return nil }
            return TunnelItem(
                id: id,
                name: manager.localizedDescription ?? "Tunnel",
                kind: kind,
                status: statuses[id] ?? manager.connection.status,
                connectedDate: connectedDate(of: manager),
                manager: manager
            )
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func tunnel(_ id: UUID) -> TunnelItem? {
        tunnels.first { $0.id == id }
    }

    func reload() async {
        #if DEBUG
        if let demo {
            managers = demo.tunnels.map(\.manager)
            statuses = Dictionary(uniqueKeysWithValues: managers.compactMap { manager in
                manager.tunnelID.map { ($0, $0 == demo.activeID ? NEVPNStatus.connected : .disconnected) }
            })
            return
        }
        #endif
        do {
            managers = try await TunnelController.loadManagers()
            refreshStatuses()
        } catch {
            #if targetEnvironment(simulator)
            alert = AlertItem(title: "Simulateur", message: "Le Simulateur iOS ne gère pas les configurations VPN. Testez Tunely sur un iPhone.")
            #else
            show("Chargement impossible", error)
            #endif
        }
    }

    private func connectedDate(of manager: NETunnelProviderManager) -> Date? {
        #if DEBUG
        if let demo { return demo.connectedDate }
        #endif
        return manager.connection.connectedDate
    }

    private func refreshStatuses() {
        #if DEBUG
        if demo != nil { return }
        #endif
        var result: [UUID: NEVPNStatus] = [:]
        for manager in managers {
            if let id = manager.tunnelID {
                // Connexion abandonnée : on affiche la raison donnée par l'extension.
                if statuses[id] == .connecting, manager.connection.status == .disconnected {
                    reportDisconnectError(of: manager)
                }
                result[id] = manager.connection.status
                TunnelStatusStore.setActive(manager.isSwitchedOn, for: id)
            }
        }
        if result != statuses { ControlRefresher.reloadTunnelControls() }
        statuses = result
    }

    private func reportDisconnectError(of manager: NETunnelProviderManager) {
        let name = manager.localizedDescription ?? "Tunnel"
        Task {
            do {
                // La méthode lève l'erreur de la dernière déconnexion ; elle ne lève rien s'il n'y en a pas.
                try await manager.connection.fetchLastDisconnectError()
            } catch {
                alert = AlertItem(title: "Connexion de « \(name) » impossible", message: error.localizedDescription)
            }
        }
    }

    // MARK: - Activation

    func setActive(_ id: UUID, _ active: Bool, otp: String? = nil) async {
        #if DEBUG
        if demo != nil {
            demo?.activeID = active ? id : nil
            demo?.connectedDate = Date()
            await reload()
            return
        }
        #endif
        // Tunnel OpenVPN avec OTP : le code est demandé avant la connexion.
        if active, otp == nil, let manager = tunnel(id)?.manager, manager.tunnelKind == .openVPN,
           let profile = try? TunnelController.openVPNProfile(of: manager), profile.requiresOTP {
            otpRequest = OTPRequest(id: id, name: manager.localizedDescription ?? "Tunnel", prompt: profile.info.challengeText)
            return
        }
        do {
            if active {
                try await TunnelController.start(id: id, otp: otp)
            } else {
                try await TunnelController.stop(id: id)
            }
        } catch {
            show(active ? "Activation impossible" : "Arrêt impossible", error)
        }
        await reload()
    }

    // MARK: - iCloud

    func setICloudSync(_ enabled: Bool) async {
        if enabled {
            SyncSettings.isEnabled = true
            iCloudSyncEnabled = true
            LogStore.shared.log("Synchronisation iCloud activée.", source: "icloud")
            await syncICloud()
        } else {
            await TunnelController.disableICloudSync()
            iCloudSyncEnabled = false
            LogStore.shared.log("Synchronisation iCloud désactivée.", source: "icloud")
            await reload()
        }
    }

    /// Lancée au passage au premier plan et à la demande.
    func syncICloud() async {
        #if DEBUG
        if demo != nil { return }
        #endif
        guard SyncSettings.isEnabled, !isSyncing else { return }
        isSyncing = true
        await TunnelController.syncWithICloud()
        isSyncing = false
        lastICloudSync = SyncSettings.lastSync
        lastICloudError = SyncSettings.lastError
        await reload()
    }

    // MARK: - Import

    func importFile(at url: URL, isInboxCopy: Bool = false) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
            // La copie reçue dans Documents/Inbox contient des secrets : on la supprime.
            if isInboxCopy { try? FileManager.default.removeItem(at: url) }
        }
        guard let data = try? Data(contentsOf: url), data.count < 1_000_000 else {
            alert = AlertItem(title: "Import impossible", message: "Le fichier est illisible ou trop volumineux.")
            return
        }
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        let name = url.deletingPathExtension().lastPathComponent
        Task { await importText(text, suggestedName: name, fileExtension: url.pathExtension) }
    }

    func importText(_ text: String, suggestedName: String, fileExtension: String? = nil) async {
        switch TunnelKind.detect(fileExtension: fileExtension, contents: text) {
        case .wireGuard:
            do {
                let warnings = try await saveNewWireGuard(text: text, name: suggestedName)
                if !warnings.isEmpty {
                    alert = AlertItem(title: "Tunnel importé", message: warnings.joined(separator: "\n"))
                }
            } catch {
                show("Configuration WireGuard invalide", error)
            }
        case .openVPN:
            // Les secrets (identifiant, mot de passe, phrase de passe) sont saisis avant l'enregistrement.
            openVPNDraft = OpenVPNDraft(name: uniqueName(suggestedName), profile: OpenVPNProfile(ovpn: text))
        case nil:
            alert = AlertItem(title: "Format non reconnu", message: "Le fichier n'est ni une configuration WireGuard (.conf) ni OpenVPN (.ovpn).")
        }
    }

    /// Enregistre un nouveau tunnel WireGuard ; renvoie les avertissements du parseur.
    @discardableResult
    func saveNewWireGuard(text: String, name: String) async throws -> [String] {
        let result = try WireGuardConfigParser.parse(text)
        try await TunnelController.saveWireGuard(result.configuration, name: uniqueName(name))
        await reload()
        return result.warnings
    }

    /// Valide la configuration avec Partout puis l'enregistre.
    func saveOpenVPN(_ profile: OpenVPNProfile, name: String, existingID: UUID?) async throws {
        let info = profile.info
        if let error = info.errors.first { throw ValidationError(message: error) }
        if info.requiresCredentials, profile.username.isEmpty || profile.password.isEmpty {
            throw ValidationError(message: "Ce serveur demande un identifiant et un mot de passe.")
        }
        // Analyse complète (algorithmes, options, phrase de passe de la clé) avant d'enregistrer.
        _ = try OpenVPNPartout.module(for: profile)
        if let existingID {
            guard let item = tunnel(existingID) else { throw TunnelControllerError.notFound }
            try await TunnelController.save(.openVPN(profile), name: item.name, existing: item.manager)
        } else {
            try await TunnelController.save(.openVPN(profile), name: uniqueName(name))
        }
        await reload()
    }

    func setNetworkOptions(_ id: UUID, options: TunnelNetworkOptions) async throws {
        guard let manager = tunnel(id)?.manager else { throw TunnelControllerError.notFound }
        try await TunnelController.setNetworkOptions(options, for: manager)
        await reload()
    }

    func setOnDemand(_ id: UUID, settings: OnDemandSettings, enabled: Bool) async throws {
        guard let manager = tunnel(id)?.manager else { throw TunnelControllerError.notFound }
        try await TunnelController.setOnDemand(settings, enabled: enabled, for: manager)
        await reload()
    }

    func openVPNProfile(_ id: UUID) -> OpenVPNProfile? {
        guard let manager = tunnel(id)?.manager else { return nil }
        return try? TunnelController.openVPNProfile(of: manager)
    }

    func scannedQRCode(_ payload: String) {
        guard TunnelKind.detect(fileExtension: nil, contents: payload) == .wireGuard else {
            alert = AlertItem(title: "QR code non reconnu", message: "Ce QR code ne contient pas de configuration WireGuard.")
            return
        }
        draft = ConfigDraft(name: uniqueName("Tunnel WireGuard"), text: payload)
    }

    // MARK: - Modification

    func rename(_ id: UUID, to newName: String) async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let manager = tunnel(id)?.manager else { return }
        do {
            try await TunnelController.rename(manager, to: uniqueName(name, excluding: id))
        } catch {
            show("Renommage impossible", error)
        }
        await reload()
    }

    func updateConfiguration(_ id: UUID, text: String) async throws -> [String] {
        guard let item = tunnel(id) else { throw TunnelControllerError.notFound }
        let result = try WireGuardConfigParser.parse(text)
        try await TunnelController.saveWireGuard(result.configuration, name: item.name, existing: item.manager)
        await reload()
        return result.warnings
    }

    /// Configuration complète à exporter. Pour OpenVPN, le fichier .ovpn d'origine :
    /// identifiant, mot de passe et phrase de passe n'en font pas partie.
    func export(_ id: UUID) -> TunnelExport? {
        guard let item = tunnel(id), let payload = try? TunnelController.payload(of: item.manager) else { return nil }
        let text = switch payload {
        case .wireGuard(let configuration): configuration.wgQuickConfig()
        case .openVPN(let profile): profile.ovpn
        }
        return TunnelExport(name: item.name, kind: item.kind, text: text)
    }

    /// Remplace la paire de clés WireGuard d'un tunnel ; renvoie la nouvelle clé publique.
    func regenerateKeys(_ id: UUID) async throws -> String {
        guard let item = tunnel(id) else { throw TunnelControllerError.notFound }
        let renewed = try TunnelController.wireGuardConfiguration(of: item.manager).withNewKeyPair()
        try await TunnelController.saveWireGuard(renewed, name: item.name, existing: item.manager)
        LogStore.shared.log("Nouvelle paire de clés générée pour « \(item.name) ».", source: "app")
        await reload()
        return renewed.interfacePublicKey ?? ""
    }

    func delete(_ id: UUID) async {
        guard let manager = tunnel(id)?.manager else { return }
        do {
            try await TunnelController.remove(manager)
        } catch {
            show("Suppression impossible", error)
        }
        await reload()
    }

    func wireGuardConfiguration(_ id: UUID) -> WireGuardConfiguration? {
        #if DEBUG
        if let demo { return demo.tunnels.first { $0.manager.tunnelID == id }?.configuration }
        #endif
        guard let manager = tunnel(id)?.manager else { return nil }
        return try? TunnelController.wireGuardConfiguration(of: manager)
    }

    func stats(_ id: UUID) async -> TunnelRuntimeStats? {
        #if DEBUG
        if let demo { return demo.stats }
        #endif
        guard let manager = tunnel(id)?.manager else { return nil }
        return await TunnelController.runtimeStats(of: manager)
    }

    // MARK: - Utilitaires

    func uniqueName(_ base: String, excluding id: UUID? = nil) -> String {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let root = trimmed.isEmpty ? "Tunnel" : trimmed
        let taken = Set(tunnels.filter { $0.id != id }.map { $0.name.lowercased() })
        guard taken.contains(root.lowercased()) else { return root }
        var index = 2
        while taken.contains("\(root) \(index)".lowercased()) { index += 1 }
        return "\(root) \(index)"
    }

    struct ValidationError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private func show(_ title: String, _ error: Error) {
        LogStore.shared.log("\(title) : \(error.localizedDescription)", source: "app")
        alert = AlertItem(title: title, message: error.localizedDescription)
    }
}
