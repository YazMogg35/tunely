import Foundation
import Network
import NetworkExtension
#if os(macOS)
import CoreWLAN
#endif

/// Réseau utilisé en ce moment, pour savoir si les règles à la demande couperaient le tunnel.
public enum CurrentNetwork {
    public struct Info: Sendable {
        public var interface: OnDemandRule.Interface
        public var ssid: String?
    }

    /// `nil` si aucun réseau n'est disponible. Le SSID n'est fourni par iOS qu'aux apps qui ont
    /// une configuration VPN active (et l'entitlement « Access Wi-Fi Information »).
    public static func read() async -> Info? {
        let path = await currentPath()
        guard path.status == .satisfied else { return nil }
        if path.usesInterfaceType(.wifi) {
            return Info(interface: .wiFi, ssid: await currentSSID())
        }
        if path.usesInterfaceType(.cellular) {
            return Info(interface: .cellular, ssid: nil)
        }
        return Info(interface: .any, ssid: nil)
    }

    /// SSID du Wi-Fi actuel. Sur macOS, il n'est fourni qu'aux apps autorisées à utiliser
    /// la localisation : sans cette autorisation, `nil`.
    public static func currentSSID() async -> String? {
        #if os(macOS)
        CWWiFiClient.shared().interface()?.ssid()
        #else
        await NEHotspotNetwork.fetchCurrent()?.ssid
        #endif
    }

    private static func currentPath() async -> Network.NWPath {
        await withCheckedContinuation { continuation in
            let monitor = NWPathMonitor()
            let once = OnceFlag()
            monitor.pathUpdateHandler = { path in
                guard once.claim() else { return }
                monitor.cancel()
                continuation.resume(returning: path)
            }
            monitor.start(queue: DispatchQueue(label: "fr.antho88.tunely.path"))
        }
    }
}

private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
