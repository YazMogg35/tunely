import Foundation
import TunelyKit
import TunelyPartout

/// Pont entre le modèle Tunely (`OpenVPNProfile`) et Partout.
/// Compilé dans l'app (validation à l'import) et dans l'extension OpenVPN (connexion).
enum OpenVPNPartout {
    /// Analyse complète du .ovpn par Partout : chiffrement, options, phrase de passe de la clé.
    static func module(for profile: OpenVPNProfile) throws -> OpenVPNModule {
        let context = ModuleImportContext.OpenVPN(passphrase: profile.passphrase.isEmpty ? nil : profile.passphrase)
        do {
            guard let module = try PartoutRuntime().importModule(from: profile.ovpn, context: context) as? OpenVPNModule else {
                throw OpenVPNPartoutError.notOpenVPN
            }
            return module
        } catch let error as PartoutError {
            throw OpenVPNPartoutError.partout(error)
        }
    }

    /// Profil Partout prêt à démarrer. `otp` est le code saisi pour cette connexion.
    static func partoutProfile(id: UUID, name: String, profile: OpenVPNProfile, otp: String?) throws -> Profile {
        var builder = try module(for: profile).builder()
        if !profile.username.isEmpty || !profile.password.isEmpty {
            let otpMethod: OpenVPN.Credentials.OTPMethod = switch profile.otpMethod {
            case .none: .none
            case .append: .append
            case .encode: .encode
            }
            if otpMethod != .none, (otp ?? "").isEmpty { throw OpenVPNPartoutError.otpMissing }
            builder.credentials = OpenVPN.Credentials.Builder(
                username: profile.username, password: profile.password,
                otpMethod: otpMethod, otp: otpMethod == .none ? nil : otp
            ).build()
        } else if builder.configurationBuilder?.authUserPass == true {
            throw OpenVPNPartoutError.credentialsMissing
        }
        let module = try builder.build()
        return try Profile.Builder(id: id, name: name, modules: [module], activeModulesIds: [module.id]).build()
    }
}

enum OpenVPNPartoutError: LocalizedError {
    case notOpenVPN
    case otpMissing
    case credentialsMissing
    case partout(PartoutError)

    var errorDescription: String? {
        switch self {
        case .notOpenVPN: "Ce fichier n'est pas une configuration OpenVPN."
        case .otpMissing: "Code à usage unique requis : connectez ce tunnel depuis l'app Tunely."
        case .credentialsMissing: "Ce serveur demande un identifiant et un mot de passe : renseignez-les dans Tunely."
        case .partout(let error): error.frenchDescription
        }
    }
}

extension PartoutError {
    /// Erreur qui ne disparaîtra pas en réessayant.
    var isDefinitive: Bool {
        if let sub = subCode.flatMap(OpenVPNErrorCode.init(rawValue:)) {
            return [.passphraseRequired, .unableToDecrypt, .otpRequired, .tlsFailure,
                    .unsupportedAlgorithm, .unsupportedCompression, .unsupportedOption, .compressionMismatch].contains(sub)
        }
        return [.authentication, .parsing, .decoding, .crypto, .incompleteModule, .invalidField, .invalidValue].contains(code)
    }

    /// Message lisible, sans aucun élément de la configuration.
    var frenchDescription: String {
        // Le détail OpenVPN arrive en sous-code, quel que soit le code principal (souvent `parsing`).
        if let sub = subCode.flatMap(OpenVPNErrorCode.init(rawValue:)) {
            return switch sub {
            case .passphraseRequired: "La clé privée est chiffrée : saisissez sa phrase de passe."
            case .unableToDecrypt: "Phrase de passe incorrecte : impossible de déchiffrer la clé privée."
            case .otpRequired: "Code à usage unique requis."
            case .recoverableAuthentication: "Authentification refusée : vérifiez l'identifiant, le mot de passe ou le code."
            case .tlsFailure: "Échec TLS : certificat refusé ou invalide."
            case .connectionFailure: "Connexion au serveur impossible."
            case .serverShutdown: "Le serveur a fermé la connexion."
            case .compressionMismatch, .unsupportedCompression: "Compression non prise en charge par Tunely."
            case .unsupportedAlgorithm: "Algorithme de chiffrement non pris en charge."
            case .unsupportedOption: "Option de configuration non prise en charge."
            case .noRouting: "Le serveur n'a envoyé aucune route."
            }
        }
        return switch code {
        case .authentication: "Authentification refusée : vérifiez l'identifiant et le mot de passe."
        case .parsing, .decoding: "Configuration OpenVPN illisible."
        case .unknownImportedModule: "Ce fichier n'est pas une configuration OpenVPN reconnue."
        case .crypto: "Erreur cryptographique (certificat ou clé invalide)."
        case .dnsFailure: "Adresse du serveur introuvable (DNS)."
        case .timeout: "Le serveur ne répond pas."
        case .networkChanged, .linkNotActive: "Réseau indisponible."
        case .incompleteModule, .invalidField, .invalidValue: "Configuration OpenVPN incomplète ou invalide."
        default: "Erreur OpenVPN (\(code.rawValue))."
        }
    }
}
