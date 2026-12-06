import NetworkExtension
import Testing
@testable import TunelyKit

@Suite("Options réseau des tunnels")
struct TunnelNetworkOptionsTests {
    @Test("Valeurs par défaut : rien de forcé, actif en veille")
    func defaults() {
        let options = TunnelNetworkOptions(NETunnelProviderProtocol())
        #expect(options == TunnelNetworkOptions())
        #expect(options.summary == "Par défaut")
    }

    @Test("Kill switch avec ou sans réseau local")
    func killSwitch() {
        let proto = NETunnelProviderProtocol()
        TunnelNetworkOptions(forceTunnel: true).apply(to: proto)
        #expect(proto.includeAllNetworks)
        #expect(proto.excludeLocalNetworks)
        #expect(proto.excludeAPNs)
        #expect(TunnelNetworkOptions(proto).summary == "Kill switch, réseau local exclu")

        TunnelNetworkOptions(forceTunnel: true, excludeLocalNetworks: false).apply(to: proto)
        #expect(!proto.excludeLocalNetworks)
        #expect(TunnelNetworkOptions(proto) == TunnelNetworkOptions(forceTunnel: true, excludeLocalNetworks: false))
        #expect(TunnelNetworkOptions(proto).summary == "Kill switch")
    }

    @Test("Coupé en veille")
    func sleep() {
        let proto = NETunnelProviderProtocol()
        let options = TunnelNetworkOptions(keepAliveOnSleep: false)
        options.apply(to: proto)
        #expect(proto.disconnectOnSleep)
        #expect(options.summary == "Coupé en veille")
    }
}
