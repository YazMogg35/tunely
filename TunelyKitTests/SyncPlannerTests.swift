import Foundation
import Testing
@testable import TunelyKit

@Suite("Planificateur de synchronisation iCloud")
struct SyncPlannerTests {
    private let id = UUID()
    private let earlier = Date(timeIntervalSince1970: 1_000)
    private let later = Date(timeIntervalSince1970: 2_000)

    private func local(name: String = "Maison", config: String = "A", modifiedAt: Date? = nil, synced: Bool) -> LocalTunnelState {
        LocalTunnelState(id: id, name: name, kind: .wireGuard, configuration: config,
                         modifiedAt: modifiedAt ?? earlier, isSynced: synced)
    }

    private func remote(name: String = "Maison", config: String = "A", modifiedAt: Date? = nil) -> SyncedTunnel {
        SyncedTunnel(id: id, name: name, kind: .wireGuard, configuration: config, modifiedAt: modifiedAt ?? earlier)
    }

    @Test("Nouveau tunnel local : envoyé dans iCloud")
    func uploadsNewLocal() {
        let tunnel = local(synced: false)
        #expect(SyncPlanner.plan(local: [tunnel], remote: []) == [.upload(tunnel.asSynced)])
    }

    @Test("Tunnel synchronisé absent d'iCloud : supprimé ailleurs, donc supprimé ici")
    func deletesWhenRemovedElsewhere() {
        #expect(SyncPlanner.plan(local: [local(synced: true)], remote: []) == [.deleteLocal(id)])
    }

    @Test("Tunnel venu d'un autre appareil : créé localement")
    func createsFromRemote() {
        let copy = remote()
        #expect(SyncPlanner.plan(local: [], remote: [copy]) == [.createLocal(copy)])
    }

    @Test("Contenu identique : rien à faire, ou simple marquage")
    func identicalContent() {
        #expect(SyncPlanner.plan(local: [local(synced: true)], remote: [remote()]).isEmpty)
        #expect(SyncPlanner.plan(local: [local(synced: false)], remote: [remote()]) == [.markSynced(id)])
    }

    @Test("Conflit : la version la plus récente l'emporte")
    func newestWins() {
        let newerRemote = remote(name: "Maison (iPad)", modifiedAt: later)
        #expect(SyncPlanner.plan(local: [local(synced: true)], remote: [newerRemote]) == [.updateLocal(newerRemote)])

        let newerLocal = local(config: "B", modifiedAt: later, synced: true)
        #expect(SyncPlanner.plan(local: [newerLocal], remote: [remote()]) == [.upload(newerLocal.asSynced)])
    }

    @Test("Les tunnels des deux côtés sont traités ensemble")
    func mixed() {
        let other = SyncedTunnel(id: UUID(), name: "Bureau", kind: .wireGuard, configuration: "C", modifiedAt: earlier)
        let actions = SyncPlanner.plan(local: [local(synced: true)], remote: [remote(), other])
        #expect(actions == [.createLocal(other)])
    }
}
