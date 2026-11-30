import Foundation

struct FilePlaybackRecord: Codable, Sendable {
    let connectionID: UUID
    let ratingKey: String
    var positionMillis: Int
    var durationMillis: Int
    var lastViewedAt: Date?
    var watched: Bool
}

@MainActor
final class FilePlaybackStore {
    static let shared = FilePlaybackStore()

    private let defaults: UserDefaults
    private let key = "enveplex.filePlayback.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func ratingKeys(connectionID: UUID, nodes: [RemoteNode]) -> [String] {
        let associationKey = "enveplex.filePlayback.identities.\(connectionID.uuidString)"
        var associations = defaults.dictionary(forKey: associationKey) as? [String: String] ?? [:]
        var changed = false
        let keys = nodes.map { node in
            let legacyKey = "file-\(connectionID.uuidString)-\(stableHash(node.id))"
            guard let providerID = node.stableProviderID, !providerID.isEmpty else { return legacyKey }
            if let existing = associations[providerID] { return existing }
            // Keep the first observed legacy key so existing progress and downloads stay linked.
            associations[providerID] = legacyKey
            changed = true
            return legacyKey
        }
        if changed { defaults.set(associations, forKey: associationKey) }
        return keys
    }

    func snapshot(connectionID: UUID) -> [String: FilePlaybackRecord] {
        records()
            .filter { $0.connectionID == connectionID }
            .reduce(into: [:]) { $0[$1.ratingKey] = $1 }
    }

    func update(
        connectionID: UUID,
        ratingKey: String,
        positionMillis: Int,
        durationMillis: Int,
        watched: Bool? = nil
    ) {
        var values = records()
        let index = values.firstIndex { $0.connectionID == connectionID && $0.ratingKey == ratingKey }
        var value = index.map { values[$0] } ?? FilePlaybackRecord(
            connectionID: connectionID,
            ratingKey: ratingKey,
            positionMillis: 0,
            durationMillis: 0,
            lastViewedAt: nil,
            watched: false
        )
        value.positionMillis = max(0, positionMillis)
        value.durationMillis = max(0, durationMillis)
        value.lastViewedAt = Date()
        value.watched = watched ?? value.watched
        if let index {
            values[index] = value
        } else {
            values.append(value)
        }
        persist(values)
    }

    func setWatched(connectionID: UUID, ratingKey: String, watched: Bool) {
        let existing = snapshot(connectionID: connectionID)[ratingKey]
        update(
            connectionID: connectionID,
            ratingKey: ratingKey,
            positionMillis: watched ? 0 : existing?.positionMillis ?? 0,
            durationMillis: existing?.durationMillis ?? 0,
            watched: watched
        )
    }

    func removeConnection(_ connectionID: UUID) {
        persist(records().filter { $0.connectionID != connectionID })
        defaults.removeObject(forKey: "enveplex.filePlayback.identities.\(connectionID.uuidString)")
    }

    private func stableHash(_ value: String) -> String {
        let hash = value.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { hash, byte in
            (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }

    private func records() -> [FilePlaybackRecord] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([FilePlaybackRecord].self, from: data)) ?? []
    }

    private func persist(_ records: [FilePlaybackRecord]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: key)
    }
}
