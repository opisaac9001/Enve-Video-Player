import AuthenticationServices
import Foundation
import UIKit

@MainActor
final class SiloMediaProvider: MediaProvider {
    let connectionId: UUID
    var connection: ServerConnection

    let session: URLSession
    let decoder: JSONDecoder
    let encoder: JSONEncoder
    private var refreshTask: Task<Void, Error>?
    private var accessTokenExpiry: Date?

    var watchDetails: [String: SiloWatchDetail] = [:]
    var activePlayback: [String: SiloActivePlayback] = [:]
    var serverEndedItems: Set<String> = []
    var playbackCapabilities: (value: SiloPlaybackCapabilities, fetchedAt: Date)?
    var catalogPager = SiloCatalogPager()
    /// Why the last `preparePlaybackSource` returned nil, for the player to surface.
    var lastPlaybackError: SiloError?
    var playbackFailureMessage: String? { lastPlaybackError?.localizedDescription }

    init(connection: ServerConnection) {
        self.connection = connection
        self.connectionId = connection.id
        self.session = URLSession.makeMediaSession(timeoutRequest: 20, timeoutResource: 60)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom(Self.decodeDate)
        self.decoder = decoder
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        self.encoder = encoder
    }

    var supportsServerScan: Bool { true }
    var supportsDownload: Bool { connection.providerData?["downloadAllowed"] == "true" }

    // MARK: - Secrets

    static func refreshTokenKey(for connection: ServerConnection) -> String {
        "conn.\(connection.id.uuidString).silo.refresh"
    }

    static func profileTokenKey(for connection: ServerConnection) -> String {
        "conn.\(connection.id.uuidString).silo.profileToken"
    }

    /// Silo-owned Keychain entries beyond the connection's token and password, refresh first.
    static func secretKeys(for connection: ServerConnection) -> [String] {
        [refreshTokenKey(for: connection), profileTokenKey(for: connection)]
    }

    var accessToken: String? { ConnectionStore.shared.token(for: connection) }
    private var refreshToken: String? { KeychainHelper.shared.get(Self.refreshTokenKey(for: connection)) }
    var profileToken: String? { KeychainHelper.shared.get(Self.profileTokenKey(for: connection)) }

    var profileID: String? {
        guard let id = connection.providerData?["profileId"], !id.isEmpty else { return nil }
        return id
    }

    var currentProfileID: String? { profileID }
    var currentProfileName: String? { connection.providerData?["profileName"] }

    // MARK: - Requests

    static let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"

    private static let deviceIDKey = "enveplex.silo.deviceId"
    static var deviceID: String {
        if let id = UserDefaults.standard.string(forKey: deviceIDKey) { return id }
        let id = UUID().uuidString.lowercased()
        UserDefaults.standard.set(id, forKey: deviceIDKey)
        return id
    }

    var normalizedBase: String {
        var base = connection.url.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        return base
    }

    enum ProfileScope {
        case none
        case required
    }

    static func segment(_ raw: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }

    func request(
        _ path: String,
        query: [URLQueryItem] = [],
        method: String = "GET",
        profile: ProfileScope = .required,
        body: Data? = nil,
        authorized: Bool = true
    ) throws -> URLRequest {
        guard var components = URLComponents(string: normalizedBase + "/api/v2" + path) else {
            throw SiloError.invalidURL
        }
        if !query.isEmpty {
            components.queryItems = query
            components.percentEncodedQuery = components.percentEncodedQuery?
                .replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = components.url else { throw SiloError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json, application/problem+json", forHTTPHeaderField: "Accept")
        request.setValue("Enve Video Player/\(Self.appVersion) (iOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("Enve Video Player", forHTTPHeaderField: "X-Silo-Client")
        request.setValue(Self.appVersion, forHTTPHeaderField: "X-Silo-Client-Version")
        request.setValue(Self.deviceID, forHTTPHeaderField: "X-Silo-Device-Id")
        request.setValue(UIDevice.current.name, forHTTPHeaderField: "X-Silo-Device-Name")
        request.setValue("iOS", forHTTPHeaderField: "X-Silo-Device-Platform")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        if authorized, let accessToken, !accessToken.isEmpty {
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }
        if profile == .required {
            guard let profileID else { throw SiloError.missingProfile }
            request.setValue(profileID, forHTTPHeaderField: "X-Profile-Id")
            if let profileToken, !profileToken.isEmpty {
                request.setValue(profileToken, forHTTPHeaderField: "X-Profile-Token")
            }
        }
        return request
    }

    func body<T: Encodable>(_ value: T) throws -> Data {
        try encoder.encode(value)
    }

    func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try decoder.decode(type, from: data) }
        catch { throw SiloError.decodingError(error) }
    }

    func send<T: Decodable>(
        _ type: T.Type,
        authenticated: Bool = true,
        _ make: () throws -> URLRequest
    ) async throws -> T {
        try decode(type, from: try await perform(authenticated: authenticated, make))
    }

    /// A 401 (including `token_refresh_required`) refreshes once and rebuilds the request.
    @discardableResult
    func perform(authenticated: Bool = true, _ make: () throws -> URLRequest) async throws -> Data {
        let tokenUsed = accessToken
        var (data, http) = try await transport(try make())
        if http.statusCode == 401, authenticated, refreshToken != nil {
            if accessToken == tokenUsed { try await refreshSession() }
            (data, http) = try await transport(try make())
        }
        guard (200...299).contains(http.statusCode) else {
            throw failure(http, data: data, authenticated: authenticated)
        }
        return data
    }

    func transport(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SiloError.httpError(-1) }
        return (data, http)
    }

    func failure(_ http: HTTPURLResponse, data: Data, authenticated: Bool) -> SiloError {
        let problem = try? decoder.decode(SiloProblem.self, from: data)
        let retryAfter = http.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) }
        switch (http.statusCode, problem?.code) {
        case (401, _) where authenticated:
            return .sessionExpired
        case (403, "profile_verification_required"), (403, "profile_unverified"):
            return .profileUnverified
        case (403, "password_change_required"):
            return .passwordChangeRequired
        case (429, _):
            return .rateLimited(retryAfter: retryAfter)
        case (503, _):
            return .serviceUnavailable(retryAfter: retryAfter)
        default:
            if let problem { return .problem(problem) }
            return .httpError(http.statusCode)
        }
    }

    // MARK: - Session

    /// Single-flight: the refresh token rotates on every use.
    func refreshSession() async throws {
        if let refreshTask { return try await refreshTask.value }
        let task = Task { try await self.performRefresh() }
        refreshTask = task
        defer { refreshTask = nil }
        try await task.value
    }

    private func performRefresh() async throws {
        guard let refreshToken else { throw SiloError.sessionExpired }
        let tokens: SiloRefreshedTokens
        do {
            tokens = try await send(SiloRefreshedTokens.self, authenticated: false) {
                try request(
                    "/auth/refresh",
                    method: "POST",
                    profile: .none,
                    body: try body(SiloRefreshBody(refreshToken: refreshToken)),
                    authorized: false
                )
            }
        } catch SiloError.problem(let problem) where problem.status == 401 {
            throw SiloError.sessionExpired
        } catch SiloError.httpError(401) {
            throw SiloError.sessionExpired
        }
        storeTokens(access: tokens.accessToken, refresh: tokens.refreshToken, expiresIn: tokens.expiresIn)
    }

    /// Media and download URLs carry the access token, so mint them from a fresh one.
    func ensureFreshAccessToken() async throws {
        if let accessTokenExpiry, accessTokenExpiry.timeIntervalSinceNow > 300 { return }
        try await refreshSession()
    }

    private func storeTokens(access: String, refresh: String, expiresIn: Int) {
        KeychainHelper.shared.set(access, key: connection.tokenKey)
        KeychainHelper.shared.set(refresh, key: Self.refreshTokenKey(for: connection))
        accessTokenExpiry = Date().addingTimeInterval(TimeInterval(expiresIn))
    }

    // MARK: - Sign-in

    /// Phase 1: stores the token pair and account, then returns profiles for `selectProfile`.
    func authenticate(username: String, password: String) async throws -> [SiloProfile] {
        let pair: SiloTokenPair
        do {
            pair = try await send(SiloTokenPair.self, authenticated: false) {
                try request(
                    "/auth/login",
                    method: "POST",
                    profile: .none,
                    body: try body(SiloLoginBody(username: username, password: password)),
                    authorized: false
                )
            }
        } catch SiloError.problem(let problem) where problem.status == 401 {
            throw SiloError.invalidCredentials
        } catch SiloError.httpError(401) {
            throw SiloError.invalidCredentials
        }
        return try await adopt(pair)
    }

    func fetchSignInProviders() async throws -> [SiloAuthProvider] {
        try await send(SiloAuthProviderList.self, authenticated: false) {
            try request("/auth/providers", profile: .none, authorized: false)
        }.items
    }

#if os(iOS)
    /// Phase 1 via native browser sign-in.
    func authenticate(
        with provider: SiloAuthProvider,
        presenter: ASWebAuthenticationPresentationContextProviding
    ) async throws -> [SiloProfile] {
        guard provider.offersNativeSignIn, let startPath = provider.nativeStartPath else {
            throw SiloError.signInUnavailable
        }
        let identity = try await send(SiloServerIdentity.self, authenticated: false) {
            try request("/system/identity", profile: .none, authorized: false)
        }
        guard let flow = SiloOAuthFlow(serverBase: normalizedBase, serverID: identity.serverId),
              let startURL = flow.startURL(serverBase: normalizedBase, nativeStartPath: startPath)
        else { throw SiloError.invalidURL }
        let browser = SiloBrowserSession()
        let callback = try await browser.callback(for: startURL, presenter: presenter)
        let code = try flow.authorizationCode(from: callback)
        let pair: SiloTokenPair
        do {
            pair = try await send(SiloTokenPair.self, authenticated: false) {
                try request(
                    "/auth/oauth/complete",
                    method: "POST",
                    profile: .none,
                    body: try body(SiloOAuthCompleteBody(code: code, codeVerifier: flow.codeVerifier)),
                    authorized: false
                )
            }
        } catch SiloError.problem(let problem) where problem.status == 400 || problem.status == 401 {
            throw SiloError.signInRejected(problem.code)
        }
        return try await adopt(pair)
    }
#endif

    private func adopt(_ pair: SiloTokenPair) async throws -> [SiloProfile] {
        storeTokens(access: pair.accessToken, refresh: pair.refreshToken, expiresIn: pair.expiresIn)
        apply(pair.user)
        if pair.user.passwordChangeRequired { throw SiloError.passwordChangeRequired }
        let profiles = try await fetchProfiles()
        guard !profiles.isEmpty else { throw SiloError.missingProfile }
        return profiles
    }

    @discardableResult
    func apply(_ account: SiloAccount) -> Bool {
        var data = connection.providerData ?? [:]
        data["role"] = account.role
        data["downloadAllowed"] = account.downloadAllowed ? "true" : "false"
        let changed = connection.username != account.username
            || connection.userId != account.id
            || connection.providerData != data
        connection.username = account.username
        connection.userId = account.id
        connection.providerData = data
        return changed
    }

    /// Phase 2: a PIN proof is bound to this login session and rides `X-Profile-Token`.
    func selectProfile(_ profile: SiloProfile, pin: String?) async throws {
        if profile.hasPIN {
            guard let pin, !pin.isEmpty else { throw SiloError.invalidPIN }
            let verification: SiloProfileVerification
            do {
                verification = try await send(SiloProfileVerification.self) {
                    try request(
                        "/profiles/\(Self.segment(profile.id))/verify-pin",
                        method: "POST",
                        profile: .none,
                        body: try body(SiloPINBody(pin: pin))
                    )
                }
            } catch SiloError.rateLimited(let retryAfter) {
                throw SiloError.pinLocked(retryAfter: retryAfter)
            }
            guard verification.valid, let token = verification.profileToken, !token.isEmpty else {
                throw SiloError.invalidPIN
            }
            KeychainHelper.shared.set(token, key: Self.profileTokenKey(for: connection))
        } else {
            _ = try? KeychainHelper.shared.remove(Self.profileTokenKey(for: connection))
        }
        var data = connection.providerData ?? [:]
        data["profileId"] = profile.id
        data["profileName"] = profile.name
        connection.providerData = data
        connection.isConnected = true
        connection.lastVerified = Date()
        ConnectionStore.shared.update(connection)
    }

    func fetchProfiles() async throws -> [SiloProfile] {
        try await send(SiloCollection<SiloProfile>.self) {
            try request("/profiles", profile: .none)
        }.items
    }

    func fetchCurrentUser() async throws -> SiloAccount {
        let account = try await send(SiloAccount.self) {
            try request("/account/me", profile: .none)
        }
        if apply(account) { ConnectionStore.shared.update(connection) }
        return account
    }

    func validate() async throws {
        _ = try await fetchLibraries()
    }

    // MARK: - Dates

    nonisolated private static func decodeDate(_ decoder: Decoder) throws -> Date {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let date = parseDate(raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date: \(raw)")
        }
        return date
    }

    nonisolated static func parseDate(_ raw: String) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: raw) { return date }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: raw)
    }
}
