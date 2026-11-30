import Foundation
import CryptoKit

@MainActor
final class PlexDownloadStore {
    static let shared = PlexDownloadStore()
    private static let key = "enveplex.downloads"
    private let defaults: UserDefaults
    let downloadsDirectory: URL
    private let resumeDirectory: URL
    private var indexURL: URL { resumeDirectory.appendingPathComponent("queue.json") }
    /// An index that exists but can't be read (protected data before first unlock,
    /// I/O error, undecodable) is not an empty queue; saving over it would erase it.
    private(set) var indexIsUnreadable = false

    init(defaults: UserDefaults = .standard, root: URL = .documentsDirectory) {
        self.defaults = defaults
        downloadsDirectory = root.appendingPathComponent("Downloads", isDirectory: true)
        resumeDirectory = downloadsDirectory.appendingPathComponent(".resume", isDirectory: true)
    }

    func loadAll() -> [PlexDownload] {
        if FileManager.default.fileExists(atPath: indexURL.path) {
            guard let data = try? Data(contentsOf: indexURL),
                  let decoded = try? JSONDecoder().decode([PlexDownload].self, from: data) else {
                indexIsUnreadable = true
                return []
            }
            indexIsUnreadable = false
            return decoded
        }
        indexIsUnreadable = false
        guard let data = defaults.data(forKey: Self.key),
              let decoded = try? JSONDecoder().decode([PlexDownload].self, from: data)
        else { return [] }
        if save(decoded) { defaults.removeObject(forKey: Self.key) }
        return decoded
    }

    @discardableResult
    func save(_ downloads: [PlexDownload]) -> Bool {
        guard !indexIsUnreadable else { return false }
        do {
            try prepareDirectory()
            try JSONEncoder().encode(downloads).write(to: indexURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            return false
        }
    }

    private struct ResumeRecord: Codable {
        let url: URL
        let headers: [String: String]
        let data: Data
    }

    func saveResumeData(_ data: Data, downloadID: String, request: URLRequest) throws {
        guard let url = request.url else { return }
        try prepareDirectory()
        let record = ResumeRecord(url: url, headers: request.allHTTPHeaderFields ?? [:], data: data)
        // Resume data can contain signed URLs and authentication headers.
        try JSONEncoder().encode(record).write(to: resumeURL(downloadID), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func resumeData(downloadID: String, request: URLRequest) -> Data? {
        guard let bytes = try? Data(contentsOf: resumeURL(downloadID)) else { return nil }
        guard let record = try? JSONDecoder().decode(ResumeRecord.self, from: bytes),
              record.url == request.url, record.headers == (request.allHTTPHeaderFields ?? [:]) else {
            removeResumeData(downloadID: downloadID)
            return nil
        }
        return record.data
    }

    func removeResumeData(downloadID: String) {
        try? FileManager.default.removeItem(at: resumeURL(downloadID))
    }

    private func resumeURL(_ downloadID: String) -> URL {
        let name = SHA256.hash(data: Data(downloadID.utf8)).map { String(format: "%02x", $0) }.joined()
        return resumeDirectory.appendingPathComponent(name)
    }

    private func prepareDirectory() throws {
        try FileManager.default.createDirectory(at: resumeDirectory, withIntermediateDirectories: true)
        var directory = resumeDirectory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
    }
}
