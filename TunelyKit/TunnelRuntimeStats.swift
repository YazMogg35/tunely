import Foundation

/// Statistiques d'un tunnel actif, renvoyées par l'extension à l'app.
public struct TunnelRuntimeStats: Codable, Equatable, Sendable {
    public var receivedBytes: UInt64
    public var sentBytes: UInt64
    /// Handshake le plus récent parmi tous les pairs ; `nil` si aucun.
    public var lastHandshake: Date?

    public init(receivedBytes: UInt64 = 0, sentBytes: UInt64 = 0, lastHandshake: Date? = nil) {
        self.receivedBytes = receivedBytes
        self.sentBytes = sentBytes
        self.lastHandshake = lastHandshake
    }

    /// Lit la sortie UAPI de wireguard-go (`get=1`).
    /// Seuls les compteurs et horodatages sont lus : les clés sont ignorées.
    public init(wireGuardUAPI uapi: String) {
        self.init()
        var pendingSeconds: Int64 = 0
        for line in uapi.split(whereSeparator: \.isNewline) {
            guard let equal = line.firstIndex(of: "=") else { continue }
            let key = line[..<equal]
            let value = line[line.index(after: equal)...]
            switch key {
            case "rx_bytes":
                receivedBytes &+= UInt64(value) ?? 0
            case "tx_bytes":
                sentBytes &+= UInt64(value) ?? 0
            case "last_handshake_time_sec":
                pendingSeconds = Int64(value) ?? 0
            case "last_handshake_time_nsec":
                let nanoseconds = Int64(value) ?? 0
                if pendingSeconds > 0 {
                    let date = Date(timeIntervalSince1970: TimeInterval(pendingSeconds) + TimeInterval(nanoseconds) / 1e9)
                    if lastHandshake.map({ date > $0 }) ?? true { lastHandshake = date }
                }
                pendingSeconds = 0
            default:
                continue
            }
        }
    }
}
