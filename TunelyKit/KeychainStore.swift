import Foundation
import Security

/// Stocke les configurations complètes (clés, mots de passe) dans le Keychain partagé.
/// L'app et les extensions y accèdent via la référence persistante portée par
/// `NETunnelProviderProtocol.passwordReference`.
public struct KeychainStore: Sendable {
    public enum Failure: LocalizedError {
        case status(OSStatus)
        case notFound

        public var errorDescription: String? {
            switch self {
            case .status(let status):
                let message = SecCopyErrorMessageString(status, nil) as String? ?? "code \(status)"
                return "Erreur du trousseau : \(message)"
            case .notFound:
                return "Configuration introuvable dans le trousseau."
            }
        }
    }

    public static let shared = KeychainStore(accessGroup: TunelyConstants.keychainAccessGroup)

    public let accessGroup: String?
    public let service: String

    public init(accessGroup: String?, service: String = TunelyConstants.keychainService) {
        self.accessGroup = accessGroup
        self.service = service
    }

    /// Enregistre (ou remplace) une configuration et renvoie sa référence persistante.
    @discardableResult
    public func save(_ data: Data, account: String, label: String) throws -> Data {
        delete(account: account)
        var query = baseQuery(account: account)
        query[kSecAttrLabel as String] = label
        query[kSecValueData as String] = data
        // Pas de synchronisation iCloud ni de sauvegarde : le secret reste sur cet appareil.
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        query[kSecReturnPersistentRef as String] = true

        var result: CFTypeRef?
        let status = SecItemAdd(query as CFDictionary, &result)
        guard status == errSecSuccess else { throw Failure.status(status) }
        guard let reference = result as? Data else { throw Failure.notFound }
        return reference
    }

    public func load(persistentReference: Data) throws -> Data {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecValuePersistentRef as String: persistentReference,
            kSecReturnData as String: true,
            // macOS : trousseau moderne (groupes d'accès partagés avec les extensions). Sans effet sur iOS.
            kSecUseDataProtectionKeychain as String: true,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { throw Failure.notFound }
        guard status == errSecSuccess else { throw Failure.status(status) }
        guard let data = result as? Data else { throw Failure.notFound }
        return data
    }

    public func delete(account: String) {
        SecItemDelete(baseQuery(account: account) as CFDictionary)
    }

    private func baseQuery(account: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false,
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let accessGroup { query[kSecAttrAccessGroup as String] = accessGroup }
        return query
    }
}
