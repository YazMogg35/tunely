import Foundation
import Testing
@testable import TunelyKit

@Suite("Analyse des configurations OpenVPN")
struct OpenVPNConfigInspectorTests {
    private let ca = """
    <ca>
    -----BEGIN CERTIFICATE-----
    MIIBfake
    -----END CERTIFICATE-----
    </ca>
    """

    @Test("Configuration complète avec certificats intégrés")
    func complete() {
        let info = OpenVPNConfigInspector.inspect("""
        client
        dev tun
        proto udp
        remote vpn.example.fr 1194
        remote secours.example.fr 443 tcp
        \(ca)
        <cert>
        -----BEGIN CERTIFICATE-----
        MIIBcert
        -----END CERTIFICATE-----
        </cert>
        <key>
        -----BEGIN PRIVATE KEY-----
        MIIBkey
        -----END PRIVATE KEY-----
        </key>
        <tls-crypt>
        -----BEGIN OpenVPN Static key V1-----
        abcd
        -----END OpenVPN Static key V1-----
        </tls-crypt>
        """)
        #expect(info.isValid)
        #expect(info.warnings.isEmpty)
        #expect(info.inlineBlocks == ["ca", "cert", "key", "tls-crypt"])
        #expect(info.remotes == [
            .init(host: "vpn.example.fr", port: 1194, proto: "udp"),
            .init(host: "secours.example.fr", port: 443, proto: "tcp"),
        ])
        #expect(info.primaryServer == "vpn.example.fr:1194")
        #expect(!info.requiresCredentials)
        #expect(!info.hasEncryptedKey)
    }

    @Test("Identifiant, mot de passe et OTP détectés")
    func credentialsAndChallenge() {
        let info = OpenVPNConfigInspector.inspect("""
        client
        remote vpn.example.fr
        port 443
        auth-user-pass
        static-challenge "Code Authenticator" 1
        \(ca)
        """)
        #expect(info.isValid)
        #expect(info.requiresCredentials)
        #expect(info.hasStaticChallenge)
        #expect(info.challengeText == "Code Authenticator")
        #expect(info.remotes.first?.port == 443)
    }

    @Test("Clé privée chiffrée : phrase de passe nécessaire")
    func encryptedKey() {
        let info = OpenVPNConfigInspector.inspect("""
        client
        remote vpn.example.fr 1194
        \(ca)
        <key>
        -----BEGIN ENCRYPTED PRIVATE KEY-----
        MIIBkey
        -----END ENCRYPTED PRIVATE KEY-----
        </key>
        """)
        #expect(info.hasEncryptedKey)
    }

    @Test("Fichiers externes, TAP et bloc non refermé sont refusés")
    func errors() {
        let external = OpenVPNConfigInspector.inspect("client\nremote a.fr\nca ca.crt\ncert client.crt\n")
        #expect(external.errors.contains { $0.contains("ca ca.crt") })
        #expect(external.errors.contains { $0.contains("cert client.crt") })
        // Pas d'erreur « <ca> manquant » en double quand le CA est un fichier externe.
        #expect(!external.errors.contains { $0.contains("manquant") })

        #expect(!OpenVPNConfigInspector.inspect("client\ndev tap0\nremote a.fr\n\(ca)").isValid)
        #expect(OpenVPNConfigInspector.inspect("client\nremote a.fr\n<ca>\nMIIB").errors.contains { $0.contains("jamais refermé") })
        #expect(OpenVPNConfigInspector.inspect("client\n\(ca)").errors.contains { $0.contains("Aucun serveur") })
    }

    @Test("Scripts et fichier d'identifiants signalés sans bloquer")
    func warnings() {
        let info = OpenVPNConfigInspector.inspect("""
        client
        remote a.fr
        auth-user-pass identifiants.txt
        script-security 2
        up /etc/openvpn/update-resolv-conf
        \(ca)
        """)
        #expect(info.isValid)
        #expect(info.requiresCredentials)
        #expect(info.warnings.count == 3)
    }

    @Test("Le profil stocké se relit à l'identique")
    func roundTrip() throws {
        let profile = OpenVPNProfile(ovpn: "client\nremote a.fr\n", username: "antho", password: "secret",
                                     passphrase: "", otpMethod: .append)
        #expect(try OpenVPNProfile.decode(profile.encoded()) == profile)
        #expect(try profile.encoded() == profile.encoded())
        #expect(profile.requiresOTP)
    }

    @Test("Détection du type OpenVPN sans extension de fichier")
    func kindDetection() {
        #expect(TunnelKind.detect(fileExtension: nil, contents: "client\nremote a.fr\n") == .openVPN)
    }
}
