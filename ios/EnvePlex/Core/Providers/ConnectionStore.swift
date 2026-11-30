import SwiftUI

// Owns the list of configured backends. Connections persist to UserDefaults
// (Codable); secrets go to the Keychain. Older Plex installs used one
// synthesized connection from PlexAuthStore, which remains as a compatibility
// fallback until the next plex.tv resource refresh persists real Plex servers.
@MainActor
@Observable
final class ConnectionStore {
    static let shared = ConnectionStore()

    private(set) var connections: [ServerConnection] = []

    // Entries this build can't decode (e.g. a provider type added in a newer
    // version). Carried through persist() so they aren't destroyed.
    @ObservationIgnored private var foreignEntries: [Any] = []

    private let defaultsKey = "enveplex.connections.v1"
    private let defaults: UserDefaults

    // Stable identity for the legacy implicit Plex connection.
    static let plexConnectionID = UUID(uuidString: "00000000-0000-0000-0000-0000506C6578")! // "Plex"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
        if connections.contains(where: { $0.providerData?["connectAccessKey"] != nil }) {
            for index in connections.indices {
                connections[index].providerData?.removeValue(forKey: "connectAccessKey")
            }
            persist()
        }
    }

    // MARK: - Persistence

    private func load() {
        guard let data = defaults.data(forKey: defaultsKey) else { return }
        if let decoded = try? JSONDecoder().decode([ServerConnection].self, from: data) {
            connections = decoded
            return
        }
        // Salvage entry-by-entry so one unreadable entry can't wipe the rest.
        guard let raw = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { return }
        let decoder = JSONDecoder()
        for element in raw {
            guard let elementData = try? JSONSerialization.data(withJSONObject: element) else { continue }
            if let connection = try? decoder.decode(ServerConnection.self, from: elementData) {
                connections.append(connection)
            } else {
                foreignEntries.append(element)
            }
        }
    }

    private func persist() {
        guard let encoded = try? JSONEncoder().encode(connections),
              var array = (try? JSONSerialization.jsonObject(with: encoded)) as? [Any] else { return }
        array.append(contentsOf: foreignEntries)
        guard let data = try? JSONSerialization.data(withJSONObject: array) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    // MARK: - Mutation

    func add(_ connection: ServerConnection, token: String? = nil, password: String? = nil) {
        if let token { KeychainHelper.shared.set(token, key: connection.tokenKey) }
        if let password { KeychainHelper.shared.set(password, key: connection.passwordKey) }
        connections.removeAll { $0.id == connection.id }
        connections.append(connection)
        persist()
        NotificationCenter.default.post(name: .connectionsChanged, object: nil)
    }

    func update(_ connection: ServerConnection) {
        guard let idx = connections.firstIndex(where: { $0.id == connection.id }) else { return }
        connections[idx] = connection
        persist()
        // Invalidate cached provider so the next access picks up the updated userId/token.
        ProviderRegistry.shared.invalidate(connection.id)
        NotificationCenter.default.post(name: .connectionsChanged, object: nil)
    }

    func remove(_ connection: ServerConnection) {
        if connection.type == .plex {
            AuthViewModel.shared.signOut()
            return
        }
        _ = try? KeychainHelper.shared.remove(connection.tokenKey)
        _ = try? KeychainHelper.shared.remove(connection.passwordKey)
        if connection.type == .silo {
            for key in SiloMediaProvider.secretKeys(for: connection) {
                _ = try? KeychainHelper.shared.remove(key)
            }
        }
        PlexDownloadService.shared.purgeDownloads(forSourceKey: connection.id.uuidString)
        FilePlaybackStore.shared.removeConnection(connection.id)
        FileMetadataStore.shared.removeConnection(connection.id)
        connections.removeAll { $0.id == connection.id }
        persist()
        ProviderRegistry.shared.invalidate(connection.id)
        NotificationCenter.default.post(name: .connectionsChanged, object: nil)
    }

    func existingPlexConnectionID(machineIdentifier: String) -> UUID? {
        connections.first { $0.type == .plex && $0.userId == machineIdentifier }?.id
    }

    func replacePlexConnections(_ plexConnections: [(connection: ServerConnection, token: String)]) {
        let removed = connections.filter { $0.type == .plex }
        for connection in removed {
            _ = try? KeychainHelper.shared.remove(connection.tokenKey)
            ProviderRegistry.shared.invalidate(connection.id)
        }

        connections.removeAll { $0.type == .plex }
        for entry in plexConnections {
            KeychainHelper.shared.set(entry.token, key: entry.connection.tokenKey)
            connections.append(entry.connection)
            ProviderRegistry.shared.invalidate(entry.connection.id)
        }
        persist()
        // Refresh-path replaces keep stable ids; only a genuine set change
        // should ripple a content reload.
        if removed.map(\.id) != plexConnections.map(\.connection.id) {
            NotificationCenter.default.post(name: .connectionsChanged, object: nil)
        }
    }

    func updatePlexConnectionURL(id: UUID, url: String) {
        guard let index = connections.firstIndex(where: { $0.id == id && $0.type == .plex }) else { return }
        connections[index].url = url
        persist()
        ProviderRegistry.shared.invalidate(id)
    }

    func removePlexConnections() {
        let removed = connections.filter { $0.type == .plex }
        for connection in removed {
            _ = try? KeychainHelper.shared.remove(connection.tokenKey)
            ProviderRegistry.shared.invalidate(connection.id)
            PlexDownloadService.shared.purgeDownloads(forSourceKey: connection.id.uuidString)
        }
        // The legacy synthesized Plex connection keys downloads by its fixed id.
        PlexDownloadService.shared.purgeDownloads(forSourceKey: Self.plexConnectionID.uuidString)
        connections.removeAll { $0.type == .plex }
        persist()
        NotificationCenter.default.post(name: .connectionsChanged, object: nil)
    }

    // MARK: - Secrets

    func token(for connection: ServerConnection) -> String? {
        KeychainHelper.shared.get(connection.tokenKey)
    }

    func password(for connection: ServerConnection) -> String? {
        KeychainHelper.shared.get(connection.passwordKey)
    }

    // MARK: - Synthesized Plex connection

    /// The implicit Plex connection, present whenever the user is signed in to
    /// Plex with a selected server. Not persisted — derived from PlexAuthStore.
    func plexConnection() -> ServerConnection? {
        guard !connections.contains(where: { $0.type == .plex }) else { return nil }
        let auth = PlexAuthStore.shared
        guard auth.isAuthenticated, auth.hasServer else { return nil }
        return ServerConnection(
            id: Self.plexConnectionID,
            name: auth.loadActiveProfileName() ?? auth.loadAccountName() ?? "Plex",
            url: auth.loadServerUrl() ?? "",
            type: .plex,
            username: auth.loadActiveProfileName() ?? auth.loadAccountName(),
            isConnected: true
        )
    }

    // MARK: - Queries

    /// Library-style connections in display order. Plex first when present.
    var libraryStyleConnections: [ServerConnection] {
        var result: [ServerConnection] = []
        if let plex = plexConnection() { result.append(plex) }
        result.append(contentsOf: connections.filter { $0.type.isLibraryStyle })
        return result
    }

    var mediaSourceConnections: [ServerConnection] {
        var result = libraryStyleConnections
        result.append(contentsOf: connections.filter {
            $0.type == .webdav || $0.type == .torbox || $0.type == .premiumize
        })
        return result
    }

    var fileBrowserConnections: [ServerConnection] {
        connections.filter { $0.type.isFileBrowser }
    }

    /// All connections including synthesized Plex (for the source manager).
    var allConnections: [ServerConnection] {
        var result: [ServerConnection] = []
        if let plex = plexConnection() { result.append(plex) }
        result.append(contentsOf: connections)
        return result
    }

    var hasAnyUsable: Bool {
        plexConnection() != nil || !connections.isEmpty
    }
}

extension Notification.Name {
    /// Fired whenever the set of configured sources changes (add/remove/sign-out),
    /// so content surfaces reload without waiting for a manual refresh.
    static let connectionsChanged = Notification.Name("enveplex.connectionsChanged")
    static let plexProfileChanged = Notification.Name("enveplex.plexProfileChanged")
}
