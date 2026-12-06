import Foundation
@preconcurrency import NetworkExtension
import TunelyKit
import TunelyPartout

final class PacketTunnelProvider: NEPacketTunnelProvider, @unchecked Sendable {
    private let log = LogStore.shared
    private var runtime: PartoutProviderRuntime?
    /// Arrêt demandé pendant la négociation : l'attente de la connexion s'interrompt.
    private var stopRequested = false
    /// Délai maximal pour établir la première connexion.
    private let connectTimeout: Duration = .seconds(30)

    override func startTunnel(options: [String: NSObject]?) async throws {
        registerLogger()
        let proto = protocolConfiguration as? NETunnelProviderProtocol
        log.log("Démarrage OpenVPN demandé\(options?["is-on-demand"] != nil ? " (à la demande)" : "").", source: "extension")
        do {
            guard let proto, let id = proto.tunnelID, let reference = proto.passwordReference else {
                throw TunnelProviderError.missingConfiguration
            }
            let stored = try KeychainStore.shared.load(persistentReference: reference)
            let profile = try OpenVPNProfile.decode(String(decoding: stored, as: UTF8.self))
            // Le code OTP n'est jamais enregistré : il arrive avec la demande de connexion faite par l'app.
            let otp = (options?[OpenVPNStartOption.otp] as? String)
            let partoutProfile = try OpenVPNPartout.partoutProfile(
                id: id, name: proto.serverAddress ?? "OpenVPN", profile: profile, otp: otp
            )
            guard let defaults = TunelyConstants.sharedDefaults else { throw TunnelProviderError.missingConfiguration }
            let runtime = try PartoutProviderRuntime(
                provider: self,
                profile: partoutProfile,
                options: .init(dnsFallbackServers: [], logsSnapshots: false),
                defaults: defaults,
                logsPrivateData: false,
                cacheDir: FileManager.default.temporaryDirectory.path(),
                logger: partoutCoreLogger
            )
            self.runtime = runtime
            // État de la session précédente effacé : seul l'état de cette connexion compte.
            runtime.environment.reset()
            try await runtime.startTunnel()
            // iOS considère le tunnel « connecté » dès que startTunnel se termine : on attend donc que
            // la négociation OpenVPN aboutisse. Pendant ce temps, l'app et les Réglages affichent « Connexion… ».
            try await waitForConnection(runtime, server: proto.serverAddress ?? "le serveur")
            log.log("Tunnel actif.", source: "extension")
            publishState(active: true)
        } catch is CancellationError {
            // Arrêt demandé pendant la négociation : pas une erreur.
            log.log("Connexion annulée.", source: "extension")
            await runtime?.stopTunnel()
            runtime = nil
            throw CancellationError()
        } catch {
            let message = (error as? LocalizedError)?.errorDescription
                ?? (error as? PartoutError)?.frenchDescription
                ?? "Erreur inconnue."
            log.log("Échec du démarrage : \(message)", source: "extension")
            await runtime?.stopTunnel()
            runtime = nil
            publishState(active: false)
            // NSError avec description : seul format dont le message survit jusqu'à l'app.
            throw NSError(domain: "fr.antho88.tunely.openvpn", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
        }
    }

    /// Attend la fin de la négociation OpenVPN, une erreur définitive ou le délai maximal.
    private func waitForConnection(_ runtime: PartoutProviderRuntime, server: String) async throws {
        let deadline = ContinuousClock.now + connectTimeout
        var lastError: PartoutError?
        while ContinuousClock.now < deadline {
            if stopRequested { throw CancellationError() }
            if runtime.environment.environmentValue(forKey: TunnelEnvironmentKeys.connectionStatus) == .connected {
                return
            }
            if let raw = runtime.environment.environmentValue(forKey: TunnelEnvironmentKeys.lastErrorCode),
               let error = PartoutError(rawValue: raw),
               // `unhandled` suit chaque échec (« plus de serveur à essayer ») : il masquerait la vraie cause.
               error.code != .unhandled {
                if error.rawValue != lastError?.rawValue {
                    log.log("Tentative échouée : \(error.frenchDescription)", source: "extension")
                }
                lastError = error
                // Inutile de réessayer : identifiants, phrase de passe ou certificat refusés.
                if error.isDefinitive { throw OpenVPNPartoutError.partout(error) }
            }
            try await Task.sleep(for: .milliseconds(250))
        }
        if let lastError, lastError.code != .timeout {
            throw OpenVPNPartoutError.partout(lastError)
        }
        throw TunnelProviderError.adapter(
            "\(server) ne répond pas. Vérifiez l'adresse et le port, et que le serveur est joignable depuis ce réseau "
            + "(depuis chez vous, l'adresse IP publique de votre box ne l'est pas toujours)."
        )
    }

    override func stopTunnel(with reason: NEProviderStopReason) async {
        stopRequested = true
        log.log("Arrêt du tunnel OpenVPN (code \(reason.rawValue)).", source: "extension")
        publishState(active: false)
        await runtime?.stopTunnel()
        runtime = nil
    }

    override func handleAppMessage(_ messageData: Data) async -> Data? {
        // Seuls les compteurs sortent de l'extension.
        guard messageData == ProviderMessage.runtimeStats, let runtime else { return nil }
        let count = runtime.environment.environmentValue(forKey: TunnelEnvironmentKeys.dataCount)
        let stats = TunnelRuntimeStats(receivedBytes: count?.received ?? 0, sentBytes: count?.sent ?? 0)
        return try? JSONEncoder().encode(stats)
    }

    override func sleep() async {
        await runtime?.sleep()
    }

    override func wake() {
        runtime?.wake()
    }

    // MARK: - Tuiles

    private func publishState(active: Bool) {
        guard let id = (protocolConfiguration as? NETunnelProviderProtocol)?.tunnelID else { return }
        TunnelStatusStore.setActive(active, for: id)
        ControlRefresher.reloadTunnelControls()
    }

    // MARK: - Journal

    /// Les messages de Partout rejoignent le journal Tunely (masquage des secrets compris).
    /// Partout n'écrit pas les données privées (`logsPrivateData: false`).
    private func registerLogger() {
        var builder = PartoutLogger.Builder()
        builder.maxLevel = .info
        builder.setDestination(TunelyLogDestination(), for: LoggerCategory.allCases)
        PartoutLogger.register(builder.build())
    }
}

private struct TunelyLogDestination: LoggerDestination {
    func append(_ level: DebugLog.Level, _ msg: String) {
        LogStore.shared.log(msg, source: level <= .error ? "openvpn ⚠︎" : "openvpn")
    }
}

/// Journal du cœur natif (Zig/C) de Partout.
private nonisolated func partoutCoreLogger(
    _ ctx: UnsafeMutableRawPointer?,
    _ profileId: UnsafePointer<CChar>?,
    _ level: Int32,
    _ message: UnsafePointer<CChar>?
) {
    guard let level = DebugLog.Level(rawValue: Int(level)), level <= .info, let message else { return }
    LogStore.shared.log(String(cString: message), source: level <= .error ? "openvpn ⚠︎" : "openvpn")
}

enum TunnelProviderError: LocalizedError {
    case missingConfiguration
    case adapter(String)

    var errorDescription: String? {
        switch self {
        case .missingConfiguration: "Configuration du tunnel absente du trousseau."
        case .adapter(let message): message
        }
    }
}
