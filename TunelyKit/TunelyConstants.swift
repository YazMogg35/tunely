import Foundation

/// Identifiants partagés entre l'app, les extensions de tunnel et l'extension widget.
public enum TunelyConstants {
    public static let appGroupID = "group.fr.antho88.tunely"
    public static let keychainGroupSuffix = "fr.antho88.tunely.shared"
    public static let keychainService = "fr.antho88.tunely.config"
    public static let wireGuardExtensionID = "fr.antho88.tunely.WireGuardTunnel"
    public static let openVPNExtensionID = "fr.antho88.tunely.OpenVPNTunnel"
    /// Identifiant (kind) de la tuile du centre de contrôle.
    public static let tunnelControlKind = "fr.antho88.tunely.control.tunnel"

    /// Groupe d'accès Keychain complet (préfixé par l'identifiant d'équipe).
    /// Le préfixe est injecté dans chaque Info.plist via la clé `AppIdentifierPrefix`.
    public static var keychainAccessGroup: String? {
        guard let prefix = Bundle.main.object(forInfoDictionaryKey: "AppIdentifierPrefix") as? String,
              !prefix.isEmpty, !prefix.hasPrefix("$(") else { return nil }
        return prefix + keychainGroupSuffix
    }

    public static var sharedContainerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    }

    public static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: appGroupID)
    }
}

/// Messages échangés entre l'app et une extension de tunnel (`sendProviderMessage`).
public enum ProviderMessage {
    public static let runtimeStats = Data("stats".utf8)
}
