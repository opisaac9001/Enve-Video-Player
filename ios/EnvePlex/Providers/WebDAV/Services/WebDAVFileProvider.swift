import Foundation

@MainActor
final class WebDAVFileProvider: FileBrowserProvider {
    let connectionId: UUID
    private let connection: ServerConnection
    private let session: URLSession
    private let authDelegate: WebDAVAuthDelegate?

    init(connection: ServerConnection) {
        self.connectionId = connection.id
        self.connection = connection
        let username = connection.username ?? ""
        let password = ConnectionStore.shared.password(for: connection) ?? ""
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        let delegate = WebDAVAuthDelegate(username: username, password: password)
        self.authDelegate = delegate
        self.session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    private var baseURL: URL? { URL(string: connection.url) }

    private var basicAuthHeader: String? {
        guard let user = connection.username, !user.isEmpty else { return nil }
        let pass = ConnectionStore.shared.password(for: connection) ?? ""
        guard let data = "\(user):\(pass)".data(using: .utf8) else { return nil }
        return "Basic \(data.base64EncodedString())"
    }

    /// Builds an absolute URL for a server-relative path.
    private func url(forPath path: String) -> URL? {
        guard let base = baseURL else { return nil }
        let rel = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return base.appendingPathComponent(rel)
    }

    func validate() async throws {
        _ = try await list(path: connection.rootPath ?? "/")
    }

    func listRoot() async throws -> [RemoteNode] {
        try await list(path: connection.rootPath ?? "/")
    }

    func listFolder(_ node: RemoteNode) async throws -> [RemoteNode] {
        try await list(path: node.id)
    }

    private func list(path: String) async throws -> [RemoteNode] {
        let dirPath = path.hasSuffix("/") ? path : path + "/"
        guard let url = url(forPath: dirPath) else { throw WebDAVError.invalidURL }

        var req = URLRequest(url: url)
        req.httpMethod = "PROPFIND"
        req.setValue("1", forHTTPHeaderField: "Depth")
        req.setValue("application/xml", forHTTPHeaderField: "Content-Type")
        if let auth = basicAuthHeader { req.setValue(auth, forHTTPHeaderField: "Authorization") }
        req.httpBody = """
        <?xml version="1.0" encoding="UTF-8"?>
        <D:propfind xmlns:D="DAV:">
            <D:prop>
                <D:displayname/>
                <D:getcontentlength/>
                <D:getlastmodified/>
                <D:getcontenttype/>
                <D:resourcetype/>
            </D:prop>
        </D:propfind>
        """.data(using: .utf8)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw WebDAVError.httpError(-1) }
        guard (200...299).contains(http.statusCode) else {
            if http.statusCode == 401 { throw WebDAVError.unauthorized }
            throw WebDAVError.httpError(http.statusCode)
        }

        let entries = try WebDAVXMLParser(data: data).parse()
        let requestedPath = dirPath
        return entries.compactMap { e -> RemoteNode? in
            // Map href back to a server-relative path.
            let nodePath = serverRelativePath(from: e.href)
            // Skip the directory's own entry.
            if normalize(nodePath) == normalize(requestedPath) { return nil }
            // For the file browser, hide non-video files and surface folders.
            let node = RemoteNode(
                connectionId: connectionId,
                id: nodePath,
                name: e.name ?? (nodePath as NSString).lastPathComponent,
                isDirectory: e.isDirectory,
                size: e.size,
                modifiedDate: e.modifiedDate,
                mimeType: e.mimeType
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
        guard let url = url(forPath: node.id) else { throw WebDAVError.invalidURL }
        let playbackURL: URL
        if let username = connection.username, !username.isEmpty {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            components?.user = username
            components?.password = ConnectionStore.shared.password(for: connection) ?? ""
            playbackURL = components?.url ?? url
        } else {
            playbackURL = url
        }
        let ext = (node.name as NSString).pathExtension.lowercased()
        return PlaybackSource(url: playbackURL, container: ext.isEmpty ? nil : ext, isHLS: false)
    }

    func resolveDownload(_ node: RemoteNode) async throws -> PlaybackSource {
        guard let url = url(forPath: node.id) else { throw WebDAVError.invalidURL }
        var headers: [String: String] = [:]
        if let auth = basicAuthHeader { headers["Authorization"] = auth }
        let ext = (node.name as NSString).pathExtension.lowercased()
        return PlaybackSource(url: url, headers: headers, container: ext.isEmpty ? nil : ext, isHLS: false)
    }

    // MARK: - Path helpers

    private func serverRelativePath(from href: String) -> String {
        // href may be absolute (http://host/dav/x) or rooted (/dav/x).
        let path: String
        if let comps = URLComponents(string: href), comps.host != nil {
            path = comps.path
        } else {
            path = href
        }
        guard let basePath = baseURL?.path, !basePath.isEmpty, basePath != "/" else {
            return path
        }
        if path == basePath { return "/" }
        if path.hasPrefix(basePath + "/") {
            let stripped = String(path.dropFirst(basePath.count))
            return stripped.isEmpty ? "/" : stripped
        }
        return path
    }

    private func normalize(_ path: String) -> String {
        var p = path
        if p.hasSuffix("/") && p.count > 1 { p.removeLast() }
        return p
    }
}
