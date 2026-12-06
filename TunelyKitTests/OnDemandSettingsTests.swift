import Foundation
import Testing
@testable import TunelyKit

@Suite("Règles d'activation à la demande")
struct OnDemandSettingsTests {
    @Test("Tous les réseaux : une seule règle de connexion")
    func allNetworks() {
        // Les réseaux cochés n'ont pas d'effet avec cette politique.
        let settings = OnDemandSettings(policy: .allNetworks, cellular: true, ssids: ["Maison"])
        #expect(settings.rules == [OnDemandRule(action: .connect, interface: .any)])
        #expect(settings.isValid)
    }

    @Test("Seulement sur : connexion sur les réseaux choisis, déconnexion ailleurs")
    func including() {
        let settings = OnDemandSettings(policy: .including, cellular: true, ssids: ["Café", "Gare"])
        #expect(settings.rules == [
            OnDemandRule(action: .connect, interface: .cellular),
            OnDemandRule(action: .connect, interface: .wiFi, ssids: ["Café", "Gare"]),
            OnDemandRule(action: .disconnect, interface: .any),
        ])
        #expect(settings.summary == "Seulement sur : cellulaire, Café, Gare")
    }

    @Test("Partout sauf : déconnexion sur les réseaux choisis, connexion ailleurs")
    func excluding() {
        let settings = OnDemandSettings(policy: .excluding, ssids: ["Appart"])
        #expect(settings.rules == [
            OnDemandRule(action: .disconnect, interface: .wiFi, ssids: ["Appart"]),
            OnDemandRule(action: .connect, interface: .any),
        ])
    }

    @Test("Tout Wi-Fi remplace la liste des SSID")
    func anyWiFi() {
        let settings = OnDemandSettings(policy: .excluding, anyWiFi: true, ssids: ["Appart"])
        #expect(settings.rules.first == OnDemandRule(action: .disconnect, interface: .wiFi))
        #expect(settings.summary == "Sauf sur : tout Wi-Fi")
    }

    @Test("SSID vides et doublons ignorés ; politique sans réseau invalide")
    func validation() {
        let settings = OnDemandSettings(policy: .including, ssids: [" Maison ", "", "Maison"])
        #expect(settings.cleanedSSIDs == ["Maison"])
        #expect(!OnDemandSettings(policy: .excluding, ssids: ["  "]).isValid)
    }

    @Test("Encodage stable")
    func roundTrip() {
        let settings = OnDemandSettings(policy: .including, cellular: true, ssids: ["A"])
        #expect(OnDemandSettings.decode(settings.encoded()) == settings)
        #expect(OnDemandSettings.decode(nil) == nil)
    }

    @Test("Décision sur le réseau actuel")
    func decision() {
        let excluding = OnDemandSettings(policy: .excluding, ssids: ["Appart"])
        #expect(excluding.action(on: .wiFi, ssid: "Appart") == .disconnect)
        #expect(excluding.action(on: .wiFi, ssid: "Café") == .connect)
        #expect(excluding.action(on: .cellular, ssid: nil) == .connect)
        // SSID inconnu : la règle par SSID ne s'applique pas.
        #expect(excluding.action(on: .wiFi, ssid: nil) == .connect)

        let including = OnDemandSettings(policy: .including, cellular: true)
        #expect(including.action(on: .cellular, ssid: nil) == .connect)
        #expect(including.action(on: .wiFi, ssid: "Appart") == .disconnect)
    }
}
