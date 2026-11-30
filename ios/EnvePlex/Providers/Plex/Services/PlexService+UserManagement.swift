import Foundation

// Plex user and sharing management endpoints.
// Invite a new user by email, share/update library access, remove shares.
extension PlexService {

    // MARK: - Invite by email

    struct PlexSharingOptions {
        var allowSync: Bool = true
        var allowCameraUpload: Bool = false
        var allowChannels: Bool = false
        var filterMovies: String? = nil
        var filterTelevision: String? = nil
        var filterMusic: String? = nil
    }

    /// Invite a plex.tv user by email to access shared libraries on a server.
    /// `librarySectionIDs` — the section keys to share (empty = all sections).
    func inviteUserByEmail(
        token: String,
        machineIdentifier: String,
        email: String,
        librarySectionIDs: [String] = [],
        options: PlexSharingOptions = PlexSharingOptions()
    ) async throws {
        guard let url = URL(string: "\(baseURL)/api/servers/\(machineIdentifier)/shared_servers") else {
            throw PlexError.invalidURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyPlexHeaders(&req, token: token)

        var payload: [String: Any] = [
            "server_id": machineIdentifier,
            "shared_server": [
                "invitedEmail": email,
                "libraries": librarySectionIDs.map { ["id": $0] },
                "allowSync": options.allowSync,
                "allowCameraUpload": options.allowCameraUpload,
                "allowChannels": options.allowChannels
            ] as [String: Any]
        ]
        if let filter = options.filterMovies, var shared = payload["shared_server"] as? [String: Any] {
            shared["filterMovies"] = filter
            payload["shared_server"] = shared
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw PlexError.serverUnreachable }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8)
            throw PlexError.httpError(code: http.statusCode, body: body)
        }
    }

    /// Fetch users currently sharing access to your servers.
    func fetchSharedUsers(token: String) async throws -> [PlexSharedUser] {
        guard let url = URL(string: "\(baseURL)/api/users/") else { throw PlexError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        applyPlexHeaders(&req, token: token)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw PlexError.serverUnreachable }
        guard (200...299).contains(http.statusCode) else {
            throw PlexError.unknownStatusCode(http.statusCode)
        }
        return parseSharedUsersXML(data: data)
    }

    /// Remove a shared user's access.
    func removeSharedUser(token: String, userId: String) async throws {
        guard let url = URL(string: "\(baseURL)/api/v2/sharings/\(userId)") else {
            throw PlexError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        applyPlexHeaders(&req, token: token)

        let (_, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw PlexError.unknownStatusCode(code)
        }
    }

    // MARK: - XML parsing for /api/users/

    func parseSharedUsersXML(data: Data) -> [PlexSharedUser] {
        let parser = SharedUsersXMLParser()
        let xmlParser = XMLParser(data: data)
        xmlParser.delegate = parser
        xmlParser.parse()
        return parser.users
    }
}

// MARK: - Shared user model

struct PlexSharedUser: Identifiable, Hashable {
    let id: String
    let username: String
    let email: String
    let thumb: String?
    let title: String
    let isHome: Bool
}

// MARK: - Simple XML parser

private final class SharedUsersXMLParser: NSObject, XMLParserDelegate {
    var users: [PlexSharedUser] = []

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes: [String: String] = [:]
    ) {
        guard elementName == "User" else { return }
        let id    = attributes["id"] ?? ""
        let title = attributes["title"] ?? attributes["username"] ?? ""
        let email = attributes["email"] ?? ""
        let thumb = attributes["thumb"]
        let isHome = (attributes["home"] ?? "0") == "1"
        guard !id.isEmpty else { return }
        users.append(PlexSharedUser(id: id, username: title, email: email, thumb: thumb, title: title, isHome: isHome))
    }
}
