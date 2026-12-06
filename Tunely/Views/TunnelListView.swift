import SwiftUI
import UniformTypeIdentifiers
import TunelyKit

extension UTType {
    static let wireGuardConfig = UTType(importedAs: "com.wireguard.config.quick", conformingTo: .text)
    static let openVPNConfig = UTType(importedAs: "net.openvpn.formats.ovpn", conformingTo: .text)
}

struct TunnelListView: View {
    @Environment(TunnelListModel.self) private var model
    @State private var showFileImporter = false
    @State private var showScanner = false
    @State private var showLogs = false
    @State private var showSettings = false
    @State private var otpCode = ""

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Group {
                if model.tunnels.isEmpty {
                    ContentUnavailableView {
                        Label("Aucun tunnel", systemImage: "point.3.connected.trianglepath.dotted")
                    } description: {
                        #if os(macOS)
                        Text("Importez un fichier .conf ou .ovpn, ou collez une configuration.")
                        #else
                        Text("Importez un fichier .conf ou .ovpn, scannez un QR code WireGuard ou collez une configuration.")
                        #endif
                    } actions: {
                        addMenu.buttonStyle(.borderedProminent)
                    }
                } else {
                    List {
                        ForEach(model.tunnels) { tunnel in
                            NavigationLink(value: tunnel.id) {
                                TunnelRow(tunnel: tunnel)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Tunely")
            .navigationDestination(for: UUID.self) { id in
                TunnelDetailView(tunnelID: id)
            }
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button("Journal", systemImage: "doc.text.magnifyingglass") { showLogs = true }
                }
                ToolbarItem(placement: .navigation) {
                    Button("Réglages", systemImage: "gearshape") { showSettings = true }
                }
                ToolbarItem(placement: .primaryAction) {
                    addMenu
                }
            }
            .refreshable { await model.reload() }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.wireGuardConfig, .openVPNConfig, .plainText, .text],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    urls.forEach { model.importFile(at: $0) }
                case .failure(let error):
                    model.alert = AlertItem(title: "Import impossible", message: error.localizedDescription)
                }
            }
            #if os(iOS)
            .sheet(isPresented: $showScanner) {
                QRScannerSheet { payload in
                    showScanner = false
                    model.scannedQRCode(payload)
                }
            }
            #endif
            .sheet(item: $model.draft) { draft in
                ConfigEditorView(title: "Nouveau tunnel", name: draft.name, text: draft.text, showsName: true) { name, text in
                    if TunnelKind.detect(fileExtension: nil, contents: text) == .openVPN {
                        // Texte OpenVPN collé : suite dans l'éditeur OpenVPN, une fois cette feuille fermée.
                        Task {
                            try? await Task.sleep(for: .milliseconds(600))
                            model.openVPNDraft = OpenVPNDraft(name: name, profile: OpenVPNProfile(ovpn: text))
                        }
                        return []
                    }
                    return try await model.saveNewWireGuard(text: text, name: name)
                }
                .sheetFrame(width: 560, height: 600)
            }
            .sheet(item: $model.openVPNDraft) { draft in
                OpenVPNEditorView(draft: draft)
                    .sheetFrame(width: 560, height: 640)
            }
            .sheet(isPresented: $showLogs) {
                LogsView()
                    .sheetFrame(width: 680, height: 520)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
                    .sheetFrame()
            }
            .alert(item: $model.alert) { item in
                Alert(title: Text(item.title), message: Text(item.message))
            }
            .alert(
                "Code à usage unique",
                isPresented: Binding(get: { model.otpRequest != nil }, set: { if !$0 { model.otpRequest = nil } }),
                presenting: model.otpRequest
            ) { request in
                SecureField("Code", text: $otpCode)
                    .numericKeyboard()
                    .textContentType(.oneTimeCode)
                Button("Annuler", role: .cancel) { otpCode = "" }
                Button("Connecter") {
                    let code = otpCode
                    otpCode = ""
                    Task { await model.setActive(request.id, true, otp: code) }
                }
            } message: { request in
                Text(request.prompt ?? "Saisissez le code pour connecter « \(request.name) ».")
            }
        }
    }

    private var addMenu: some View {
        Menu {
            Button("Importer un fichier", systemImage: "folder") { showFileImporter = true }
            #if os(iOS)
            Button("Scanner un QR code", systemImage: "qrcode.viewfinder") { showScanner = true }
            #endif
            Button("Coller une configuration", systemImage: "doc.on.clipboard") {
                model.draft = ConfigDraft(name: model.uniqueName("Tunnel WireGuard"), text: "")
            }
        } label: {
            Label("Ajouter", systemImage: "plus")
        }
    }
}

struct TunnelRow: View {
    @Environment(TunnelListModel.self) private var model
    let tunnel: TunnelItem

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(tunnel.name)
                    .font(.headline)
                Text("\(tunnel.kind.displayName) · \(tunnel.statusTitle)\(tunnel.manager.isOnDemandActive ? " · À la demande" : "")")
                    .font(.subheadline)
                    .foregroundStyle(tunnel.status == .connected ? Color.accentColor : tunnel.isWaitingForOnDemand ? .yellow : .secondary)
            }
            Spacer()
            Toggle(
                "Activer \(tunnel.name)",
                isOn: Binding(
                    get: { tunnel.isSwitchedOn },
                    set: { active in Task { await model.setActive(tunnel.id, active) } }
                )
            )
            .labelsHidden()
            .tint(tunnel.switchTint)
            .disabled(tunnel.status == .disconnecting)
        }
    }
}
