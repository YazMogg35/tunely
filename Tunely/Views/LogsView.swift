import SwiftUI
import TunelyKit

struct LogsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var exportURL: URL?
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text.isEmpty ? "Le journal est vide." : text)
                    .font(.caption.monospaced())
                    .foregroundStyle(text.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .defaultScrollAnchor(.bottom)
            .navigationTitle("Journal")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
                ToolbarItemGroup(placement: .bottomBarOrAutomatic) {
                    Button("Effacer", systemImage: "trash", role: .destructive) { confirmClear = true }
                        .disabled(text.isEmpty)
                    Spacer()
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("Exporter", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .confirmationDialog("Effacer le journal ?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Effacer", role: .destructive) {
                    LogStore.shared.clear()
                    load()
                }
            }
            .task { load() }
        }
    }

    private func load() {
        text = LogStore.shared.readAll()
        exportURL = text.isEmpty ? nil : LogStore.shared.exportFile()
    }
}
