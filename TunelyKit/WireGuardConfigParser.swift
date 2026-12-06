import Foundation

public struct WireGuardParseResult: Sendable {
    public let configuration: WireGuardConfiguration
    /// Directives reconnues mais ignorées car sans effet sur iOS.
    public let warnings: [String]
}

public enum WireGuardParseError: LocalizedError, Equatable, Sendable {
    case empty
    case invalidLine(line: Int)
    case unknownSection(String, line: Int)
    case keyOutsideSection(String, line: Int)
    case unknownKey(String, line: Int)
    case duplicateKey(String, line: Int)
    case invalidValue(key: String, line: Int)
    case missingInterface
    case multipleInterfaces(line: Int)
    case missingPrivateKey
    case missingPublicKey(peer: Int)
    case duplicatePeer(peer: Int)

    public var errorDescription: String? {
        switch self {
        case .empty:
            "La configuration est vide."
        case .invalidLine(let line):
            "Ligne \(line) : syntaxe invalide (attendu « Clé = Valeur »)."
        case .unknownSection(let name, let line):
            "Ligne \(line) : section [\(name)] inconnue."
        case .keyOutsideSection(let key, let line):
            "Ligne \(line) : « \(key) » est en dehors d'une section [Interface] ou [Peer]."
        case .unknownKey(let key, let line):
            "Ligne \(line) : directive « \(key) » inconnue."
        case .duplicateKey(let key, let line):
            "Ligne \(line) : « \(key) » est déjà défini dans cette section."
        case .invalidValue(let key, let line):
            "Ligne \(line) : valeur invalide pour « \(key) »."
        case .missingInterface:
            "Section [Interface] manquante."
        case .multipleInterfaces(let line):
            "Ligne \(line) : une seule section [Interface] est autorisée."
        case .missingPrivateKey:
            "La section [Interface] doit contenir une PrivateKey."
        case .missingPublicKey(let peer):
            "Le pair n° \(peer) n'a pas de PublicKey."
        case .duplicatePeer(let peer):
            "Le pair n° \(peer) a la même clé publique qu'un autre pair."
        }
    }
}

/// Parseur du format wg-quick (`.conf`), compatible avec les fichiers produits par les
/// fournisseurs et par `wg-quick`. Les clés sont insensibles à la casse ; `#` débute un commentaire.
public enum WireGuardConfigParser {
    /// Directives wg-quick qui n'ont pas de sens sur iOS : ignorées avec un avertissement.
    private static let scriptKeys: Set<String> = ["preup", "postup", "predown", "postdown"]
    private static let noEffectKeys: Set<String> = ["table", "saveconfig", "fwmark"]

    private enum Section { case interface, peer }

    private struct InterfaceBuilder {
        var privateKey: String?
        var addresses: [String] = []
        var dnsServers: [String] = []
        var dnsSearch: [String] = []
        var listenPort: UInt16?
        var mtu: UInt16?
        var seen: Set<String> = []
    }

    private struct PeerBuilder {
        var publicKey: String?
        var presharedKey: String?
        var allowedIPs: [String] = []
        var endpoint: String?
        var keepalive: UInt16?
        var seen: Set<String> = []
    }

    public static func parse(_ text: String) throws -> WireGuardParseResult {
        var section: Section?
        var interface: InterfaceBuilder?
        var peers: [PeerBuilder] = []
        var warnings: [String] = []
        var sawContent = false

        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        for (index, rawLine) in lines.enumerated() {
            let lineNumber = index + 1
            var line = Substring(rawLine)
            if let hash = line.firstIndex(of: "#") { line = line[..<hash] }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            sawContent = true

            if trimmed.hasPrefix("[") {
                guard trimmed.hasSuffix("]") else { throw WireGuardParseError.invalidLine(line: lineNumber) }
                let name = trimmed.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
                switch name.lowercased() {
                case "interface":
                    if interface != nil { throw WireGuardParseError.multipleInterfaces(line: lineNumber) }
                    interface = InterfaceBuilder()
                    section = .interface
                case "peer":
                    peers.append(PeerBuilder())
                    section = .peer
                default:
                    throw WireGuardParseError.unknownSection(name, line: lineNumber)
                }
                continue
            }

            guard let equal = trimmed.firstIndex(of: "=") else {
                throw WireGuardParseError.invalidLine(line: lineNumber)
            }
            let key = trimmed[..<equal].trimmingCharacters(in: .whitespaces)
            let value = trimmed[trimmed.index(after: equal)...].trimmingCharacters(in: .whitespaces)
            let lowerKey = key.lowercased()
            guard !key.isEmpty else { throw WireGuardParseError.invalidLine(line: lineNumber) }
            guard let currentSection = section else {
                throw WireGuardParseError.keyOutsideSection(key, line: lineNumber)
            }

            if scriptKeys.contains(lowerKey) {
                warnings.append("Ligne \(lineNumber) : « \(key) » est ignoré, iOS n'exécute pas de scripts.")
                continue
            }
            if noEffectKeys.contains(lowerKey) {
                warnings.append("Ligne \(lineNumber) : « \(key) » est ignoré, sans effet sur iOS.")
                continue
            }

            switch currentSection {
            case .interface:
                try apply(key: key, lowerKey: lowerKey, value: value, line: lineNumber, to: &interface!)
            case .peer:
                try apply(key: key, lowerKey: lowerKey, value: value, line: lineNumber, to: &peers[peers.count - 1])
            }
        }

        guard sawContent else { throw WireGuardParseError.empty }
        guard let builtInterface = interface else { throw WireGuardParseError.missingInterface }
        guard let privateKey = builtInterface.privateKey else { throw WireGuardParseError.missingPrivateKey }

        var configInterface = WireGuardConfiguration.Interface(privateKey: privateKey)
        configInterface.addresses = builtInterface.addresses
        configInterface.dnsServers = builtInterface.dnsServers
        configInterface.dnsSearchDomains = builtInterface.dnsSearch
        configInterface.listenPort = builtInterface.listenPort
        configInterface.mtu = builtInterface.mtu

        var configPeers: [WireGuardConfiguration.Peer] = []
        var publicKeys: Set<String> = []
        for (index, builder) in peers.enumerated() {
            guard let publicKey = builder.publicKey else {
                throw WireGuardParseError.missingPublicKey(peer: index + 1)
            }
            guard publicKeys.insert(publicKey).inserted else {
                throw WireGuardParseError.duplicatePeer(peer: index + 1)
            }
            var peer = WireGuardConfiguration.Peer(publicKey: publicKey)
            peer.presharedKey = builder.presharedKey
            peer.allowedIPs = builder.allowedIPs
            peer.endpoint = builder.endpoint
            peer.persistentKeepalive = builder.keepalive
            configPeers.append(peer)
        }

        return WireGuardParseResult(
            configuration: WireGuardConfiguration(interface: configInterface, peers: configPeers),
            warnings: warnings
        )
    }

    // MARK: - Sections

    private static func apply(key: String, lowerKey: String, value: String, line: Int,
                              to builder: inout InterfaceBuilder) throws {
        let multiValued: Set<String> = ["address", "dns"]
        if !multiValued.contains(lowerKey) {
            guard builder.seen.insert(lowerKey).inserted else {
                throw WireGuardParseError.duplicateKey(key, line: line)
            }
        }
        switch lowerKey {
        case "privatekey":
            guard WireGuardConfiguration.isValidKey(value) else {
                throw WireGuardParseError.invalidValue(key: key, line: line)
            }
            builder.privateKey = value
        case "address":
            for item in list(value) {
                guard IPValidation.isCIDR(item) else { throw WireGuardParseError.invalidValue(key: key, line: line) }
                builder.addresses.append(item)
            }
        case "dns":
            for item in list(value) {
                if IPValidation.isIPAddress(item) {
                    builder.dnsServers.append(item)
                } else if IPValidation.isHostname(item) {
                    builder.dnsSearch.append(item)
                } else {
                    throw WireGuardParseError.invalidValue(key: key, line: line)
                }
            }
        case "listenport":
            builder.listenPort = try port(value, key: key, line: line)
        case "mtu":
            guard let mtu = UInt16(value), mtu >= 576 else {
                throw WireGuardParseError.invalidValue(key: key, line: line)
            }
            builder.mtu = mtu
        default:
            throw WireGuardParseError.unknownKey(key, line: line)
        }
    }

    private static func apply(key: String, lowerKey: String, value: String, line: Int,
                              to builder: inout PeerBuilder) throws {
        if lowerKey != "allowedips" {
            guard builder.seen.insert(lowerKey).inserted else {
                throw WireGuardParseError.duplicateKey(key, line: line)
            }
        }
        switch lowerKey {
        case "publickey":
            guard WireGuardConfiguration.isValidKey(value) else {
                throw WireGuardParseError.invalidValue(key: key, line: line)
            }
            builder.publicKey = value
        case "presharedkey":
            guard WireGuardConfiguration.isValidKey(value) else {
                throw WireGuardParseError.invalidValue(key: key, line: line)
            }
            builder.presharedKey = value
        case "allowedips":
            for item in list(value) {
                guard IPValidation.isCIDR(item) else { throw WireGuardParseError.invalidValue(key: key, line: line) }
                builder.allowedIPs.append(item)
            }
        case "endpoint":
            guard IPValidation.isEndpoint(value) else {
                throw WireGuardParseError.invalidValue(key: key, line: line)
            }
            builder.endpoint = value
        case "persistentkeepalive":
            if value.lowercased() == "off" {
                builder.keepalive = nil
            } else {
                guard let seconds = UInt16(value) else {
                    throw WireGuardParseError.invalidValue(key: key, line: line)
                }
                builder.keepalive = seconds == 0 ? nil : seconds
            }
        default:
            throw WireGuardParseError.unknownKey(key, line: line)
        }
    }

    private static func list(_ value: String) -> [String] {
        value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func port(_ value: String, key: String, line: Int) throws -> UInt16 {
        guard let port = UInt16(value) else { throw WireGuardParseError.invalidValue(key: key, line: line) }
        return port
    }
}
