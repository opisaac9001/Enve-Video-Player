import Foundation

private struct PMFolderResponse: Decodable {
    let content: [PMFile]?
}

private struct PMFile: Decodable {
    let id: String?
    let name: String
    let link: String?
    let type: String?
    let size: Int64?
}

enum PremiumizeError: LocalizedError {
    case invalidToken, httpError(Int), badResponse
    var errorDescription: String? {
        switch self {
        case .invalidToken:     return "Invalid Premiumize API key."
        case .httpError(let c): return "Premiumize error (HTTP \(c))."
        case .badResponse:      return "Unexpected response from Premiumize."
        }
    }
}

// Browses Premiumize cloud storage. Files carry a ready-to-play CDN `link`, so
// no separate unrestrict step is needed.
@MainActor
final class PremiumizeFileProvider: FileBrowserProvider {
    let connectionId: UUID
    private let connection: ServerConnection
    private let session = URLSession.makeMediaSession()
    private let base = "https://www.premiumize.me/api"

    init(connection: ServerConnection) {
        self.connectionId = connection.id
        self.connection = connection
    }

    private var token: String? { ConnectionStore.shared.token(for: connection) }

    private func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], _ type: T.Type) async throws -> T {
        guard let token else { throw PremiumizeError.invalidToken }
        guard var comps = URLComponents(string: base + path) else { throw PremiumizeError.badResponse }
        if !query.isEmpty { comps.queryItems = query }
        guard let url = comps.url else { throw PremiumizeError.badResponse }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw PremiumizeError.badResponse }
        guard (200...299).contains(http.statusCode) else {
            if http.statusCode == 401 { throw PremiumizeError.invalidToken }
            throw PremiumizeError.httpError(http.statusCode)
        }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw PremiumizeError.badResponse }
    }

    func validate() async throws {
        struct AccountInfo: Decodable { let status: String? }
        let info = try await get("/account/info", AccountInfo.self)
        if let status = info.status, status != "success" { throw PremiumizeError.invalidToken }
    }

    func listRoot() async throws -> [RemoteNode] {
        try await nodes(folderId: connection.rootPath)
    }

    func listFolder(_ node: RemoteNode) async throws -> [RemoteNode] {
        try await nodes(folderId: node.id)
    }

    private func nodes(folderId: String?) async throws -> [RemoteNode] {
        var query: [URLQueryItem] = []
        if let folderId, !folderId.isEmpty {
            query.append(URLQueryItem(name: "id", value: folderId))
        }
        let resp = try await get("/folder/list", query: query, PMFolderResponse.self)
        return (resp.content ?? []).compactMap { f -> RemoteNode? in
            let isFolder = (f.type?.lowercased().contains("folder") ?? false)
                || (f.link?.isEmpty ?? true)
            // RemoteNode.id is the folder id for dirs, the CDN link for files.
            let id = isFolder ? (f.id ?? "") : (f.link ?? "")
            guard !id.isEmpty else { return nil }
            let node = RemoteNode(
                connectionId: connectionId,
                id: id,
                name: f.name,
                isDirectory: isFolder,
                size: f.size,
                modifiedDate: nil,
                mimeType: nil,
                stableProviderID: isFolder ? nil : f.id
            )
            if !node.isDirectory && !node.isVideo { return nil }
            return node
        }
        .sorted { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    func resolvePlayable(_ node: RemoteNode) async throws -> PlaybackSource {
        // For files, node.id is already the direct CDN URL.
        guard let url = URL(string: node.id) else { throw PremiumizeError.badResponse }
        let ext = (node.name as NSString).pathExtension.lowercased()
        return PlaybackSource(url: url, container: ext.isEmpty ? nil : ext, isHLS: false)
    }
}
