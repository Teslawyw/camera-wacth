import Foundation

public final class AppStore {
    public let directoryURL: URL
    public let stateURL: URL
    public let evidenceDirectoryURL: URL
    public let exportDirectoryURL: URL

    public init(directoryURL: URL? = nil) {
        let fileManager = FileManager.default
        let base: URL
        if let directoryURL {
            base = directoryURL
        } else {
            let applicationSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            base = applicationSupport.appendingPathComponent("CameraWacth", isDirectory: true)
        }
        self.directoryURL = base
        self.stateURL = base.appendingPathComponent("state.json")
        self.evidenceDirectoryURL = base.appendingPathComponent("Evidence", isDirectory: true)
        self.exportDirectoryURL = base.appendingPathComponent("Exports", isDirectory: true)
    }

    public func load() -> AppState? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        do {
            let decoder = JSONDecoder()
            let state = try decoder.decode(AppState.self, from: data)
            guard state.schemaVersion == 1 else { return nil }
            return state
        } catch {
            // Keep a copy of an unreadable state for diagnosis, then let the
            // caller decide whether to start from a fresh seeded state.
            let stamp = Int(Date().timeIntervalSince1970)
            let quarantine = directoryURL.appendingPathComponent("state.unreadable-\(stamp).json")
            try? FileManager.default.copyItem(at: stateURL, to: quarantine)
            return nil
        }
    }

    public func save(_ state: AppState) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(state)
        try data.write(to: stateURL, options: .atomic)
    }

    @discardableResult
    public func saveEvidencePNG(_ data: Data, reportID: UUID, maxCount: Int = 50) -> String? {
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: evidenceDirectoryURL, withIntermediateDirectories: true)
            let filename = "evidence-\(reportID.uuidString).png"
            try data.write(to: evidenceDirectoryURL.appendingPathComponent(filename), options: .atomic)
            pruneEvidence(keeping: maxCount)
            return filename
        } catch {
            return nil
        }
    }

    public func evidenceURL(for filename: String?) -> URL? {
        guard let filename, !filename.isEmpty else { return nil }
        guard filename == URL(fileURLWithPath: filename).lastPathComponent,
              !filename.contains(".."), !filename.contains("/")
        else { return nil }
        return evidenceDirectoryURL.appendingPathComponent(filename)
    }

    public func evidenceExists(_ filename: String?) -> Bool {
        guard let url = evidenceURL(for: filename) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    public func pruneEvidence(keeping maxCount: Int) {
        guard maxCount >= 0 else { return }
        let fileManager = FileManager.default
        guard let files = try? fileManager.contentsOfDirectory(
            at: evidenceDirectoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        let pngs = files.filter { $0.pathExtension.lowercased() == "png" }
        guard pngs.count > maxCount else { return }
        let sorted = pngs.sorted { lhs, rhs in
            let l = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let r = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return l < r
        }
        for url in sorted.prefix(pngs.count - maxCount) {
            try? fileManager.removeItem(at: url)
        }
    }
}
