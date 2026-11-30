import Foundation

// One entry in a remote folder listing (WebDAV/TorBox/Premiumize).
struct RemoteNode: Identifiable, Hashable, Sendable {
    let connectionId: UUID
    let id: String          // provider path or folder id
    let name: String
    let isDirectory: Bool
    let size: Int64?
    let modifiedDate: Date?
    let mimeType: String?
    let stableProviderID: String?

    init(
        connectionId: UUID,
        id: String,
        name: String,
        isDirectory: Bool,
        size: Int64?,
        modifiedDate: Date?,
        mimeType: String?,
        stableProviderID: String? = nil
    ) {
        self.connectionId = connectionId
        self.id = id
        self.name = name
        self.isDirectory = isDirectory
        self.size = size
        self.modifiedDate = modifiedDate
        self.mimeType = mimeType
        self.stableProviderID = stableProviderID
    }

    var isVideo: Bool {
        guard !isDirectory else { return false }
        let ext = (name as NSString).pathExtension.lowercased()
        return ["mkv", "mp4", "m4v", "mov", "avi", "wmv", "webm", "ts", "m2ts", "mpg", "mpeg", "flv"].contains(ext)
    }
}

// Folder-style backend used by the Files tab and adapted into Home/Libraries by
// FileMediaProvider.
@MainActor
protocol FileBrowserProvider: AnyObject {
    var connectionId: UUID { get }
    func validate() async throws
    func listRoot() async throws -> [RemoteNode]
    func listFolder(_ node: RemoteNode) async throws -> [RemoteNode]
    func resolvePlayable(_ node: RemoteNode) async throws -> PlaybackSource
    func resolveDownload(_ node: RemoteNode) async throws -> PlaybackSource
}

extension FileBrowserProvider {
    func resolveDownload(_ node: RemoteNode) async throws -> PlaybackSource {
        try await resolvePlayable(node)
    }
}
