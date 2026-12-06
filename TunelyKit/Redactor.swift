import Foundation

/// Masque tout ce qui ressemble à un secret avant écriture dans le journal.
/// Le journal est conçu pour ne jamais recevoir de secret ; ce filtre est un garde-fou.
public enum Redactor {
    private static let rules: [(NSRegularExpression, String)] = {
        let definitions: [(String, String)] = [
            // Blocs PEM (certificats, clés privées, tls-auth…)
            (#"-----BEGIN [A-Z0-9 ]+-----[\s\S]*?-----END [A-Z0-9 ]+-----"#, "‹bloc PEM masqué›"),
            (#"<(key|tls-auth|tls-crypt|tls-crypt-v2|secret|pkcs12)>[\s\S]*?</\1>"#, "<$1>‹masqué›</$1>"),
            // Clé = valeur sensible
            (#"(?i)\b(private_?key|preshared_?key|password|passphrase|passwd|pass|otp|secret|token)(\s*[=:]\s*)\S+"#, "$1$2‹masqué›"),
            // Clé WireGuard en base64 (32 octets)
            (#"[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]="#, "‹clé masquée›"),
            // Clé en hexadécimal (format UAPI)
            (#"\b[0-9a-fA-F]{64}\b"#, "‹clé masquée›"),
        ]
        return definitions.map { pattern, template in
            // Les motifs sont constants : un échec ici est une erreur de programmation.
            (try! NSRegularExpression(pattern: pattern), template)
        }
    }()

    public static func redact(_ message: String) -> String {
        var result = message
        for (regex, template) in rules {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: template)
        }
        return result
    }
}
