import Foundation
import Testing
@testable import TunelyKit

// Clés de test générées aléatoirement : elles ne correspondent à aucun serveur.
private let privateKey = "arzFiVrs3sNVnUdL1cr8M0DjC8BY4iX9cB4oM/YaKKo="
private let peerKey1 = "pXX/crasEdaLc5XHO0seW+/3ALMM30GTnubODcJ1YIQ="
private let peerKey2 = "x499BnAIMdS14K07/6ztqK36lbKK4vTH93PdDB2JCGo="

@Suite("Parseur WireGuard")
struct WireGuardConfigParserTests {

    @Test("Configuration complète avec deux pairs")
    func fullConfiguration() throws {
        let text = """
        [Interface]
        PrivateKey = \(privateKey)
        Address = 10.0.0.2/32, fd00::2/128
        DNS = 1.1.1.1, 2606:4700:4700::1111, corp.example
        ListenPort = 51820
        MTU = 1420

        [Peer]
        PublicKey = \(peerKey1)
        PresharedKey = \(peerKey2)
        AllowedIPs = 0.0.0.0/0, ::/0
        Endpoint = vpn.example.com:51820
        PersistentKeepalive = 25

        [Peer]
        PublicKey = \(peerKey2)
        AllowedIPs = 192.168.1.0/24
        Endpoint = [2001:db8::1]:443
        """
        let result = try WireGuardConfigParser.parse(text)
        let config = result.configuration
        #expect(result.warnings.isEmpty)
        #expect(config.interface.privateKey == privateKey)
        #expect(config.interface.addresses == ["10.0.0.2/32", "fd00::2/128"])
        #expect(config.interface.dnsServers == ["1.1.1.1", "2606:4700:4700::1111"])
        #expect(config.interface.dnsSearchDomains == ["corp.example"])
        #expect(config.interface.listenPort == 51820)
        #expect(config.interface.mtu == 1420)
        #expect(config.peers.count == 2)
        #expect(config.peers[0].presharedKey == peerKey2)
        #expect(config.peers[0].allowedIPs == ["0.0.0.0/0", "::/0"])
        #expect(config.peers[0].endpoint == "vpn.example.com:51820")
        #expect(config.peers[0].persistentKeepalive == 25)
        #expect(config.peers[1].endpoint == "[2001:db8::1]:443")
        #expect(config.peers[1].presharedKey == nil)
        #expect(config.primaryEndpoint == "vpn.example.com:51820")
    }

    @Test("Casse, commentaires, espaces et fins de ligne Windows")
    func lenientSyntax() throws {
        let text = "# Exporté par un fournisseur\r\n[interface]\r\n  privatekey=\(privateKey)   # clé\r\naddress = 10.0.0.2/32\r\n\r\n[PEER]\r\npublickey =\(peerKey1)\r\nallowedips= 0.0.0.0/0\r\n"
        let config = try WireGuardConfigParser.parse(text).configuration
        #expect(config.interface.addresses == ["10.0.0.2/32"])
        #expect(config.peers.first?.publicKey == peerKey1)
    }

    @Test("Address, DNS et AllowedIPs peuvent être répétés")
    func repeatedMultiValueKeys() throws {
        let text = """
        [Interface]
        PrivateKey = \(privateKey)
        Address = 10.0.0.2/32
        Address = fd00::2/128
        DNS = 9.9.9.9
        DNS = example.org
        [Peer]
        PublicKey = \(peerKey1)
        AllowedIPs = 10.0.0.0/8
        AllowedIPs = 172.16.0.0/12
        """
        let config = try WireGuardConfigParser.parse(text).configuration
        #expect(config.interface.addresses == ["10.0.0.2/32", "fd00::2/128"])
        #expect(config.interface.dnsServers == ["9.9.9.9"])
        #expect(config.interface.dnsSearchDomains == ["example.org"])
        #expect(config.peers[0].allowedIPs == ["10.0.0.0/8", "172.16.0.0/12"])
    }

    @Test("Interface sans pair acceptée")
    func noPeers() throws {
        let config = try WireGuardConfigParser.parse("[Interface]\nPrivateKey = \(privateKey)").configuration
        #expect(config.peers.isEmpty)
        #expect(config.primaryEndpoint == nil)
    }

    @Test("Directives wg-quick ignorées avec avertissement")
    func ignoredDirectives() throws {
        let text = """
        [Interface]
        PrivateKey = \(privateKey)
        PostUp = iptables -A FORWARD -i wg0 -j ACCEPT
        Table = off
        SaveConfig = true
        [Peer]
        PublicKey = \(peerKey1)
        """
        let result = try WireGuardConfigParser.parse(text)
        #expect(result.warnings.count == 3)
        #expect(result.warnings[0].contains("PostUp"))
    }

    @Test("PersistentKeepalive off ou 0 signifie désactivé")
    func keepaliveOff() throws {
        for value in ["off", "0"] {
            let text = "[Interface]\nPrivateKey = \(privateKey)\n[Peer]\nPublicKey = \(peerKey1)\nPersistentKeepalive = \(value)"
            #expect(try WireGuardConfigParser.parse(text).configuration.peers[0].persistentKeepalive == nil)
        }
    }

    // MARK: - Erreurs

    @Test("Erreurs de structure", arguments: [
        ("", WireGuardParseError.empty),
        ("# rien\n\n", .empty),
        ("[Peer]\nPublicKey = \(peerKey1)", .missingInterface),
        ("[Interface]\nAddress = 10.0.0.1/32", .missingPrivateKey),
        ("PrivateKey = \(privateKey)", .keyOutsideSection("PrivateKey", line: 1)),
        ("[Interface]\nPrivateKey = \(privateKey)\n[Foo]", .unknownSection("Foo", line: 3)),
        ("[Interface]\nPrivateKey = \(privateKey)\n[Interface]", .multipleInterfaces(line: 3)),
        ("[Interface]\nPrivateKey = \(privateKey)\nCouleur = bleu", .unknownKey("Couleur", line: 3)),
        ("[Interface]\nPrivateKey = \(privateKey)\nceci n'est pas une directive", .invalidLine(line: 3)),
        ("[Interface\nPrivateKey = \(privateKey)", .invalidLine(line: 1)),
        ("[Interface]\nPrivateKey = \(privateKey)\nMTU = 1280\nMTU = 1420", .duplicateKey("MTU", line: 4)),
        ("[Interface]\nPrivateKey = \(privateKey)\n[Peer]\nAllowedIPs = 0.0.0.0/0", .missingPublicKey(peer: 1)),
        ("[Interface]\nPrivateKey = \(privateKey)\n[Peer]\nPublicKey = \(peerKey1)\n[Peer]\nPublicKey = \(peerKey1)", .duplicatePeer(peer: 2)),
    ] as [(String, WireGuardParseError)])
    func structuralErrors(text: String, expected: WireGuardParseError) {
        #expect(throws: expected) { try WireGuardConfigParser.parse(text) }
    }

    @Test("Valeurs invalides", arguments: [
        ("PrivateKey", "pas-une-cle"),
        ("PrivateKey", "AAAA"),
        ("Address", "10.0.0.256/32"),
        ("Address", "10.0.0.1/33"),
        ("Address", "fd00::1/129"),
        ("Address", "10.0.0.1/"),
        ("DNS", "1.1.1.1 ; rm -rf"),
        ("ListenPort", "70000"),
        ("MTU", "100"),
    ])
    func invalidInterfaceValues(key: String, value: String) {
        let base = key == "PrivateKey" ? "" : "PrivateKey = \(privateKey)\n"
        let text = "[Interface]\n\(base)\(key) = \(value)"
        let line = key == "PrivateKey" ? 2 : 3
        #expect(throws: WireGuardParseError.invalidValue(key: key, line: line)) {
            try WireGuardConfigParser.parse(text)
        }
    }

    @Test("Endpoints invalides", arguments: [
        "vpn.example.com",
        "vpn.example.com:0",
        "vpn.example.com:70000",
        "2001:db8::1:51820",
        "[2001:db8::1]51820",
        "[pas-ipv6]:51820",
        "-mauvais.example:51820",
        ":51820",
    ])
    func invalidEndpoints(endpoint: String) {
        let text = "[Interface]\nPrivateKey = \(privateKey)\n[Peer]\nPublicKey = \(peerKey1)\nEndpoint = \(endpoint)"
        #expect(throws: WireGuardParseError.invalidValue(key: "Endpoint", line: 5)) {
            try WireGuardConfigParser.parse(text)
        }
    }

    @Test("Endpoints valides", arguments: ["1.2.3.4:51820", "vpn.example.com:443", "[::1]:1", "localhost:65535"])
    func validEndpoints(endpoint: String) throws {
        let text = "[Interface]\nPrivateKey = \(privateKey)\n[Peer]\nPublicKey = \(peerKey1)\nEndpoint = \(endpoint)"
        #expect(try WireGuardConfigParser.parse(text).configuration.peers[0].endpoint == endpoint)
    }

    @Test("Les messages d'erreur sont en français et ne contiennent pas la clé")
    func errorMessagesDoNotLeakSecrets() {
        let text = "[Interface]\nPrivateKey = \(privateKey)\nPrivateKey = \(privateKey)"
        do {
            _ = try WireGuardConfigParser.parse(text)
            Issue.record("Une erreur était attendue")
        } catch {
            let message = error.localizedDescription
            #expect(message.contains("Ligne 3"))
            #expect(!message.contains(privateKey))
        }
    }

    // MARK: - Sérialisation

    @Test("Aller-retour parse → wgQuickConfig → parse")
    func roundTrip() throws {
        var interface = WireGuardConfiguration.Interface(privateKey: privateKey)
        interface.addresses = ["10.0.0.2/32", "fd00::2/128"]
        interface.dnsServers = ["1.1.1.1"]
        interface.dnsSearchDomains = ["corp.example"]
        interface.listenPort = 51000
        interface.mtu = 1380
        var peer = WireGuardConfiguration.Peer(publicKey: peerKey1)
        peer.presharedKey = peerKey2
        peer.allowedIPs = ["0.0.0.0/0", "::/0"]
        peer.endpoint = "[2001:db8::1]:51820"
        peer.persistentKeepalive = 15
        let original = WireGuardConfiguration(interface: interface, peers: [peer])

        let reparsed = try WireGuardConfigParser.parse(original.wgQuickConfig()).configuration
        #expect(reparsed == original)
    }

    @Test("Clé publique dérivée (vecteur RFC 7748)")
    func publicKeyDerivation() {
        let rfcPrivate = "dwdtCnMYpX08FsFyUbJmRd9ML4frwJkqsXf7pR25LCo="
        let rfcPublic = "hSDwCYkwp1R0i33ctD73Wg2/Og0mOBr066SpjqqbTmo="
        let config = WireGuardConfiguration(interface: .init(privateKey: rfcPrivate), peers: [])
        #expect(config.interfacePublicKey == rfcPublic)
    }
}

@Suite("Statistiques WireGuard (UAPI)")
struct TunnelRuntimeStatsTests {
    @Test("Somme des compteurs et handshake le plus récent")
    func parsesUAPI() {
        let uapi = """
        private_key=db28ee1d7c9cce61c773a9926ac8e8e388dad00b240e3ab668c75be0dcac4ef6
        listen_port=51820
        public_key=db28ee1d7c9cce61c773a9926ac8e8e388dad00b240e3ab668c75be0dcac4ef7
        endpoint=1.2.3.4:51820
        last_handshake_time_sec=1700000000
        last_handshake_time_nsec=500000000
        tx_bytes=1000
        rx_bytes=2000
        public_key=db28ee1d7c9cce61c773a9926ac8e8e388dad00b240e3ab668c75be0dcac4ef8
        last_handshake_time_sec=0
        last_handshake_time_nsec=0
        tx_bytes=5
        rx_bytes=7
        errno=0
        """
        let stats = TunnelRuntimeStats(wireGuardUAPI: uapi)
        #expect(stats.sentBytes == 1005)
        #expect(stats.receivedBytes == 2007)
        #expect(stats.lastHandshake == Date(timeIntervalSince1970: 1_700_000_000.5))
    }

    @Test("Aucun handshake")
    func noHandshake() {
        let stats = TunnelRuntimeStats(wireGuardUAPI: "last_handshake_time_sec=0\nlast_handshake_time_nsec=0\n")
        #expect(stats.lastHandshake == nil)
    }
}

@Suite("Masquage des secrets")
struct RedactorTests {
    @Test("Clés WireGuard base64 et hexadécimales")
    func masksKeys() {
        let message = "clé \(privateKey) et private_key=db28ee1d7c9cce61c773a9926ac8e8e388dad00b240e3ab668c75be0dcac4ef6"
        let redacted = Redactor.redact(message)
        #expect(!redacted.contains(privateKey))
        #expect(!redacted.contains("db28ee1d"))
    }

    @Test("Mots de passe, passphrase, OTP")
    func masksCredentials() {
        let redacted = Redactor.redact("password=hunter2 passphrase: secretphrase otp=123456")
        #expect(!redacted.contains("hunter2"))
        #expect(!redacted.contains("secretphrase"))
        #expect(!redacted.contains("123456"))
    }

    @Test("Blocs PEM et blocs OpenVPN intégrés")
    func masksPEM() {
        let message = """
        <key>
        -----BEGIN PRIVATE KEY-----
        MIIEvQIBADANBgkqhkiG9w0BAQEFAASC
        -----END PRIVATE KEY-----
        </key>
        """
        let redacted = Redactor.redact(message)
        #expect(!redacted.contains("MIIEvQ"))
    }

    @Test("Le texte ordinaire est conservé")
    func keepsPlainText() {
        let message = "Tunnel démarré vers vpn.example.com:51820"
        #expect(Redactor.redact(message) == message)
    }
}

@Suite("Détection du type de configuration")
struct TunnelKindTests {
    @Test func detectsByExtension() {
        #expect(TunnelKind.detect(fileExtension: "conf", contents: "") == .wireGuard)
        #expect(TunnelKind.detect(fileExtension: "OVPN", contents: "") == .openVPN)
    }

    @Test func detectsByContent() {
        #expect(TunnelKind.detect(fileExtension: nil, contents: "[Interface]\nPrivateKey = x") == .wireGuard)
        #expect(TunnelKind.detect(fileExtension: "txt", contents: "client\nremote vpn.example.com 1194") == .openVPN)
        #expect(TunnelKind.detect(fileExtension: nil, contents: "bonjour") == nil)
    }
}

@Suite("Clés WireGuard")
struct WireGuardKeyTests {
    @Test("Une nouvelle clé privée est valide, unique et donne une clé publique")
    func generate() throws {
        let first = WireGuardConfiguration.generatePrivateKey()
        let second = WireGuardConfiguration.generatePrivateKey()
        #expect(WireGuardConfiguration.isValidKey(first))
        #expect(first != second)

        let config = WireGuardConfiguration(interface: .init(privateKey: first), peers: [])
        let publicKey = try #require(config.interfacePublicKey)
        #expect(WireGuardConfiguration.isValidKey(publicKey))
    }

    @Test("Nouvelle paire : seule la clé de l'interface change, la configuration reste valide")
    func newKeyPair() throws {
        var config = WireGuardConfiguration(interface: .init(privateKey: WireGuardConfiguration.generatePrivateKey()), peers: [.init(publicKey: WireGuardConfiguration.generatePrivateKey())])
        config.interface.addresses = ["10.0.0.2/32"]
        config.peers[0].endpoint = "vpn.example.fr:51820"
        let renewed = config.withNewKeyPair()

        #expect(renewed.interface.privateKey != config.interface.privateKey)
        #expect(renewed.interfacePublicKey != config.interfacePublicKey)
        #expect(renewed.interface.addresses == config.interface.addresses)
        #expect(renewed.peers == config.peers)
        #expect(try WireGuardConfigParser.parse(renewed.wgQuickConfig()).configuration == renewed)
    }
}
