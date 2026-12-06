import CloudKit
import Foundation
import Security

/// Copie d'un tunnel dans iCloud (CloudKit, champs chiffrés de bout en bout).
public struct SyncedTunnel: Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: TunnelKind
    /// Configuration complète (texte wg-quick), clés comprises.
    public var configuration: String
    public var modifiedAt: Date

    public init(id: UUID, name: String, kind: TunnelKind, configuration: String, modifiedAt: Date) {
        self.id = id
        self.name = name
        self.kind = kind
        self.configuration = configuration
        self.modifiedAt = modifiedAt
    }
}

/// Réglage propre à cet appareil (désactivé par défaut) et état de la dernière synchronisation.
public enum SyncSettings {
    private static let enabledKey = "iCloudSyncEnabled"
    private static let lastSyncKey = "iCloudLastSync"
    private static let lastErrorKey = "iCloudLastError"

    public static var isEnabled: Bool {
        get { TunelyConstants.sharedDefaults?.bool(forKey: enabledKey) ?? false }
        set { TunelyConstants.sharedDefaults?.set(newValue, forKey: enabledKey) }
    }

    public static var lastSync: Date? {
        get { TunelyConstants.sharedDefaults?.object(forKey: lastSyncKey) as? Date }
        set { TunelyConstants.sharedDefaults?.set(newValue, forKey: lastSyncKey) }
    }

    /// Suppressions qui n'ont pas pu être envoyées (hors ligne) : retentées à la synchro suivante,
    /// pour qu'un tunnel supprimé ici ne revienne pas depuis iCloud.
    public static var pendingDeletions: Set<UUID> {
        get { Set((TunelyConstants.sharedDefaults?.stringArray(forKey: "iCloudPendingDeletions") ?? []).compactMap(UUID.init(uuidString:))) }
        set { TunelyConstants.sharedDefaults?.set(newValue.map(\.uuidString), forKey: "iCloudPendingDeletions") }
    }

    public static var lastError: String? {
        get { TunelyConstants.sharedDefaults?.string(forKey: lastErrorKey) }
        set { TunelyConstants.sharedDefaults?.set(newValue, forKey: lastErrorKey) }
    }
}

public enum CloudSyncError: LocalizedError {
    case accountUnavailable
    case cloud(CKError)

    public var errorDescription: String? {
        switch self {
        case .accountUnavailable:
            return "Aucun compte iCloud disponible, ou iCloud est désactivé pour Tunely (Réglages › [votre nom] › iCloud)."
        case .cloud(let error):
            switch error.code {
            case .notAuthenticated, .permissionFailure:
                return "iCloud est désactivé pour Tunely ou aucun compte n'est connecté."
            case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited:
                return "iCloud est momentanément injoignable. Nouvel essai à la prochaine ouverture."
            case .quotaExceeded:
                return "Votre stockage iCloud est plein."
            default:
                return "Erreur iCloud (code \(error.code.rawValue))."
            }
        }
    }

    static func wrap(_ error: Error) -> Error {
        (error as? CKError).map(CloudSyncError.cloud) ?? error
    }
}

/// Stockage CloudKit : base privée de l'utilisateur, zone « Tunnels », un enregistrement par tunnel.
/// Nom, type et configuration (clés comprises) sont dans `encryptedValues` : chiffrés de bout en bout,
/// illisibles par Apple. Seule la date de modification est en clair.
public final class CloudSyncStore: @unchecked Sendable {
    public static let shared = CloudSyncStore()
    public static let containerID = "iCloud.fr.antho88.tunely"

    private let recordType = "Tunnel"
    private let zoneID = CKRecordZone.ID(zoneName: "Tunnels", ownerName: CKCurrentUserDefaultName)
    // Créé à la demande : seule l'app possède l'entitlement iCloud.
    private lazy var database = CKContainer(identifier: Self.containerID).privateCloudDatabase

    public func checkAccount() async throws {
        let status = try await CKContainer(identifier: Self.containerID).accountStatus()
        guard status == .available else { throw CloudSyncError.accountUnavailable }
    }

    public func loadAll() async throws -> [SyncedTunnel] {
        var tunnels: [SyncedTunnel] = []
        var token: CKServerChangeToken?
        do {
            while true {
                let changes = try await database.recordZoneChanges(inZoneWith: zoneID, since: token)
                for result in changes.modificationResultsByID.values {
                    if let record = try? result.get().record, let tunnel = Self.tunnel(from: record) {
                        tunnels.append(tunnel)
                    }
                }
                token = changes.changeToken
                if !changes.moreComing { break }
            }
        } catch let error as CKError where error.code == .zoneNotFound {
            return []
        } catch {
            throw CloudSyncError.wrap(error)
        }
        return tunnels
    }

    public func save(_ tunnel: SyncedTunnel) async throws {
        do {
            try await saveRecord(tunnel)
        } catch let error as CKError where error.code == .zoneNotFound {
            // Zone supprimée (données iCloud effacées) : on la recrée une fois.
            TunelyConstants.sharedDefaults?.set(false, forKey: zoneReadyKey)
            do { try await saveRecord(tunnel) } catch { throw CloudSyncError.wrap(error) }
        } catch {
            throw CloudSyncError.wrap(error)
        }
    }

    private func saveRecord(_ tunnel: SyncedTunnel) async throws {
        do {
            try await ensureZone()
            let record = CKRecord(recordType: recordType, recordID: recordID(tunnel.id))
            record.encryptedValues["name"] = tunnel.name
            record.encryptedValues["kind"] = tunnel.kind.rawValue
            record.encryptedValues["configuration"] = tunnel.configuration
            record["modifiedAt"] = tunnel.modifiedAt
            let (results, _) = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
            for result in results.values { _ = try result.get() }
        } catch let error as CKError where error.code == .partialFailure {
            throw (error.partialErrorsByItemID?.values.first as? CKError) ?? error
        }
    }

    public func delete(id: UUID) async throws {
        do {
            let (_, results) = try await database.modifyRecords(saving: [], deleting: [recordID(id)])
            for result in results.values {
                do { try result.get() } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {}
            }
        } catch let error as CKError where error.code == .zoneNotFound {
            return
        } catch {
            throw CloudSyncError.wrap(error)
        }
    }

    private let zoneReadyKey = "iCloudZoneReady"

    private func ensureZone() async throws {
        if TunelyConstants.sharedDefaults?.bool(forKey: zoneReadyKey) == true { return }
        _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
        TunelyConstants.sharedDefaults?.set(true, forKey: zoneReadyKey)
    }

    private func recordID(_ id: UUID) -> CKRecord.ID {
        CKRecord.ID(recordName: id.uuidString, zoneID: zoneID)
    }

    private static func tunnel(from record: CKRecord) -> SyncedTunnel? {
        guard let id = UUID(uuidString: record.recordID.recordName),
              let name = record.encryptedValues["name"] as? String,
              let kindRaw = record.encryptedValues["kind"] as? String, let kind = TunnelKind(rawValue: kindRaw),
              let configuration = record.encryptedValues["configuration"] as? String,
              let modifiedAt = record["modifiedAt"] as? Date else { return nil }
        return SyncedTunnel(id: id, name: name, kind: kind, configuration: configuration, modifiedAt: modifiedAt)
    }
}

/// Nettoyage de la première version de la synchro, qui passait par le trousseau iCloud.
enum LegacyKeychainSync {
    static func purge() {
        let key = "legacyKeychainSyncPurged"
        guard TunelyConstants.sharedDefaults?.bool(forKey: key) != true else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "fr.antho88.tunely.icloud",
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
        ]
        SecItemDelete(query as CFDictionary)
        TunelyConstants.sharedDefaults?.set(true, forKey: key)
    }
}

/// État d'un tunnel local vu par la synchronisation.
public struct LocalTunnelState: Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: TunnelKind
    public var configuration: String
    public var modifiedAt: Date?
    /// Le tunnel a déjà été envoyé dans iCloud depuis cet appareil (ou en vient).
    public var isSynced: Bool

    public init(id: UUID, name: String, kind: TunnelKind, configuration: String, modifiedAt: Date?, isSynced: Bool) {
        self.id = id
        self.name = name
        self.kind = kind
        self.configuration = configuration
        self.modifiedAt = modifiedAt
        self.isSynced = isSynced
    }

    public var asSynced: SyncedTunnel {
        SyncedTunnel(id: id, name: name, kind: kind, configuration: configuration, modifiedAt: modifiedAt ?? Date())
    }
}

public enum SyncAction: Equatable, Sendable {
    /// Envoyer la version locale dans iCloud.
    case upload(SyncedTunnel)
    /// Créer localement un tunnel venu d'un autre appareil.
    case createLocal(SyncedTunnel)
    /// Remplacer la version locale par une version plus récente venue d'iCloud.
    case updateLocal(SyncedTunnel)
    /// Supprimer un tunnel effacé sur un autre appareil.
    case deleteLocal(UUID)
    /// Contenu identique : marquer le tunnel local comme synchronisé.
    case markSynced(UUID)
}

/// Calcule les actions de synchronisation. Fonction pure, testée unitairement.
/// Règle de conflit : la modification la plus récente l'emporte.
public enum SyncPlanner {
    public static func plan(local: [LocalTunnelState], remote: [SyncedTunnel]) -> [SyncAction] {
        let remoteByID = Dictionary(remote.map { ($0.id, $0) }, uniquingKeysWith: { $0.modifiedAt >= $1.modifiedAt ? $0 : $1 })
        let localIDs = Set(local.map(\.id))
        var actions: [SyncAction] = []

        for tunnel in local {
            guard let copy = remoteByID[tunnel.id] else {
                // Absent d'iCloud : effacé ailleurs s'il y était déjà, sinon nouveau ici.
                actions.append(tunnel.isSynced ? .deleteLocal(tunnel.id) : .upload(tunnel.asSynced))
                continue
            }
            if copy.name == tunnel.name, copy.configuration == tunnel.configuration {
                if !tunnel.isSynced { actions.append(.markSynced(tunnel.id)) }
                continue
            }
            if copy.modifiedAt > (tunnel.modifiedAt ?? .distantPast) {
                actions.append(.updateLocal(copy))
            } else {
                actions.append(.upload(tunnel.asSynced))
            }
        }

        for copy in remoteByID.values.sorted(by: { $0.name < $1.name }) where !localIDs.contains(copy.id) {
            actions.append(.createLocal(copy))
        }
        return actions
    }
}
