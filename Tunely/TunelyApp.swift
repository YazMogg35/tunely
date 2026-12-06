import SwiftUI
import TunelyKit

@main
struct TunelyApp: App {
    @State private var model = TunnelListModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        LogStore.shared.log("Tunely \(version) (\(build)) lancé.", source: "app")
    }

    var body: some Scene {
        #if os(macOS)
        // Fenêtre de gestion, ouverte au lancement et depuis le menu de la barre des menus.
        Window("Tunely", id: MacWindow.main) {
            mainContent
                .formStyle(.grouped)
                .toggleStyle(.switch)
                .frame(minWidth: 560, idealWidth: 600, minHeight: 520, idealHeight: 680)
                .modifier(DockIconWhileVisible())
        }
        .defaultSize(width: 600, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        // Connexion rapide depuis la barre des menus, que la fenêtre soit ouverte ou non.
        MenuBarExtra {
            MenuBarContent()
                .environment(model)
        } label: {
            MenuBarIcon()
                .environment(model)
                .task { await model.reload() }
        }
        #else
        WindowGroup {
            mainContent
        }
        #endif
    }

    private var mainContent: some View {
        TunnelListView()
            .environment(model)
            .task { await model.reload() }
            // Fichier ouvert depuis Fichiers, Mail, AirDrop, la feuille de partage ou le Finder.
            .onOpenURL { url in
                #if os(macOS)
                // Sur Mac, le fichier ouvert est celui de l'utilisateur : surtout ne pas le supprimer.
                model.importFile(at: url)
                #else
                model.importFile(at: url, isInboxCopy: true)
                #endif
            }
            // Récupère les tunnels ajoutés, modifiés ou supprimés sur les autres appareils.
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { Task { await model.syncICloud() } }
            }
    }
}
