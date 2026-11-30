import Foundation

struct OfflineProgressIdentity: Codable, Hashable, Sendable {
    let connectionId: UUID
    let serverOrigin: String
    let accountId: String
    let profileId: String
    let installationId: String
}

struct OfflinePlaybackProgress: Codable, Equatable, Sendable {
    let id: UUID
    let identity: OfflineProgressIdentity
    let ratingKey: String
    let positionMillis: Int
    let durationMillis: Int
    let updatedAt: Date

    init(identity: OfflineProgressIdentity, ratingKey: String, positionMillis: Int,
         durationMillis: Int, updatedAt: Date = Date()) {
        id = UUID()
        self.identity = identity
        self.ratingKey = ratingKey
        self.positionMillis = max(0, positionMillis)
        self.durationMillis = max(0, durationMillis)
        self.updatedAt = updatedAt
    }
}

@MainActor
final class OfflineProgressStore {
    static let shared = OfflineProgressStore(url: URL.applicationSupportDirectory
        .appendingPathComponent("offline-video-progress.json"))

    private let url: URL
    private let loadFailed: Bool
    private(set) var entries: [OfflinePlaybackProgress]
    private var isFlushing = false

    init(url: URL) {
        self.url = url
        do {
            entries = try JSONDecoder().decode([OfflinePlaybackProgress].self, from: Data(contentsOf: url))
            loadFailed = false
        } catch {
            entries = []
            loadFailed = FileManager.default.fileExists(atPath: url.path)
        }
    }

    func enqueue(_ event: OfflinePlaybackProgress) throws {
        var next = entries
        if let index = next.firstIndex(where: { $0.identity == event.identity && $0.ratingKey == event.ratingKey }) {
            guard event.updatedAt >= next[index].updatedAt else { return }
            next[index] = event
        } else {
            next.append(event)
        }
        try persist(next)
    }

    func flush(upload: ([OfflinePlaybackProgress]) async throws -> Set<UUID>) async {
        guard !isFlushing else { return }
        isFlushing = true
        defer { isFlushing = false }
        let groups = Dictionary(grouping: entries, by: \.identity)
        for events in groups.values {
            for start in stride(from: 0, to: events.count, by: 100) {
                let batch = Array(events[start..<min(start + 100, events.count)])
                do {
                    let accepted = try await upload(batch).intersection(Set(batch.map(\.id)))
                    guard !accepted.isEmpty else { continue }
                    try persist(entries.filter { !accepted.contains($0.id) })
                } catch {}
            }
        }
    }

    private func persist(_ next: [OfflinePlaybackProgress]) throws {
        guard !loadFailed else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        entries = next
    }
}

@MainActor
enum OfflineProgressSync {
    private static var scheduled: Task<Void, Never>?

    static func schedule() {
        guard scheduled == nil else { return }
        scheduled = Task {
            try? await Task.sleep(for: .seconds(5))
            await flush()
            scheduled = nil
        }
    }

    static func flush() async {
        await OfflineProgressStore.shared.flush { events in
            guard let identity = events.first?.identity,
                  let connection = ConnectionStore.shared.mediaSourceConnections.first(where: { $0.id == identity.connectionId }),
                  let provider = ProviderRegistry.shared.mediaProvider(for: connection)
            else { return [] }
            return try await provider.uploadOfflineProgress(events)
        }
    }
}
