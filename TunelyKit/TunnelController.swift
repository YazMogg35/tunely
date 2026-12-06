import Foundation
import NetworkExtension

public enum TunnelControllerError: LocalizedError {
    case notFound
    case timeout
    case unsupportedKind
    case otpRequired
    case onDemandWithOTP
    case onDemandWithoutNetwork

    public var errorDescription: String? {
        switch self {
        case .notFound: "Ce tunnel n'existe plus."
        case .timeout: "Le tunnel précédent ne s'est pas arrêté à temps."
        case .unsupportedKind: "Ce type de tunnel n'est pas encore pris en charge."
        case .otpRequired: "Ce tunnel demande un code à usage unique : connectez-le depuis l'app Tunely."
        case .onDemandWithOTP: "Un tunnel qui demande un code à usage unique ne peut pas s'activer à la demande : iOS ne permet pas de saisir le code."
        case .onDemandWithoutNetwork: "Choisissez au moins un réseau (cellulaire, Wi-Fi ou SSID)."
        }
    }
}

/// Configuration complète d'un tunnel, quel que soit son type.
public enum TunnelPayload: Equatable, Sendable {
    case wireGuard(WireGuardConfiguration)
    case openVPN(OpenVPNProfile)

    public var kind: TunnelKind {
        switch self {
        case .wireGuard: .wireGuard
        case .openVPN: .openVPN
        }
    }

    /// Texte stocké dans le Keychain et dans iCloud.
    public func storedText() throws -> String {
        switch self {
        case .wireGuard(let configuration): configuration.wgQuickConfig()
        case .openVPN(let profile): try profile.encoded()
        }
    }

    /// Adresse affichée dans les Réglages iOS.
    public var serverAddress: String {
        switch self {
        case .wireGuard(let configuration): configuration.primaryEndpoint ?? "WireGuard"
        case .openVPN(let profile): profile.info.primaryServer ?? "OpenVPN"
        }
    }

    public static func parse(kind: TunnelKind, storedText text: String) throws -> TunnelPayload {
        switch kind {
        case .wireGuard: .wireGuard(try WireGuardConfigParser.parse(text).configuration)
        case .openVPN: .openVPN(try OpenVPNProfile.decode(text))
        }
    }
}

enum ProviderKey {
    static let tunnelID = "tunnelID"
    static let kind = "kind"
    static let modifiedAt = "modifiedAt"
    static let synced = "syncedToICloud"
    static let onDemand = "onDemand"
    /// L'utilisateur a choisi l'activation à la demande ; elle peut être en pause après un arrêt manuel.
    static let onDemandWanted = "onDemandWanted"
}

/// Sérialise les écritures (création, suppression, synchronisation) : sans cela, une synchronisation
/// iCloud lancée pendant un import voyait la copie iCloud sans le tunnel local et en recréait un doublon.
actor TunnelWriteLock {
    static let shared = TunnelWriteLock()
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func run<T>(_ body: () async throws -> T) async rethrows -> T {
        if busy { await withCheckedContinuation { waiters.append($0) } }
        busy = true
        defer {
            if waiters.isEmpty { busy = false } else { waiters.removeFirst().resume() }
        }
        return try await body()
    }
}

extension NETunnelProviderProtocol {
    /// Identifiant Tunely du tunnel, lisible aussi depuis l'extension de tunnel.
    public var tunnelID: UUID? {
        (providerConfiguration?[ProviderKey.tunnelID] as? String).flatMap(UUID.init(uuidString:))
    }
}

extension NETunnelProviderManager {
    public var tunnelID: UUID? {
        (protocolConfiguration as? NETunnelProviderProtocol)?.tunnelID
    }

    public var tunnelKind: TunnelKind? {
        ((protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration?[ProviderKey.kind] as? String)
            .flatMap(TunnelKind.init(rawValue:))
    }

    /// Date de dernière modification (nom ou configuration), pour résoudre les conflits iCloud.
    public var modifiedAt: Date? {
        ((protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration?[ProviderKey.modifiedAt] as? Double)
            .map(Date.init(timeIntervalSince1970:))
    }

    /// Réglages d'activation à la demande enregistrés pour ce tunnel (même désactivés).
    public var onDemandSettings: OnDemandSettings? {
        OnDemandSettings.decode((protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration?[ProviderKey.onDemand] as? Data)
    }

    /// L'activation à la demande est réellement en service : iOS ne l'applique qu'à la configuration active.
    public var isOnDemandActive: Bool { isEnabled && isOnDemandEnabled }

    /// Activation à la demande choisie par l'utilisateur, en service ou en pause.
    public var isOnDemandWanted: Bool {
        ((protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration?[ProviderKey.onDemandWanted] as? Bool)
            ?? isOnDemandEnabled
    }

    /// Interrupteur du tunnel (app et tuile) : connecté, ou armé à la demande et en attente d'un réseau.
    public var isSwitchedOn: Bool { connection.status.isOn || isOnDemandActive }

    /// Armé à la demande mais déconnecté, parce que le réseau actuel est exclu par ses règles.
    public var isWaitingForOnDemand: Bool {
        isOnDemandActive && !connection.status.isOnOrTransitioning
    }

    public var isSyncedToICloud: Bool {
        ((protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration?[ProviderKey.synced] as? Bool) ?? false
    }

    public var tunnelSummary: TunnelSummary? {
        guard let tunnelID, let tunnelKind else { return nil }
        return TunnelSummary(id: tunnelID, name: localizedDescription ?? "Tunnel", kind: tunnelKind)
    }
}

extension NEVPNStatus {
    /// Le tunnel est actif ou en train de le devenir.
    public var isOnOrTransitioning: Bool {
        switch self {
        case .connected, .connecting, .reasserting, .disconnecting: true
        default: false
        }
    }

    public var isOn: Bool {
        switch self {
        case .connected, .connecting, .reasserting: true
        default: false
        }
    }

    public var localizedTitle: String {
        switch self {
        case .invalid: "Non configuré"
        case .disconnected: "Déconnecté"
        case .connecting: "Connexion…"
        case .connected: "Connecté"
        case .reasserting: "Reconnexion…"
        case .disconnecting: "Déconnexion…"
        @unknown default: "Inconnu"
        }
    }
}

/// Opérations sur les tunnels, partagées par l'app et (étape 2) les intents de la tuile.
@MainActor
public enum TunnelController {
    public static func loadManagers() async throws -> [NETunnelProviderManager] {
        let managers = try await NETunnelProviderManager.loadAllFromPreferences()
            .filter { $0.tunnelID != nil }
        TunnelIndex.save(managers.compactMap(\.tunnelSummary))
        return managers
    }

    /// Active un tunnel. iOS n'autorise qu'un VPN à la fois : le tunnel en cours est d'abord coupé.
    /// `otp` : code à usage unique d'un tunnel OpenVPN, transmis à l'extension sans être enregistré.
    public static func start(id: UUID, otp: String? = nil) async throws {
        let managers = try await loadManagers()
        guard let target = managers.first(where: { $0.tunnelID == id }) else {
            throw TunnelControllerError.notFound
        }
        // iOS ne permet pas de saisir un code depuis la tuile ou l'activation à la demande.
        if (otp ?? "").isEmpty, target.tunnelKind == .openVPN, (try? openVPNProfile(of: target))?.requiresOTP == true {
            throw TunnelControllerError.otpRequired
        }
        let others = managers.filter { $0 !== target && $0.connection.status.isOnOrTransitioning }
        for other in others {
            LogStore.shared.log("Arrêt de « \(other.localizedDescription ?? "?") » avant l'activation d'un autre tunnel.", source: "app")
            other.connection.stopVPNTunnel()
        }
        if !others.isEmpty {
            let stopped = await waitUntil(timeout: 8) {
                others.allSatisfy { !$0.connection.status.isOnOrTransitioning }
            }
            if !stopped { throw TunnelControllerError.timeout }
        }
        // Comme dans l'app WireGuard officielle : activer un tunnel qui a des règles à la demande
        // réarme l'activation à la demande. Sur un réseau exclu par ses règles, le tunnel reste
        // armé mais déconnecté : iOS le connectera dès que le réseau le permettra.
        var armsOnDemand = false
        var waitsForNetwork = false
        if target.isOnDemandWanted, let settings = target.onDemandSettings {
            armsOnDemand = !target.isOnDemandEnabled
            waitsForNetwork = await CurrentNetwork.read().map { settings.action(on: $0.interface, ssid: $0.ssid) } == .disconnect
        }
        if !target.isEnabled || armsOnDemand {
            target.isEnabled = true
            if armsOnDemand {
                target.isOnDemandEnabled = true
                LogStore.shared.log("Activation à la demande réarmée.", source: "app")
            }
            try await target.saveToPreferences()
            // Rechargement requis après un enregistrement, sinon le démarrage peut échouer.
            try await target.loadFromPreferences()
        }
        if waitsForNetwork {
            LogStore.shared.log("« \(target.localizedDescription ?? "?") » en attente : ce réseau est exclu par les règles à la demande.", source: "app")
            for other in others { if let id = other.tunnelID { TunnelStatusStore.setActive(false, for: id) } }
            TunnelStatusStore.setActive(true, for: id)
            ControlRefresher.reloadTunnelControls()
            return
        }
        LogStore.shared.log("Démarrage de « \(target.localizedDescription ?? "?") ».", source: "app")
        if let otp, !otp.isEmpty {
            try target.connection.startVPNTunnel(options: [OpenVPNStartOption.otp: otp as NSString])
        } else {
            try target.connection.startVPNTunnel()
        }
        for other in others { if let id = other.tunnelID { TunnelStatusStore.setActive(false, for: id) } }
        TunnelStatusStore.setActive(true, for: id)
        ControlRefresher.reloadTunnelControls()
    }

    /// Coupe un tunnel. L'activation à la demande est désarmée, sinon iOS le relancerait aussitôt ;
    /// ses règles sont conservées et elle se réarme à la prochaine activation.
    public static func stop(id: UUID) async throws {
        let managers = try await loadManagers()
        guard let target = managers.first(where: { $0.tunnelID == id }) else {
            throw TunnelControllerError.notFound
        }
        if target.isOnDemandEnabled {
            target.isOnDemandEnabled = false
            try await target.saveToPreferences()
            LogStore.shared.log("Activation à la demande désarmée (elle se réarme à la prochaine activation).", source: "app")
        }
        LogStore.shared.log("Arrêt de « \(target.localizedDescription ?? "?") ».", source: "app")
        target.connection.stopVPNTunnel()
        TunnelStatusStore.setActive(false, for: id)
        ControlRefresher.reloadTunnelControls()
    }

    /// Position de l'interrupteur et attente d'un réseau (tuile). `nil` si les préférences VPN sont inaccessibles.
    public static func switchState(id: UUID) async -> (isOn: Bool, isWaiting: Bool)? {
        guard let managers = try? await NETunnelProviderManager.loadAllFromPreferences(),
              let manager = managers.first(where: { $0.tunnelID == id }) else { return nil }
        return (manager.isSwitchedOn, manager.isWaitingForOnDemand)
    }

    /// État réel d'un tunnel (`nil` si les préférences VPN sont inaccessibles depuis ce processus).
    public static func isActive(id: UUID) async -> Bool? {
        guard let managers = try? await NETunnelProviderManager.loadAllFromPreferences(),
              let manager = managers.first(where: { $0.tunnelID == id }) else { return nil }
        return manager.isSwitchedOn
    }

    // MARK: - Création, modification, suppression

    /// Crée ou met à jour un tunnel WireGuard.
    @discardableResult
    public static func saveWireGuard(_ configuration: WireGuardConfiguration, name: String,
                                     existing: NETunnelProviderManager? = nil) async throws -> NETunnelProviderManager {
        try await save(.wireGuard(configuration), name: name, existing: existing)
    }

    /// Crée ou met à jour un tunnel. La configuration complète va dans le Keychain local ;
    /// si la synchronisation iCloud est active, une copie chiffrée part aussi dans CloudKit.
    @discardableResult
    public static func save(_ payload: TunnelPayload, name: String,
                            existing: NETunnelProviderManager? = nil,
                            id requestedID: UUID? = nil,
                            modifiedAt: Date = Date(),
                            fromICloud: Bool = false) async throws -> NETunnelProviderManager {
        try await TunnelWriteLock.shared.run {
            try await saveUnlocked(payload, name: name, existing: existing, id: requestedID,
                                   modifiedAt: modifiedAt, fromICloud: fromICloud)
        }
    }

    private static func saveUnlocked(_ payload: TunnelPayload, name: String,
                                     existing: NETunnelProviderManager?, id requestedID: UUID?,
                                     modifiedAt: Date, fromICloud: Bool) async throws -> NETunnelProviderManager {
        let manager = existing ?? NETunnelProviderManager()
        let id = existing?.tunnelID ?? requestedID ?? UUID()
        let proto = (existing?.protocolConfiguration as? NETunnelProviderProtocol) ?? NETunnelProviderProtocol()
        let kind = payload.kind
        let text = try payload.storedText()

        // Le tunnel n'est marqué « synchronisé » qu'une fois la copie iCloud écrite :
        // sinon une future synchronisation le prendrait pour un tunnel effacé ailleurs.
        var synced = fromICloud
        if SyncSettings.isEnabled, !fromICloud {
            do {
                try await CloudSyncStore.shared.save(
                    SyncedTunnel(id: id, name: name, kind: kind, configuration: text, modifiedAt: modifiedAt)
                )
                synced = true
            } catch {
                LogStore.shared.log("Copie iCloud impossible : \(error.localizedDescription)", source: "icloud")
            }
        }

        let reference = try KeychainStore.shared.save(
            Data(text.utf8),
            account: id.uuidString,
            label: "Tunely – \(name)"
        )
        proto.providerBundleIdentifier = kind.providerBundleIdentifier
        proto.serverAddress = payload.serverAddress
        proto.passwordReference = reference
        var providerConfiguration: [String: Any] = [
            ProviderKey.tunnelID: id.uuidString,
            ProviderKey.kind: kind.rawValue,
            ProviderKey.modifiedAt: modifiedAt.timeIntervalSince1970,
            ProviderKey.synced: synced,
        ]
        // Les réglages à la demande sont propres à l'appareil : conservés tels quels.
        for key in [ProviderKey.onDemand, ProviderKey.onDemandWanted] {
            if let value = proto.providerConfiguration?[key] { providerConfiguration[key] = value }
        }
        proto.providerConfiguration = providerConfiguration
        manager.protocolConfiguration = proto
        manager.localizedDescription = name
        if existing == nil {
            // Un nouveau tunnel ne doit pas désactiver celui en cours.
            manager.isEnabled = false
            manager.isOnDemandEnabled = false
        }
        do {
            try await manager.saveToPreferences()
        } catch {
            if existing == nil { KeychainStore.shared.delete(account: id.uuidString) }
            throw error
        }
        try await manager.loadFromPreferences()
        _ = try await loadManagers()
        ControlRefresher.reloadTunnelControls()
        return manager
    }

    // MARK: - Options réseau

    public static func networkOptions(of manager: NETunnelProviderManager) -> TunnelNetworkOptions {
        (manager.protocolConfiguration as? NETunnelProviderProtocol).map(TunnelNetworkOptions.init) ?? TunnelNetworkOptions()
    }

    /// Enregistre les options réseau. Si le tunnel est connecté, iOS le redémarre pour les appliquer.
    public static func setNetworkOptions(_ options: TunnelNetworkOptions, for manager: NETunnelProviderManager) async throws {
        guard let proto = manager.protocolConfiguration as? NETunnelProviderProtocol else { throw TunnelControllerError.notFound }
        options.apply(to: proto)
        manager.protocolConfiguration = proto
        try await manager.saveToPreferences()
        try await manager.loadFromPreferences()
        LogStore.shared.log("Options réseau de « \(manager.localizedDescription ?? "?") » : \(options.summary).", source: "app")
        _ = try await loadManagers()
    }

    // MARK: - Activation à la demande

    /// Enregistre les réglages à la demande d'un tunnel et les met en service (ou non).
    /// iOS n'applique l'activation à la demande qu'à une seule configuration VPN : la mettre en service
    /// ici la retire des autres tunnels.
    public static func setOnDemand(_ settings: OnDemandSettings, enabled: Bool, for manager: NETunnelProviderManager) async throws {
        guard let proto = manager.protocolConfiguration as? NETunnelProviderProtocol else { throw TunnelControllerError.notFound }
        if enabled {
            guard settings.isValid else { throw TunnelControllerError.onDemandWithoutNetwork }
            if manager.tunnelKind == .openVPN, (try? openVPNProfile(of: manager))?.requiresOTP == true {
                throw TunnelControllerError.onDemandWithOTP
            }
        }
        proto.providerConfiguration?[ProviderKey.onDemand] = settings.encoded()
        proto.providerConfiguration?[ProviderKey.onDemandWanted] = enabled
        manager.protocolConfiguration = proto
        manager.onDemandRules = settings.rules.compactMap(\.networkExtensionRule)
        manager.isOnDemandEnabled = enabled
        if enabled {
            for other in try await loadManagers() where other.tunnelID != manager.tunnelID && other.isOnDemandWanted {
                other.isOnDemandEnabled = false
                if let otherProto = other.protocolConfiguration as? NETunnelProviderProtocol {
                    otherProto.providerConfiguration?[ProviderKey.onDemandWanted] = false
                    other.protocolConfiguration = otherProto
                }
                try await other.saveToPreferences()
                LogStore.shared.log("Activation à la demande retirée de « \(other.localizedDescription ?? "?") ».", source: "app")
            }
            manager.isEnabled = true
        }
        try await manager.saveToPreferences()
        try await manager.loadFromPreferences()
        LogStore.shared.log(
            "Activation à la demande \(enabled ? "activée (\(settings.summary))" : "désactivée") pour « \(manager.localizedDescription ?? "?") ».",
            source: "app"
        )
        _ = try await loadManagers()
        ControlRefresher.reloadTunnelControls()
    }

    public static func rename(_ manager: NETunnelProviderManager, to name: String) async throws {
        // Réenregistrement complet : met à jour la date de modification et la copie iCloud.
        try await save(try payload(of: manager), name: name, existing: manager)
    }

    public static func remove(_ manager: NETunnelProviderManager, propagateToICloud: Bool = true) async throws {
        try await TunnelWriteLock.shared.run { try await removeUnlocked(manager, propagateToICloud: propagateToICloud) }
    }

    private static func removeUnlocked(_ manager: NETunnelProviderManager, propagateToICloud: Bool) async throws {
        let id = manager.tunnelID
        // La suppression de la copie iCloud se propage aux autres appareils synchronisés.
        if propagateToICloud, SyncSettings.isEnabled, manager.isSyncedToICloud, let id {
            do {
                try await CloudSyncStore.shared.delete(id: id)
            } catch {
                SyncSettings.pendingDeletions.insert(id)
                LogStore.shared.log("Suppression iCloud reportée : \(error.localizedDescription)", source: "icloud")
            }
        }
        if manager.connection.status.isOnOrTransitioning { manager.connection.stopVPNTunnel() }
        try await manager.removeFromPreferences()
        if let id {
            KeychainStore.shared.delete(account: id.uuidString)
            TunnelStatusStore.remove(id)
        }
        _ = try await loadManagers()
        ControlRefresher.reloadTunnelControls()
    }

    /// Relit la configuration complète d'un tunnel depuis le Keychain.
    public static func payload(of manager: NETunnelProviderManager) throws -> TunnelPayload {
        guard let kind = manager.tunnelKind,
              let reference = (manager.protocolConfiguration as? NETunnelProviderProtocol)?.passwordReference else {
            throw KeychainStore.Failure.notFound
        }
        let data = try KeychainStore.shared.load(persistentReference: reference)
        return try TunnelPayload.parse(kind: kind, storedText: String(decoding: data, as: UTF8.self))
    }

    public static func wireGuardConfiguration(of manager: NETunnelProviderManager) throws -> WireGuardConfiguration {
        guard case .wireGuard(let configuration) = try payload(of: manager) else { throw TunnelControllerError.unsupportedKind }
        return configuration
    }

    public static func openVPNProfile(of manager: NETunnelProviderManager) throws -> OpenVPNProfile {
        guard case .openVPN(let profile) = try payload(of: manager) else { throw TunnelControllerError.unsupportedKind }
        return profile
    }

    /// Demande les statistiques à l'extension (uniquement si le tunnel est actif).
    public static func runtimeStats(of manager: NETunnelProviderManager) async -> TunnelRuntimeStats? {
        guard let session = manager.connection as? NETunnelProviderSession,
              session.status == .connected else { return nil }
        return await withCheckedContinuation { continuation in
            do {
                try session.sendProviderMessage(ProviderMessage.runtimeStats) { response in
                    let stats = response.flatMap { try? JSONDecoder().decode(TunnelRuntimeStats.self, from: $0) }
                    continuation.resume(returning: stats)
                }
            } catch {
                continuation.resume(returning: nil)
            }
        }
    }

    // MARK: - Synchronisation iCloud

    /// Rapproche les tunnels locaux et leurs copies CloudKit. Ne fait rien si la synchronisation est désactivée.
    public static func syncWithICloud() async {
        guard SyncSettings.isEnabled else { return }
        await TunnelWriteLock.shared.run { await syncWithICloudUnlocked() }
    }

    private static func syncWithICloudUnlocked() async {
        do {
            let managers = try await loadManagers()
            let local: [LocalTunnelState] = managers.compactMap { manager in
                guard let id = manager.tunnelID, let payload = try? payload(of: manager),
                      let text = try? payload.storedText() else { return nil }
                return LocalTunnelState(
                    id: id, name: manager.localizedDescription ?? "Tunnel", kind: payload.kind,
                    configuration: text, modifiedAt: manager.modifiedAt,
                    isSynced: manager.isSyncedToICloud
                )
            }
            LegacyKeychainSync.purge()
            try await CloudSyncStore.shared.checkAccount()
            for id in SyncSettings.pendingDeletions {
                try await CloudSyncStore.shared.delete(id: id)
                SyncSettings.pendingDeletions.remove(id)
            }
            let remote = try await CloudSyncStore.shared.loadAll()
            let actions = SyncPlanner.plan(local: local, remote: remote)
            for action in actions {
                try await apply(action, managers: managers)
            }
            if !actions.isEmpty {
                LogStore.shared.log("Synchronisation iCloud : \(actions.count) modification(s).", source: "icloud")
            }
            SyncSettings.lastSync = Date()
            SyncSettings.lastError = nil
        } catch {
            LogStore.shared.log("Synchronisation iCloud en échec : \(error.localizedDescription)", source: "icloud")
            SyncSettings.lastError = error.localizedDescription
        }
    }

    /// Désactive la synchronisation sur cet appareil. Les copies iCloud restent en place pour les
    /// autres appareils ; les tunnels locaux ne sont plus considérés comme synchronisés.
    public static func disableICloudSync() async {
        SyncSettings.isEnabled = false
        guard let managers = try? await loadManagers() else { return }
        for manager in managers where manager.isSyncedToICloud {
            guard let proto = manager.protocolConfiguration as? NETunnelProviderProtocol else { continue }
            proto.providerConfiguration?[ProviderKey.synced] = false
            manager.protocolConfiguration = proto
            try? await manager.saveToPreferences()
        }
    }

    private static func apply(_ action: SyncAction, managers: [NETunnelProviderManager]) async throws {
        func manager(_ id: UUID) -> NETunnelProviderManager? { managers.first { $0.tunnelID == id } }
        switch action {
        case .upload(let tunnel):
            guard let existing = manager(tunnel.id) else { return }
            let payload = try TunnelPayload.parse(kind: tunnel.kind, storedText: tunnel.configuration)
            try await saveUnlocked(payload, name: tunnel.name, existing: existing, id: nil,
                                   modifiedAt: tunnel.modifiedAt, fromICloud: false)
        case .createLocal(let tunnel), .updateLocal(let tunnel):
            let payload = try TunnelPayload.parse(kind: tunnel.kind, storedText: tunnel.configuration)
            try await saveUnlocked(payload, name: tunnel.name, existing: manager(tunnel.id),
                                   id: tunnel.id, modifiedAt: tunnel.modifiedAt, fromICloud: true)
        case .deleteLocal(let id):
            guard let existing = manager(id) else { return }
            LogStore.shared.log("Tunnel « \(existing.localizedDescription ?? "?") » supprimé sur un autre appareil.", source: "icloud")
            try await removeUnlocked(existing, propagateToICloud: false)
        case .markSynced(let id):
            guard let existing = manager(id), let proto = existing.protocolConfiguration as? NETunnelProviderProtocol else { return }
            proto.providerConfiguration?[ProviderKey.synced] = true
            existing.protocolConfiguration = proto
            try await existing.saveToPreferences()
        }
    }

    private static func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return true
    }
}

extension OnDemandRule {
    /// `nil` pour une règle cellulaire sur macOS, qui n'a pas de réseau cellulaire.
    var networkExtensionRule: NEOnDemandRule? {
        let rule: NEOnDemandRule = switch action {
        case .connect: NEOnDemandRuleConnect()
        case .disconnect: NEOnDemandRuleDisconnect()
        }
        switch interface {
        case .any: rule.interfaceTypeMatch = .any
        case .wiFi: rule.interfaceTypeMatch = .wiFi
        case .cellular:
            #if os(macOS)
            return nil
            #else
            rule.interfaceTypeMatch = .cellular
            #endif
        }
        if !ssids.isEmpty { rule.ssidMatch = ssids }
        return rule
    }
}
