import SwiftUI

/// Édition du texte wg-quick, avec validation par le parseur à l'enregistrement.
struct ConfigEditorView: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let showsName: Bool
    /// Enregistre ; renvoie les avertissements éventuels. Une erreur est affichée sous l'éditeur.
    let onSave: (_ name: String, _ text: String) async throws -> [String]

    @State private var name: String
    @State private var text: String
    @State private var errorMessage: String?
    @State private var warnings: [String] = []
    @State private var saving = false

    init(title: String, name: String, text: String, showsName: Bool,
         onSave: @escaping (_ name: String, _ text: String) async throws -> [String]) {
        self.title = title
        self.showsName = showsName
        self.onSave = onSave
        _name = State(initialValue: name)
        _text = State(initialValue: text)
    }

    var body: some View {
        NavigationStack {
            Form {
                if showsName {
                    Section("Nom") {
                        TextField("Nom du tunnel", text: $name)
                    }
                }
                Section {
                    TextEditor(text: $text)
                        .font(.system(.footnote, design: .monospaced))
                        .frame(minHeight: 320)
                        .autocorrectionDisabled()
                        .plainTextInput()
                } header: {
                    Text("Configuration WireGuard")
                } footer: {
                    Text("Format wg-quick : sections [Interface] et [Peer].")
                }
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(title)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { save() }
                        .disabled(saving || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if !showsName || text.isEmpty {
                    ToolbarItem(placement: .bottomBarOrAutomatic) {
                        Button("Coller", systemImage: "doc.on.clipboard") {
                            if let pasted = Clipboard.string { text = pasted }
                        }
                    }
                }
            }
            .alert("Enregistré avec avertissements", isPresented: .constant(!warnings.isEmpty)) {
                Button("OK") { dismiss() }
            } message: {
                Text(warnings.joined(separator: "\n"))
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private func save() {
        saving = true
        errorMessage = nil
        Task {
            defer { saving = false }
            do {
                let result = try await onSave(name, text)
                if result.isEmpty { dismiss() } else { warnings = result }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
