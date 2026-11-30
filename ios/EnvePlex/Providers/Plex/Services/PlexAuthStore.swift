import Foundation

// Credentials stay in Keychain; account display data and server metadata use UserDefaults.
@MainActor
final class PlexAuthStore {
    static let shared = PlexAuthStore()

    private static let userTokenKey    = "plexUserToken"
    private static let profileTokenKey = "plexActiveProfileToken"
    private static let serverTokenKey  = "plexServerToken"
    private static let serverUrlKey    = "plexServerUrl"        // most-recent resolved URL (cache hint only)
    private static let serverBlobKey   = "plexServerBlob"       // full PlexServer JSON: all candidate connections
    private static let machineIdKey    = "plexMachineId"
    private static let clientIdKey     = "plexClientId"
    private static let accountIdKey    = "plexAccountId"
    private static let accountNameKey  = "plexAccountName"
    private static let accountThumbKey = "plexAccountThumb"
    private static let profileIdKey    = "plexActiveProfileId"
    private static let profileNameKey  = "plexActiveProfileName"
    private static let profileThumbKey = "plexActiveProfileThumb"

    private let keychain: KeychainHelper
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, keychain: KeychainHelper = .shared) {
        self.defaults = defaults
        self.keychain = keychain
        migrateServerCredential()
        if loadClientIdentifier().isEmpty {
            defaults.set(UUID().uuidString, forKey: Self.clientIdKey)
        }
    }

    // MARK: - User token (plex.tv account)

    func saveToken(_ token: String) {
        keychain.set(token, key: Self.userTokenKey)
    }

    func loadToken() -> String? {
        keychain.get(Self.userTokenKey)
    }

    func removeToken() {
        _ = try? keychain.remove(Self.userTokenKey)
    }

    func saveActiveProfileToken(_ token: String) {
        keychain.set(token, key: Self.profileTokenKey)
    }

    func loadActiveProfileToken() -> String? {
        keychain.get(Self.profileTokenKey)
    }

    func removeActiveProfileToken() {
        _ = try? keychain.remove(Self.profileTokenKey)
    }

    // MARK: - Server access token (per Home-user session)

    func saveServerAccessToken(_ token: String) {
        guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        keychain.set(token, key: Self.serverTokenKey)
    }

    func loadServerAccessToken() -> String? {
        keychain.get(Self.serverTokenKey)
    }

    func removeServerAccessToken() {
        _ = try? keychain.remove(Self.serverTokenKey)
    }

    /// Prefer the per-server token (set after a Home-user switch), fall back to account token.
    func tokenForServerRequests() -> String? {
        loadServerAccessToken() ?? loadActiveProfileToken() ?? loadToken()
    }

    // MARK: - Server URL & machine ID

    // Artwork can use the cached URL before PlexConnectionResolver finishes.
    func saveServerUrl(_ url: String) {
        defaults.set(url, forKey: Self.serverUrlKey)
    }

    func loadServerUrl() -> String? {
        defaults.string(forKey: Self.serverUrlKey)
    }

    func saveMachineIdentifier(_ id: String) {
        defaults.set(id, forKey: Self.machineIdKey)
    }

    func loadMachineIdentifier() -> String? {
        defaults.string(forKey: Self.machineIdKey)
    }

    // MARK: - Full server (all candidate connections)

    func saveServer(_ server: PlexServer) {
        saveServerAccessToken(server.accessToken)
        persistServerMetadata(server)
    }

    func loadServer() -> PlexServer? {
        guard let data = defaults.data(forKey: Self.serverBlobKey),
              let server = try? JSONDecoder().decode(PlexServer.self, from: data) else { return nil }
        return PlexServer(
            id: server.id,
            name: server.name,
            uri: server.uri,
            owned: server.owned,
            accessToken: loadServerAccessToken() ?? loadActiveProfileToken() ?? loadToken() ?? "",
            connections: server.connections
        )
    }

    private func persistServerMetadata(_ server: PlexServer) {
        guard let json = PlexConnectionMetadata.encode(server: server)[PlexConnectionMetadata.serverKey] else { return }
        defaults.set(Data(json.utf8), forKey: Self.serverBlobKey)
    }

    private func migrateServerCredential() {
        guard let data = defaults.data(forKey: Self.serverBlobKey),
              let server = try? JSONDecoder().decode(PlexServer.self, from: data),
              !server.accessToken.isEmpty else { return }
        // A profile switch may have replaced the legacy blob's owner token already.
        if loadServerAccessToken() == nil, loadActiveProfileToken() == nil {
            saveServerAccessToken(server.accessToken)
        }
        persistServerMetadata(server)
    }

    // MARK: - Client identifier (device ID, stable per install)

    func loadClientIdentifier() -> String {
        defaults.string(forKey: Self.clientIdKey) ?? ""
    }

    // MARK: - Account info (display only)

    func saveAccountId(_ id: String) { defaults.set(id, forKey: Self.accountIdKey) }
    func loadAccountId() -> String? { defaults.string(forKey: Self.accountIdKey) }
    func saveAccountName(_ name: String) { defaults.set(name, forKey: Self.accountNameKey) }
    func loadAccountName() -> String? { defaults.string(forKey: Self.accountNameKey) }
    func saveAccountThumb(_ thumb: String) { defaults.set(thumb, forKey: Self.accountThumbKey) }
    func loadAccountThumb() -> String? { defaults.string(forKey: Self.accountThumbKey) }

    // MARK: - Active Plex Home profile

    func saveActiveProfile(id: String, name: String, thumb: String?) {
        defaults.set(id, forKey: Self.profileIdKey)
        defaults.set(name, forKey: Self.profileNameKey)
        if let thumb, !thumb.isEmpty {
            defaults.set(thumb, forKey: Self.profileThumbKey)
        } else {
            defaults.removeObject(forKey: Self.profileThumbKey)
        }
    }

    func loadActiveProfileId() -> String? { defaults.string(forKey: Self.profileIdKey) }
    func loadActiveProfileName() -> String? { defaults.string(forKey: Self.profileNameKey) }
    func loadActiveProfileThumb() -> String? { defaults.string(forKey: Self.profileThumbKey) }

    // MARK: - Clear

    func clearAll() {
        removeToken()
        removeActiveProfileToken()
        removeServerAccessToken()
        defaults.removeObject(forKey: Self.serverUrlKey)
        defaults.removeObject(forKey: Self.serverBlobKey)
        defaults.removeObject(forKey: Self.machineIdKey)
        defaults.removeObject(forKey: Self.accountIdKey)
        defaults.removeObject(forKey: Self.accountNameKey)
        defaults.removeObject(forKey: Self.accountThumbKey)
        defaults.removeObject(forKey: Self.profileIdKey)
        defaults.removeObject(forKey: Self.profileNameKey)
        defaults.removeObject(forKey: Self.profileThumbKey)
    }

    var isAuthenticated: Bool { loadToken() != nil }
    // A stale LAN URL must not send authenticated cellular users back to server selection.
    var hasServer: Bool { loadServer() != nil || !(loadServerUrl() ?? "").isEmpty }
}
