import Foundation

// Copy imports into app storage so playback does not depend on security-scoped bookmarks.
@MainActor
final class LocalLibraryStore {
    static let shared = LocalLibraryStore()

    struct LocalVideo: Codable, Identifiable, Hashable {
        let id: String           // stable id (filename-derived)
        let fileName: String
        let relativePath: String // relative to the import directory
        var viewOffsetMillis: Int
        var viewCount: Int
    }

    struct ImportResult {
        let added: Int
        let replaced: Int
        let failed: Int

        var changedCount: Int { added + replaced }

        var statusText: String {
            var parts: [String] = []
            if added > 0 { parts.append("Imported \(added) \(Self.fileNoun(added)).") }
            if replaced > 0 { parts.append("Replaced \(replaced) existing \(Self.fileNoun(replaced)).") }
            if failed > 0 { parts.append("Skipped \(failed) \(Self.fileNoun(failed)).") }
            return parts.isEmpty ? "No files imported." : parts.joined(separator: " ")
        }

        private static func fileNoun(_ count: Int) -> String {
            count == 1 ? "file" : "files"
        }
    }

    private let defaultsKey = "enveplex.local.videos.v1"
    private let defaults = UserDefaults.standard

    private init() {}

    var importDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Imported", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    func videos() -> [LocalVideo] {
        guard let data = defaults.data(forKey: defaultsKey) else { return [] }
        return (try? JSONDecoder().decode([LocalVideo].self, from: data)) ?? []
    }

    private func save(_ videos: [LocalVideo]) {
        guard let data = try? JSONEncoder().encode(videos) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    func fileURL(for video: LocalVideo) -> URL {
        importDirectory.appendingPathComponent(video.relativePath)
    }

    /// Copies picked files into the import directory and reports added/replaced files.
    @discardableResult
    func importFiles(_ urls: [URL]) -> ImportResult {
        var current = videos()
        var added = 0
        var replaced = 0
        var failed = 0
        for src in urls {
            let needsScope = src.startAccessingSecurityScopedResource()
            defer { if needsScope { src.stopAccessingSecurityScopedResource() } }

            let name = src.lastPathComponent
            let dest = importDirectory.appendingPathComponent(name)
            let id = "local:" + name
            do {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.copyItem(at: src, to: dest)
                let imported = LocalVideo(
                    id: id,
                    fileName: name,
                    relativePath: name,
                    viewOffsetMillis: 0,
                    viewCount: 0
                )
                if let idx = current.firstIndex(where: { $0.id == id }) {
                    current[idx] = imported
                    replaced += 1
                } else {
                    current.append(imported)
                    added += 1
                }
            } catch {
                failed += 1
            }
        }
        save(current)
        return ImportResult(added: added, replaced: replaced, failed: failed)
    }

    func remove(_ video: LocalVideo) {
        try? FileManager.default.removeItem(at: fileURL(for: video))
        save(videos().filter { $0.id != video.id })
    }

    func update(_ video: LocalVideo) {
        var all = videos()
        if let idx = all.firstIndex(where: { $0.id == video.id }) {
            all[idx] = video
            save(all)
        }
    }

    // Adds the single on-device ServerConnection if it isn't there yet so the
    // Local provider surfaces in merged Home.
    func ensureConnection() {
        if ConnectionStore.shared.connections.contains(where: { $0.type == .local }) { return }
        ConnectionStore.shared.add(
            ServerConnection(name: "On This Device", url: "", type: .local, isConnected: true)
        )
    }
}
