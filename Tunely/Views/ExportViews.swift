import CoreImage.CIFilterBuiltins
import SwiftUI
import TunelyKit
#if os(iOS)
import UIKit
#else
import AppKit
import UniformTypeIdentifiers
#endif

/// Configuration exportée : le texte complet du tunnel, clés comprises.
struct TunnelExport: Identifiable {
    let id = UUID()
    let name: String
    let kind: TunnelKind
    let text: String

    var fileExtension: String { kind == .wireGuard ? "conf" : "ovpn" }

    /// Nom de fichier sûr (les caractères interdits deviennent des tirets).
    var fileName: String {
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let base = name.components(separatedBy: forbidden).joined(separator: "-")
        return (base.isEmpty ? "tunnel" : base) + "." + fileExtension
    }
}

#if os(iOS)
/// Feuille de partage iOS pour un fichier temporaire, supprimé dès la feuille fermée.
struct ExportFileSheet: UIViewControllerRepresentable {
    let export: TunnelExport
    let onFinish: () -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = directory.appendingPathComponent(export.fileName)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            // Protection maximale tant que le fichier existe : illisible quand l'iPhone est verrouillé.
            try Data(export.text.utf8).write(to: url, options: [.atomic, .completeFileProtection])
        } catch {
            LogStore.shared.log("Export impossible : \(error.localizedDescription)", source: "app")
        }
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { activity, completed, _, _ in
            try? FileManager.default.removeItem(at: directory)
            if completed {
                LogStore.shared.log("« \(export.name) » exporté (\(activity?.rawValue ?? "?")).", source: "app")
            }
            onFinish()
        }
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}
#else
/// Enregistrement d'une configuration via le panneau Enregistrer de macOS.
enum ExportSaver {
    @MainActor
    static func save(_ export: TunnelExport) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = export.fileName
        panel.allowedContentTypes = [UTType(filenameExtension: export.fileExtension) ?? .plainText]
        panel.canCreateDirectories = true
        panel.message = "La configuration contient la clé privée du tunnel : rangez-la en lieu sûr."
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(export.text.utf8).write(to: url, options: .atomic)
            // Lisible par l'utilisateur seul.
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            LogStore.shared.log("« \(export.name) » exporté dans un fichier.", source: "app")
        } catch {
            LogStore.shared.log("Export impossible : \(error.localizedDescription)", source: "app")
        }
    }
}
#endif

/// QR code d'une configuration WireGuard, lisible par l'app WireGuard ou par Tunely sur un autre appareil.
struct QRCodeSheet: View {
    @Environment(\.dismiss) private var dismiss
    let export: TunnelExport

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                if let image = Self.qrImage(export.text) {
                    Image(decorative: image, scale: 1)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(16)
                        .background(.white, in: .rect(cornerRadius: 16))
                        .frame(maxWidth: 360)
                        .accessibilityLabel("QR code de la configuration « \(export.name) »")
                } else {
                    ContentUnavailableView("QR code impossible", systemImage: "qrcode",
                                           description: Text("La configuration est trop longue pour un QR code."))
                }
                Label("Ce QR code contient la clé privée du tunnel. Ne le montrez qu'à l'appareil à configurer, et fermez cet écran ensuite.",
                      systemImage: "exclamationmark.shield")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle(export.name)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        .sheetFrame(width: 460, height: 560)
        .onAppear { LogStore.shared.log("QR code de « \(export.name) » affiché.", source: "app") }
    }

    static func qrImage(_ text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let cgImage = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return cgImage
    }
}
