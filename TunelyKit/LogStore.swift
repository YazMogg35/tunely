import Foundation

/// Journal local partagé (App Group) entre l'app et les extensions.
/// Chaque ligne passe par `Redactor`. Rien n'est envoyé hors de l'appareil.
public final class LogStore: @unchecked Sendable {
    public static let shared = LogStore()

    private let queue = DispatchQueue(label: "fr.antho88.tunely.log")
    private let maxSize = 512 * 1024
    private let directory: URL?

    private var currentURL: URL? { directory?.appendingPathComponent("tunely.log") }
    private var previousURL: URL? { directory?.appendingPathComponent("tunely.1.log") }

    /// Dans `Library/Logs` de l'App Group : lisible aussi depuis Xcode/devicectl pour le diagnostic.
    init(directory: URL? = TunelyConstants.sharedContainerURL?.appendingPathComponent("Library/Logs", isDirectory: true)) {
        self.directory = directory
        guard let directory else { return }
        let manager = FileManager.default
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
        // Ancien emplacement (dossier Logs à la racine) : le journal existant est déplacé une fois.
        let legacy = directory.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Logs", isDirectory: true)
        for name in ["tunely.1.log", "tunely.log"] {
            let source = legacy.appendingPathComponent(name)
            let target = directory.appendingPathComponent(name)
            if manager.fileExists(atPath: source.path), !manager.fileExists(atPath: target.path) {
                try? manager.moveItem(at: source, to: target)
            }
        }
        try? manager.removeItem(at: legacy)
    }

    public func log(_ message: String, source: String) {
        let timestamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true))
        let line = "\(timestamp) [\(source)] \(Redactor.redact(message))\n"
        queue.async { [self] in append(line) }
    }

    /// Contenu complet (ancien fichier puis fichier courant).
    public func readAll() -> String {
        queue.sync {
            [previousURL, currentURL]
                .compactMap { $0 }
                .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
                .joined()
        }
    }

    /// Copie le journal dans un fichier temporaire, prêt à être partagé.
    public func exportFile() -> URL? {
        let content = readAll()
        let stamp = Date().formatted(.iso8601.year().month().day().dateSeparator(.dash))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Tunely-journal-\(stamp).txt")
        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    public func clear() {
        queue.sync {
            for url in [currentURL, previousURL].compactMap({ $0 }) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    private func append(_ line: String) {
        guard let url = currentURL else { return }
        // O_APPEND : écritures atomiques même si l'app et l'extension écrivent en même temps.
        let descriptor = open(url.path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
        guard descriptor >= 0 else { return }
        defer { close(descriptor) }
        let data = Array(line.utf8)
        _ = data.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
        rotateIfNeeded(url)
    }

    private func rotateIfNeeded(_ url: URL) {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int,
              size > maxSize, let previousURL else { return }
        try? FileManager.default.removeItem(at: previousURL)
        try? FileManager.default.moveItem(at: url, to: previousURL)
    }
}
