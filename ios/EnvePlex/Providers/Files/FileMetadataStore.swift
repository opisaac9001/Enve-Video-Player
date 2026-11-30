import Foundation

struct FileMetadataRecord: Codable, Sendable {
    let connectionID: UUID
    let ratingKey: String
    let match: MediaMetadataMatch
}

@MainActor
final class FileMetadataStore {
    static let shared = FileMetadataStore()

    private let defaults = UserDefaults.standard
    private let key = "enveplex.fileMetadata.v1"

    private init() {}

    func snapshot(connectionID: UUID) -> [String: FileMetadataRecord] {
        records()
            .filter { $0.connectionID == connectionID }
            .reduce(into: [:]) { $0[$1.ratingKey] = $1 }
    }

    func save(connectionID: UUID, ratingKey: String, match: MediaMetadataMatch) {
        var values = records()
        values.removeAll { $0.connectionID == connectionID && $0.ratingKey == ratingKey }
        values.append(FileMetadataRecord(connectionID: connectionID, ratingKey: ratingKey, match: match))
        persist(values)
    }

    func remove(connectionID: UUID, ratingKey: String) {
        persist(records().filter { $0.connectionID != connectionID || $0.ratingKey != ratingKey })
    }

    func removeConnection(_ connectionID: UUID) {
        persist(records().filter { $0.connectionID != connectionID })
    }

    private func records() -> [FileMetadataRecord] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([FileMetadataRecord].self, from: data)) ?? []
    }

    private func persist(_ records: [FileMetadataRecord]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: key)
    }
}
