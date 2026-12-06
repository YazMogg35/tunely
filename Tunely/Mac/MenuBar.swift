#if os(macOS)
import AppKit
import ServiceManagement
import SwiftUI
import TunelyKit
import UniformTypeIdentifiers

enum MacWindow {
    static let main = "main"
}

/// Icône de la barre des menus : le tunnel du logo Tunely, éclairé quand un tunnel est connecté,
/// à demi pendant la connexion. Images « template » : macOS les teinte comme les autres icônes.
struct MenuBarIcon: View {
    @Environment(TunnelListModel.self) private var model

    var body: some View {
        let tunnels = model.tunnels
        if tunnels.contains(where: { $0.status == .connected }) {
            Image("MenuBarOn")
                .accessibilityLabel("Tunely : connecté")
        } else if tunnels.contains(where: { $0.status.isOnOrTransitioning }) {
            Image("MenuBarConnecting")
                .accessibilityLabel("Tunely : connexion en cours")
        } else {
            Image("MenuBarOff")
                .accessibilityLabel("Tunely : inactif")
        }
    }
}

/// Menu de la barre des menus : état, un interrupteur par tunnel, accès à la fenêtre.
struct MenuBarContent: View {
    @Environment(TunnelListModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(statusLine)

        Divider()

        if model.tunnels.isEmpty {
            Text("Aucun tunnel")
        } else {
            ForEach(model.tunnels) { tunnel in
                Toggle(isOn: Binding(
                    get: { tunnel.isSwitchedOn },
                    set: { active in toggle(tunnel.id, active) }
                )) {
                    Text(title(of: tunnel))
                }
                .disabled(tunnel.status == .disconnecting)
            }
        }

        Divider()

        Button("Gérer les tunnels…") { showMainWindow() }
            .keyboardShortcut(",")
        Button("Importer des tunnels depuis un fichier…") { importFiles() }

        Divider()

        Button("Quitter Tunely") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private var statusLine: String {
        if let tunnel = model.tunnels.first(where: { $0.status == .connected }) {
            return "Connecté : \(tunnel.name)"
        }
        if let tunnel = model.tunnels.first(where: { $0.status.isOnOrTransitioning }) {
            return "\(tunnel.status.localizedTitle) : \(tunnel.name)"
        }
        if model.tunnels.contains(where: \.isWaitingForOnDemand) {
            return "En attente d'un réseau"
        }
        return "Inactif"
    }

    private func title(of tunnel: TunnelItem) -> String {
        switch tunnel.status {
        case .connected: tunnel.isWaitingForOnDemand ? tunnel.name : "\(tunnel.name) — connecté"
        case .connecting, .reasserting: "\(tunnel.name) — connexion…"
        case .disconnecting: "\(tunnel.name) — déconnexion…"
        default: tunnel.isWaitingForOnDemand ? "\(tunnel.name) — en attente d'un réseau" : tunnel.name
        }
    }

    private func toggle(_ id: UUID, _ active: Bool) {
        Task {
            await model.setActive(id, active)
            // Code à usage unique à saisir ou erreur à lire : la fenêtre les affiche.
            if model.otpRequest != nil || model.alert != nil { showMainWindow() }
        }
    }

    private func showMainWindow() {
        openWindow(id: MacWindow.main)
        NSApp.activate()
    }

    private func importFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.wireGuardConfig, .openVPNConfig, .plainText, .text]
        panel.message = "Choisissez des fichiers .conf (WireGuard) ou .ovpn (OpenVPN)."
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        // La fenêtre affiche l'éditeur OpenVPN (identifiants) et les éventuelles erreurs.
        showMainWindow()
        panel.urls.forEach { model.importFile(at: $0) }
    }
}

/// L'icône du Dock n'apparaît que lorsque la fenêtre est ouverte, comme l'app WireGuard :
/// fenêtre fermée, Tunely reste disponible dans la barre des menus.
struct DockIconWhileVisible: ViewModifier {
    func body(content: Content) -> some View {
        content
            .onAppear { NSApp.setActivationPolicy(.regular) }
            .onDisappear { NSApp.setActivationPolicy(.accessory) }
    }
}

/// Ouverture de Tunely à l'ouverture de session (élément de connexion macOS).
enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func set(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
#endif
