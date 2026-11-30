import SwiftUI
import Combine

// SettingsViewModel is ObservableObject so @AppStorage properties work correctly
// and SettingsView can observe changes without @Observable issues.
@MainActor
final class SettingsViewModel: ObservableObject {
    @Published var homeUsers: [PlexHomeUser] = []
    @Published var servers: [PlexServer] = []
    @Published var isLoadingUsers = false
    @Published var isLoadingServers = false
    @Published var errorText: String?
    @Published private(set) var activeProfileID: String?
    @Published private(set) var activeProfileName: String
    @Published private(set) var activeProfileThumb: String?
    @Published private(set) var isPlexAuthenticated: Bool

    @AppStorage("enveplex.defaultVideoQuality") var defaultVideoQuality: PlexVideoQuality = .auto
    @AppStorage("enveplex.vlcEnabled") var vlcEnabled: Bool = true

    private let service = PlexService.shared
    private let authStore = PlexAuthStore.shared

    init() {
        activeProfileID = nil
        activeProfileName = "Plex"
        activeProfileThumb = nil
        isPlexAuthenticated = false
        reloadActiveProfile()
    }

    func reloadActiveProfile() {
        let store = PlexAuthStore.shared
        activeProfileID = store.loadActiveProfileId() ?? store.loadAccountId()
        activeProfileName = store.loadActiveProfileName() ?? store.loadAccountName() ?? "Plex"
        activeProfileThumb = store.loadActiveProfileThumb() ?? store.loadAccountThumb()
        isPlexAuthenticated = store.isAuthenticated
    }

    var currentServerURL: String? { authStore.loadServerUrl() }
    var accountName: String? { authStore.loadAccountName() }
    var accountThumb: String? { authStore.loadAccountThumb() }

    func loadUsers() async {
        guard let token = authStore.loadToken() else { return }
        isLoadingUsers = true
        defer { isLoadingUsers = false }
        errorText = nil
        do {
            homeUsers = try await service.fetchHomeUsers(token: token)
        } catch {
            homeUsers = []
            errorText = error.localizedDescription
        }
        if let active = homeUsers.first(where: { $0.id == activeProfileID })
            ?? homeUsers.first(where: { $0.uuid == activeProfileID }) {
            authStore.saveActiveProfile(
                id: active.id,
                name: active.title,
                thumb: active.thumb
            )
            activeProfileID = active.id
            activeProfileName = active.title
            activeProfileThumb = active.thumb
        }
    }

    func loadServers() async {
        guard let token = authStore.loadActiveProfileToken() ?? authStore.loadToken() else { return }
        isLoadingServers = true
        defer { isLoadingServers = false }
        servers = (try? await service.fetchServers(token: token)) ?? []
        if !servers.isEmpty {
            await AuthViewModel.shared.connectServers(servers, fallbackToken: token)
        }
    }

    func switchToServer(_ server: PlexServer) async {
        await AuthViewModel.shared.connectServers(
            servers.isEmpty ? [server] : servers,
            fallbackToken: authStore.loadActiveProfileToken()
        )
    }

    func switchToUser(_ user: PlexHomeUser, pin: String? = nil) async throws {
        guard let ownerToken = authStore.loadToken() else { throw PlexError.invalidToken }
        let accountID = authStore.loadAccountId()
        let isSignedInAccount = user.isAdmin || user.id == accountID || user.uuid == accountID
        let newToken = try await service.switchHomeUser(
            userId: user.id,
            pin: pin,
            token: ownerToken
        )
        let discoveredServers = try await service.fetchServers(
            token: newToken,
            ownerToken: ownerToken,
            switchedUserId: isSignedInAccount ? nil : user.id
        )
        let servers = isSignedInAccount
            ? discoveredServers.map {
                PlexServer(
                    id: $0.id,
                    name: $0.name,
                    uri: $0.uri,
                    owned: $0.owned,
                    accessToken: newToken,
                    connections: $0.connections
                )
            }
            : discoveredServers
        guard !servers.isEmpty else { throw PlexError.serverUnreachable }

        authStore.saveActiveProfile(id: user.id, name: user.title, thumb: user.thumb)
        authStore.saveActiveProfileToken(newToken)
        authStore.saveServerAccessToken(newToken)
        activeProfileID = user.id
        activeProfileName = user.title
        activeProfileThumb = user.thumb
        await AuthViewModel.shared.connectServers(servers, fallbackToken: newToken)
        NotificationCenter.default.post(name: .connectionsChanged, object: nil)
        NotificationCenter.default.post(name: .plexProfileChanged, object: nil)
    }

    func signOut() {
        AuthViewModel.shared.signOut()
    }
}
