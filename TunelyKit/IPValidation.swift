import Foundation
import Darwin

enum IPValidation {
    static func isIPv4(_ string: String) -> Bool {
        var address = in_addr()
        return inet_pton(AF_INET, string, &address) == 1
    }

    static func isIPv6(_ string: String) -> Bool {
        var address = in6_addr()
        return inet_pton(AF_INET6, string, &address) == 1
    }

    static func isIPAddress(_ string: String) -> Bool {
        isIPv4(string) || isIPv6(string)
    }

    /// Accepte `10.0.0.1`, `10.0.0.0/24`, `fd00::1/64`.
    static func isCIDR(_ string: String) -> Bool {
        let parts = string.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2 else { return false }
        let address = String(parts[0])
        let maxPrefix: Int
        if isIPv4(address) {
            maxPrefix = 32
        } else if isIPv6(address) {
            maxPrefix = 128
        } else {
            return false
        }
        if parts.count == 2 {
            let prefix = parts[1]
            guard !prefix.isEmpty, prefix.allSatisfy(\.isASCII), prefix.allSatisfy(\.isNumber),
                  let value = Int(prefix), (0...maxPrefix).contains(value) else { return false }
        }
        return true
    }

    /// Nom d'hôte DNS simple (lettres, chiffres, tirets, points).
    static func isHostname(_ string: String) -> Bool {
        guard !string.isEmpty, string.count <= 253 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-.")
        guard string.unicodeScalars.allSatisfy(allowed.contains) else { return false }
        return string.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
            !label.isEmpty && label.count <= 63 && !label.hasPrefix("-") && !label.hasSuffix("-")
        }
    }

    /// Accepte `hote:port`, `1.2.3.4:port` et `[ipv6]:port`.
    static func isEndpoint(_ string: String) -> Bool {
        let host: Substring
        let port: Substring
        if string.hasPrefix("[") {
            guard let close = string.firstIndex(of: "]") else { return false }
            host = string[string.index(after: string.startIndex)..<close]
            let rest = string[string.index(after: close)...]
            guard rest.hasPrefix(":") else { return false }
            port = rest.dropFirst()
            guard isIPv6(String(host)) else { return false }
        } else {
            guard let colon = string.lastIndex(of: ":") else { return false }
            host = string[..<colon]
            port = string[string.index(after: colon)...]
            guard !host.contains(":"), isIPv4(String(host)) || isHostname(String(host)) else { return false }
        }
        guard port.allSatisfy(\.isNumber), let value = UInt16(port), value > 0 else { return false }
        return true
    }
}
