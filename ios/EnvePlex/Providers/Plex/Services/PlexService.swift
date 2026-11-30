import Foundation
import UIKit

// Handles all plex.tv API interactions: PIN auth, server discovery, home-user management.
// Per-server media browsing lives in PlexVideoService.
@MainActor
final class PlexService {
    static let shared = PlexService()

    let session: URLSession
    private let fastProbeSession: URLSession
    private let slowProbeSession: URLSession
    let baseURL = "https://plex.tv"
    private let clientIdentifier: String
    private let product: String
    private let appVersion: String
    private let deviceName: String
    private let deviceModel: String
    private let platformVersion: String

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        config.waitsForConnectivity = true
        session = URLSession(configuration: config)

        fastProbeSession = Self.makeProbeSession(timeout: 1)
        slowProbeSession = Self.makeProbeSession(timeout: 8)

        clientIdentifier = PlexAuthStore.shared.loadClientIdentifier()
        product = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Enve Media Player"
        appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        deviceName = UIDevice.current.name
        deviceModel = UIDevice.current.model
        platformVersion = UIDevice.current.systemVersion
    }

    private static func makeProbeSession(timeout: TimeInterval) -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        return URLSession(configuration: config, delegate: InsecureSessionDelegate(), delegateQueue: nil)
    }

    // MARK: - Headers

    func applyPlexHeaders(_ req: inout URLRequest, token: String? = nil) {
        req.setValue(product, forHTTPHeaderField: "X-Plex-Product")
        req.setValue(appVersion, forHTTPHeaderField: "X-Plex-Version")
        req.setValue(deviceModel, forHTTPHeaderField: "X-Plex-Device")
        req.setValue(deviceName, forHTTPHeaderField: "X-Plex-Device-Name")
        req.setValue("iOS", forHTTPHeaderField: "X-Plex-Platform")
        req.setValue(platformVersion, forHTTPHeaderField: "X-Plex-Platform-Version")
        req.setValue(clientIdentifier, forHTTPHeaderField: "X-Plex-Client-Identifier")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { req.setValue(token, forHTTPHeaderField: "X-Plex-Token") }
    }

    // MARK: - PIN Auth

    struct PlexPin {
        let id: Int
        let code: String
        let clientIdentifier: String
    }

    /// `strong: true` yields Plex's long PIN, used by the iOS in-app web-auth
    /// deep link. `strong: false` yields the short 4-character code the user
    /// types at plex.tv/link — the right flow for tvOS (no browser).
    func requestPin(strong: Bool = true) async throws -> PlexPin {
        // Matches Enve Book Player exactly: X-Plex headers in BOTH the query
        // string AND HTTP headers (belt-and-suspenders — some Plex deployments
        // only honor one or the other).
        guard var comps = URLComponents(string: "\(baseURL)/api/v2/pins") else {
            throw PlexError.invalidURL
        }
        comps.queryItems = [
            URLQueryItem(name: "strong", value: strong ? "true" : "false"),
            URLQueryItem(name: "X-Plex-Product", value: product),
            URLQueryItem(name: "X-Plex-Client-Identifier", value: clientIdentifier),
            URLQueryItem(name: "X-Plex-Device", value: deviceName),
            URLQueryItem(name: "X-Plex-Platform", value: "iOS"),
            URLQueryItem(name: "X-Plex-Platform-Version", value: platformVersion),
            URLQueryItem(name: "X-Plex-Model", value: deviceModel)
        ]
        guard let url = comps.url else { throw PlexError.invalidURL }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(product, forHTTPHeaderField: "X-Plex-Product")
        req.setValue(clientIdentifier, forHTTPHeaderField: "X-Plex-Client-Identifier")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw PlexError.serverUnreachable }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8)
            throw PlexError.httpError(code: http.statusCode, body: body)
        }

        struct PinResponse: Decodable {
            let id: Int
            let code: String
            let clientIdentifier: String
        }
        let decoded = try JSONDecoder().decode(PinResponse.self, from: data)
        return PlexPin(id: decoded.id, code: decoded.code, clientIdentifier: decoded.clientIdentifier)
    }

    func buildAuthURL(pin: PlexPin) -> URL? {
        func encode(_ s: String) -> String {
            s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        }
        // Flat param format — verified working in the Enve Book Player.
        // Plex's auth page does NOT reliably read the `context[device][…]`
        // nested form, despite what some older docs say.
        let params = [
            "clientID=\(pin.clientIdentifier)",
            "code=\(pin.code)",
            "product=\(encode(product))",
            "device=\(encode(deviceName))",
            "platform=iOS",
            "model=\(encode(deviceModel))"
        ].joined(separator: "&")
        return URL(string: "https://app.plex.tv/auth#?\(params)")
    }

    /// Poll until the pin is claimed. Returns the auth token, or nil if not yet ready.
    func pollPin(_ pin: PlexPin) async throws -> String? {
        // Cache-bust by appending a millisecond timestamp; some CDN paths in front
        // of plex.tv have been observed to serve stale poll responses.
        let ts = Int(Date().timeIntervalSince1970 * 1000)
        guard let url = URL(string: "\(baseURL)/api/v2/pins/\(pin.id)?includeClient=1&_=\(ts)") else {
            throw PlexError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.cachePolicy = .reloadIgnoringLocalCacheData
        applyPlexHeaders(&req)
        // Plex assigns the token to whichever X-Plex-Client-Identifier matched
        // the pin at creation time. Lock it to the value Plex echoed back in the
        // pin response so the headers are guaranteed identical.
        req.setValue(pin.clientIdentifier, forHTTPHeaderField: "X-Plex-Client-Identifier")

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw PlexError.serverUnreachable }
        guard (200...299).contains(http.statusCode) else {
            throw PlexError.unknownStatusCode(http.statusCode)
        }

        struct PollResponse: Decodable {
            let authToken: String?
            let expiresIn: Int?
        }
        let decoded = try JSONDecoder().decode(PollResponse.self, from: data)
        if let token = decoded.authToken, !token.isEmpty {
            return token
        }
        if let expires = decoded.expiresIn, expires <= 0 {
            throw PlexError.pinExpired
        }
        return nil
    }

    // MARK: - Account info

    struct AccountInfo {
        let id: String
        let username: String
        let email: String
        let thumb: String?
        let title: String
    }

    func fetchAccountInfo(token: String) async throws -> AccountInfo {
        guard let url = URL(string: "\(baseURL)/api/v2/user") else { throw PlexError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        applyPlexHeaders(&req, token: token)

        let (data, _) = try await session.data(for: req)
        struct UserResponse: Decodable {
            let id: Int?
            let uuid: String?
            let username: String?
            let email: String?
            let thumb: String?
            let title: String?
        }
        let decoded = try JSONDecoder().decode(UserResponse.self, from: data)
        return AccountInfo(
            id: decoded.uuid ?? String(decoded.id ?? 0),
            username: decoded.username ?? "",
            email: decoded.email ?? "",
            thumb: decoded.thumb,
            title: decoded.title ?? decoded.username ?? ""
        )
    }

    // MARK: - Server discovery

    func fetchServers(
        token: String,
        ownerToken: String? = nil,
        switchedUserId: String? = nil
    ) async throws -> [PlexServer] {
        if let ownerToken,
           let switchedUserId,
           ownerToken != token {
            let sharedServers = try await fetchSharedServers(
                ownerToken: ownerToken,
                switchedUserId: switchedUserId
            )
            if !sharedServers.isEmpty {
                return sharedServers
            }
        }

        return try await fetchServersFromResources(token: token)
    }

    private func fetchServersFromResources(token: String) async throws -> [PlexServer] {
        guard let url = URL(string: "\(baseURL)/api/v2/resources?includeHttps=1&includeRelay=1&includeIPv6=1") else {
            throw PlexError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.cachePolicy = .reloadIgnoringLocalCacheData
        applyPlexHeaders(&req, token: token)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw PlexError.serverUnreachable }
        guard (200...299).contains(http.statusCode) else {
            throw PlexError.unknownStatusCode(http.statusCode)
        }

        struct ResourceDTO: Decodable {
            let name: String?
            let clientIdentifier: String?
            let accessToken: String?
            let owned: Bool?
            let provides: String?
            let connections: [ConnectionDTO]?
            struct ConnectionDTO: Decodable {
                let uri: String?
                let local: Bool?
                let relay: Bool?
                let `protocol`: String?
                let address: String?
                let port: Int?
            }
        }

        let resources = try JSONDecoder().decode([ResourceDTO].self, from: data)
        return resources.compactMap { res -> PlexServer? in
            guard let name = res.name,
                  let clientId = res.clientIdentifier,
                  res.provides?.contains("server") == true
            else { return nil }
            let serverToken = res.accessToken.flatMap { $0.isEmpty ? nil : $0 } ?? token

            let conns = (res.connections ?? []).compactMap { c -> PlexConnection? in
                guard let uri = c.uri else { return nil }
                return PlexConnection(
                    uri: uri,
                    local: c.local ?? false,
                    relay: c.relay,
                    protocol: c.protocol,
                    address: c.address,
                    port: c.port
                )
            }
            return PlexServer(
                id: clientId,
                name: name,
                uri: conns.first?.uri ?? "",
                owned: res.owned ?? false,
                accessToken: serverToken,
                connections: conns
            )
        }
    }

    private func fetchSharedServers(
        ownerToken: String,
        switchedUserId: String
    ) async throws -> [PlexServer] {
        let ownerServers = try await fetchServersFromResources(token: ownerToken)
        var sharedServers: [PlexServer] = []

        for server in ownerServers {
            do {
                guard let accessToken = try await fetchSharedServerAccessToken(
                    ownerToken: ownerToken,
                    serverId: server.id,
                    switchedUserId: switchedUserId
                ) else {
                    continue
                }

                sharedServers.append(
                    PlexServer(
                        id: server.id,
                        name: server.name,
                        uri: server.uri,
                        owned: false,
                        accessToken: accessToken,
                        connections: server.connections
                    )
                )
            } catch {
                continue
            }
        }

        return sharedServers
    }

    private func fetchSharedServerAccessToken(
        ownerToken: String,
        serverId: String,
        switchedUserId: String
    ) async throws -> String? {
        guard let url = URL(string: "\(baseURL)/api/servers/\(serverId)/shared_servers") else {
            throw PlexError.invalidURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        applyPlexHeaders(&req, token: ownerToken)
        req.setValue("application/xml", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw PlexError.serverUnreachable }
        guard (200...299).contains(http.statusCode) else {
            throw PlexError.unknownStatusCode(http.statusCode)
        }

        let parser = XMLParser(data: data)
        let delegate = PlexSharedServerXMLDelegate(userId: switchedUserId)
        parser.delegate = delegate
        guard parser.parse() else {
            throw PlexError.decodingError(parser.parserError ?? URLError(.cannotParseResponse))
        }
        return delegate.accessToken
    }

    // MARK: - Best connection resolution

    func findBestConnection(server: PlexServer, token: String) async -> String? {
        let sorted = server.sortedConnections
        let candidates = sorted.filter { !$0.isRelay } + sorted.filter(\.isRelay)
        if let resolved = await raceConnections(candidates, token: token, session: fastProbeSession) {
            return resolved
        }
        return await raceConnections(candidates, token: token, session: slowProbeSession)
    }

    private func raceConnections(
        _ candidates: [PlexConnection],
        token: String,
        session: URLSession
    ) async -> String? {
        guard !candidates.isEmpty else { return nil }
        return await withTaskGroup(of: String?.self) { group in
            for conn in candidates {
                group.addTask { [self] in
                    await testConnection(uri: conn.uri, token: token, session: session) ? conn.uri : nil
                }
            }
            for await result in group {
                if let result {
                    group.cancelAll()
                    return result
                }
            }
            return nil
        }
    }

    private func testConnection(uri: String, token: String, session: URLSession) async -> Bool {
        guard let url = URL(string: "\(uri)/identity") else { return false }
        var req = URLRequest(url: url)
        req.setValue(token, forHTTPHeaderField: "X-Plex-Token")
        do {
            let (_, response) = try await session.data(for: req)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    // MARK: - Home users

    func fetchHomeUsers(token: String) async throws -> [PlexHomeUser] {
        guard let url = URL(string: "\(baseURL)/api/v2/home/users") else { throw PlexError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        applyPlexHeaders(&req, token: token)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw PlexError.serverUnreachable }
        guard (200...299).contains(http.statusCode) else {
            throw PlexError.unknownStatusCode(http.statusCode)
        }

        struct HomeResponse: Decodable {
            let users: [UserDTO]?

            struct UserDTO: Decodable {
                let id: Int
                let uuid: String?
                let title: String?
                let username: String?
                let email: String?
                let thumb: String?
                let admin: Bool?
                let guest: Bool?
                let restricted: Bool?
                let `protected`: Bool?
                let hasPassword: Bool?
            }
        }

        let decoded = try JSONDecoder().decode(HomeResponse.self, from: data)
        return (decoded.users ?? []).map { dto in
            let title = dto.title ?? dto.username ?? "User \(dto.id)"
            let isManaged = dto.restricted
                ?? ((dto.username?.isEmpty ?? true) && (dto.email?.isEmpty ?? true))
            return PlexHomeUser(
                id: String(dto.id),
                uuid: dto.uuid,
                title: title,
                thumb: dto.thumb,
                isManaged: isManaged,
                isAdmin: dto.admin ?? false,
                hasPin: dto.protected ?? false,
                isGuest: dto.guest ?? false
            )
        }
    }

    /// Switch to a home user, returns a new server access token for that user.
    func switchHomeUser(userId: String, pin: String? = nil, token: String) async throws -> String {
        guard var components = URLComponents(string: "\(baseURL)/api/home/users/\(userId)/switch") else {
            throw PlexError.invalidURL
        }
        if let pin, !pin.isEmpty {
            components.queryItems = [URLQueryItem(name: "pin", value: pin)]
        }
        guard let url = components.url else { throw PlexError.invalidURL }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        applyPlexHeaders(&req, token: token)
        req.setValue("application/xml", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw PlexError.serverUnreachable }
        guard (200...299).contains(http.statusCode) else {
            throw http.statusCode == 401
                ? PlexError.authenticationFailed
                : PlexError.unknownStatusCode(http.statusCode)
        }

        let parser = XMLParser(data: data)
        let delegate = PlexSwitchUserXMLDelegate()
        parser.delegate = delegate
        guard parser.parse(),
              let newToken = delegate.authToken,
              !newToken.isEmpty else {
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let user = json["user"] as? [String: Any]
                if let token = (json["authenticationToken"] as? String)
                    ?? (json["authToken"] as? String)
                    ?? (user?["authenticationToken"] as? String)
                    ?? (user?["authToken"] as? String),
                   !token.isEmpty {
                    return token
                }
            }
            throw PlexError.authenticationFailed
        }
        return newToken
    }
}

private final class PlexSwitchUserXMLDelegate: NSObject, XMLParserDelegate {
    private(set) var authToken: String?

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        guard authToken == nil else { return }
        authToken = attributeDict["authenticationToken"] ?? attributeDict["authToken"]
    }
}

private final class PlexSharedServerXMLDelegate: NSObject, XMLParserDelegate {
    private let userId: String
    private(set) var accessToken: String?

    init(userId: String) {
        self.userId = userId
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        guard accessToken == nil,
              elementName == "SharedServer" || elementName == "Server",
              let candidateUserId = attributeDict["userID"]
                ?? attributeDict["userId"]
                ?? attributeDict["invitedID"]
                ?? attributeDict["invitedId"]
                ?? attributeDict["id"],
              candidateUserId == userId,
              let token = attributeDict["accessToken"],
              !token.isEmpty else {
            return
        }
        accessToken = token
    }
}
