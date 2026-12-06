import Foundation

/// Méthode d'envoi du code à usage unique (OTP), comme dans Partout.
public enum OpenVPNOTPMethod: String, Codable, Sendable, CaseIterable {
    /// Pas d'OTP.
    case none
    /// Code ajouté à la fin du mot de passe.
    case append
    /// Format « SCRV1 » (static-challenge) : mot de passe et code encodés ensemble.
    case encode

    public var displayName: String {
        switch self {
        case .none: "Aucun"
        case .append: "Ajouté au mot de passe"
        case .encode: "Challenge (SCRV1)"
        }
    }
}

/// Tunnel OpenVPN tel que Tunely le stocke : le fichier .ovpn d'origine (certificats intégrés)
/// et les secrets saisis à part. Le tout est enregistré dans le Keychain, jamais dans l'App Group.
/// Le code OTP, lui, n'est jamais enregistré : il est demandé à chaque connexion.
public struct OpenVPNProfile: Codable, Equatable, Sendable {
    public var ovpn: String
    public var username: String
    public var password: String
    /// Phrase de passe de la clé privée chiffrée, si besoin.
    public var passphrase: String
    public var otpMethod: OpenVPNOTPMethod

    public init(ovpn: String, username: String = "", password: String = "", passphrase: String = "",
                otpMethod: OpenVPNOTPMethod = .none) {
        self.ovpn = ovpn
        self.username = username
        self.password = password
        self.passphrase = passphrase
        self.otpMethod = otpMethod
    }

    public var info: OpenVPNConfigInfo { OpenVPNConfigInspector.inspect(ovpn) }

    /// Le tunnel ne peut démarrer qu'avec un code saisi par l'utilisateur.
    public var requiresOTP: Bool { otpMethod != .none }

    /// Texte stocké (Keychain, iCloud) : JSON compact, clés triées pour une comparaison stable.
    public func encoded() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(self), as: UTF8.self)
    }

    public static func decode(_ text: String) throws -> OpenVPNProfile {
        try JSONDecoder().decode(OpenVPNProfile.self, from: Data(text.utf8))
    }
}

/// Options transmises au démarrage du tunnel (`startVPNTunnel(options:)`).
public enum OpenVPNStartOption {
    public static let otp = "fr.antho88.tunely.otp"
}

/// Ce que Tunely sait d'un fichier .ovpn, sans le déchiffrer : de quoi guider l'utilisateur.
/// L'analyse complète (chiffrement, options du serveur) est faite par Partout.
public struct OpenVPNConfigInfo: Equatable, Sendable {
    public struct Remote: Equatable, Sendable {
        public var host: String
        public var port: Int?
        public var proto: String?
    }

    public var remotes: [Remote] = []
    /// Blocs intégrés présents (`ca`, `cert`, `key`, `tls-auth`, `tls-crypt`…).
    public var inlineBlocks: Set<String> = []
    /// `auth-user-pass` : le serveur attend un identifiant et un mot de passe.
    public var requiresCredentials = false
    /// La clé privée intégrée est chiffrée : une phrase de passe sera nécessaire.
    public var hasEncryptedKey = false
    /// `static-challenge` : le serveur demande un code (OTP) en plus du mot de passe.
    public var hasStaticChallenge = false
    /// Texte de la question du static-challenge, s'il y en a un.
    public var challengeText: String?
    public var errors: [String] = []
    public var warnings: [String] = []

    public var isValid: Bool { errors.isEmpty }

    /// Adresse affichée dans la liste et les Réglages iOS.
    public var primaryServer: String? {
        guard let remote = remotes.first else { return nil }
        return remote.port.map { "\(remote.host):\($0)" } ?? remote.host
    }
}

public enum OpenVPNConfigInspector {
    /// Fichiers qu'une configuration peut référencer au lieu de les intégrer.
    private static let fileDirectives: Set<String> = [
        "ca", "cert", "key", "tls-auth", "tls-crypt", "tls-crypt-v2", "pkcs12", "secret", "extra-certs",
    ]

    public static func inspect(_ text: String) -> OpenVPNConfigInfo {
        var info = OpenVPNConfigInfo()
        var defaultProto: String?
        var defaultPort: Int?
        var openBlock: String?
        var blockContent: [Substring] = []
        var isClient = false

        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if let block = openBlock {
                if line.lowercased() == "</\(block)>" {
                    info.inlineBlocks.insert(block)
                    if block == "key" {
                        let content = blockContent.joined(separator: "\n")
                        info.hasEncryptedKey = content.contains("ENCRYPTED")
                    }
                    openBlock = nil
                    blockContent = []
                } else {
                    blockContent.append(rawLine)
                }
                continue
            }
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if line.hasPrefix("<"), line.hasSuffix(">"), !line.hasPrefix("</") {
                openBlock = String(line.dropFirst().dropLast()).lowercased()
                continue
            }

            let parts = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let directive = parts.first?.lowercased() else { continue }
            let args = Array(parts.dropFirst())

            switch directive {
            case "client", "tls-client":
                isClient = true
            case "remote":
                guard let host = args.first else {
                    info.errors.append("Ligne « remote » sans adresse de serveur.")
                    continue
                }
                info.remotes.append(.init(host: host, port: args.count > 1 ? Int(args[1]) : nil,
                                          proto: args.count > 2 ? args[2].lowercased() : nil))
            case "port":
                defaultPort = args.first.flatMap(Int.init)
            case "proto":
                defaultProto = args.first?.lowercased()
            case "auth-user-pass":
                info.requiresCredentials = true
                if !args.isEmpty {
                    info.warnings.append("Le fichier d'identifiants « \(args[0]) » est ignoré : saisissez l'identifiant et le mot de passe dans Tunely.")
                }
            case "static-challenge":
                info.hasStaticChallenge = true
                info.challengeText = staticChallengeText(line)
            case _ where fileDirectives.contains(directive):
                // `key-direction`, etc. ne sont pas concernés : seuls les chemins de fichiers posent problème.
                if let path = args.first, !(directive == "tls-auth" && path == "[inline]") {
                    info.errors.append("« \(directive) \(path) » renvoie à un fichier externe : intégrez son contenu dans un bloc <\(directive)>.")
                }
            case "up", "down", "script-security", "route-up", "ipchange", "tls-verify", "auth-user-pass-verify":
                info.warnings.append("« \(directive) » est ignoré : iOS n'exécute pas de scripts.")
            case "dev":
                if let dev = args.first?.lowercased(), dev.hasPrefix("tap") {
                    info.errors.append("Le mode TAP (couche 2) n'est pas pris en charge par iOS : seul TUN fonctionne.")
                }
            default:
                continue
            }
        }

        if let block = openBlock {
            info.errors.append("Bloc <\(block)> jamais refermé.")
        }
        // Les valeurs par défaut s'appliquent aux « remote » qui ne précisent pas port ou protocole.
        info.remotes = info.remotes.map { remote in
            var remote = remote
            remote.port = remote.port ?? defaultPort
            remote.proto = remote.proto ?? defaultProto
            return remote
        }
        if info.remotes.isEmpty {
            info.errors.append("Aucun serveur (ligne « remote ») dans la configuration.")
        }
        if !info.inlineBlocks.contains("ca"), !info.errors.contains(where: { $0.hasPrefix("« ca ") }) {
            info.errors.append("Certificat de l'autorité (bloc <ca>) manquant.")
        }
        if !isClient {
            info.warnings.append("Directive « client » absente : la configuration est traitée comme une configuration client.")
        }
        return info
    }

    /// `static-challenge "Entrez votre code" 1` → « Entrez votre code ».
    private static func staticChallengeText(_ line: String) -> String? {
        guard let first = line.firstIndex(of: "\""),
              let last = line.lastIndex(of: "\""), first < last else { return nil }
        let text = line[line.index(after: first)..<last]
        return text.isEmpty ? nil : String(text)
    }
}
