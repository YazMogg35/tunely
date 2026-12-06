import Foundation
import NetworkExtension
import TunelyKit
import WireGuardKit

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let log = LogStore.shared

    private lazy var adapter = WireGuardAdapter(with: self) { [log] level, message in
        log.log(message, source: level == .error ? "wireguard ⚠︎" : "wireguard")
    }

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        let name = protocolConfiguration.localizedDescriptionForLog
        log.log("Démarrage de « \(name) » demandé\(options?["is-on-demand"] != nil ? " (à la demande)" : "").", source: "extension")

        let configuration: TunnelConfiguration
        do {
            configuration = try loadConfiguration()
        } catch {
            log.log("Configuration illisible : \(error.localizedDescription)", source: "extension")
            completionHandler(error)
            return
        }

        adapter.start(tunnelConfiguration: configuration) { [log, self] adapterError in
            if let adapterError {
                let message = PacketTunnelProvider.describe(adapterError)
                log.log("Échec du démarrage : \(message)", source: "extension")
                self.publishState(active: false)
                completionHandler(TunnelProviderError.adapter(message))
            } else {
                log.log("Tunnel actif.", source: "extension")
                self.publishState(active: true)
                completionHandler(nil)
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        log.log("Arrêt du tunnel (raison : \(reason.frenchDescription)).", source: "extension")
        // Arrêt décidé ici, depuis les Réglages iOS ou par un autre tunnel : les tuiles sont prévenues.
        publishState(active: false)
        adapter.stop { [log] error in
            if let error {
                log.log("Erreur à l'arrêt : \(PacketTunnelProvider.describe(error))", source: "extension")
            }
            completionHandler()
        }
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        guard let completionHandler else { return }
        guard messageData == ProviderMessage.runtimeStats else {
            completionHandler(nil)
            return
        }
        adapter.getRuntimeConfiguration { uapi in
            guard let uapi else {
                completionHandler(nil)
                return
            }
            // Seuls les compteurs sortent de l'extension : jamais la sortie UAPI brute, qui contient les clés.
            completionHandler(try? JSONEncoder().encode(TunnelRuntimeStats(wireGuardUAPI: uapi)))
        }
    }

    // MARK: - Tuiles

    /// Enregistre l'état dans l'App Group et redessine les tuiles, même app fermée.
    private func publishState(active: Bool) {
        guard let id = (protocolConfiguration as? NETunnelProviderProtocol)?.tunnelID else { return }
        TunnelStatusStore.setActive(active, for: id)
        ControlRefresher.reloadTunnelControls()
    }

    // MARK: - Configuration

    private func loadConfiguration() throws -> TunnelConfiguration {
        guard let proto = protocolConfiguration as? NETunnelProviderProtocol,
              let reference = proto.passwordReference else {
            throw TunnelProviderError.missingConfiguration
        }
        let data = try KeychainStore.shared.load(persistentReference: reference)
        let parsed = try WireGuardConfigParser.parse(String(decoding: data, as: UTF8.self))
        return try parsed.configuration.wireGuardKitConfiguration()
    }

    private static func describe(_ error: WireGuardAdapterError) -> String {
        switch error {
        case .cannotLocateTunnelFileDescriptor:
            return "descripteur du tunnel introuvable"
        case .invalidState:
            return "état de l'adaptateur invalide"
        case .dnsResolution(let errors):
            let hosts = errors.map(\.address).joined(separator: ", ")
            return "résolution DNS impossible pour \(hosts)"
        case .setNetworkSettings(let error):
            return "réglages réseau refusés par iOS (\(error.localizedDescription))"
        case .startWireGuardBackend(let code):
            return "wireguard-go n'a pas démarré (code \(code))"
        }
    }
}

enum TunnelProviderError: LocalizedError {
    case missingConfiguration
    case invalidConfiguration(String)
    case adapter(String)

    var errorDescription: String? {
        switch self {
        case .missingConfiguration: "Configuration du tunnel absente du trousseau."
        case .invalidConfiguration(let field): "Configuration invalide : \(field)."
        case .adapter(let message): message
        }
    }
}

private extension NEVPNProtocol {
    var localizedDescriptionForLog: String {
        (self as? NETunnelProviderProtocol)?.serverAddress ?? "tunnel"
    }
}

private extension NEProviderStopReason {
    var frenchDescription: String {
        switch self {
        case .userInitiated: "demande de l'utilisateur"
        case .providerFailed: "échec du tunnel"
        case .noNetworkAvailable: "aucun réseau"
        case .unrecoverableNetworkChange: "changement de réseau"
        case .configurationDisabled: "configuration désactivée"
        case .configurationRemoved: "configuration supprimée"
        case .superceded: "remplacé par un autre VPN"
        case .userLogout: "déconnexion de l'utilisateur"
        case .userSwitch: "changement d'utilisateur"
        case .connectionFailed: "connexion impossible"
        case .sleep: "mise en veille"
        case .appUpdate: "mise à jour de l'app"
        case .idleTimeout: "inactivité"
        case .configurationFailed: "configuration refusée"
        case .authenticationCanceled: "authentification annulée"
        case .none: "aucune"
        case .providerDisabled: "extension désactivée"
        case .internalError: "erreur interne"
        @unknown default: "code \(rawValue)"
        }
    }
}
