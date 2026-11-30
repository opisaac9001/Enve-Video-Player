import SwiftUI

@MainActor
@Observable
final class AuthViewModel {
    static let shared = AuthViewModel()

    enum State {
        case checking
        case signedOut
        case signingIn(url: URL, pinCode: String)
        case pickingServer([PlexServer])
        case authenticated
    }

    var state: State = .checking

    private let service = PlexService.shared
    private let authStore = PlexAuthStore.shared
    private var pollTask: Task<Void, Never>?

    private init() {
        refresh()
    }

    func refresh() {
        if authStore.isAuthenticated {
            if ConnectionStore.shared.connections.contains(where: { $0.type == .plex }) {
                state = .authenticated
            } else if authStore.hasServer {
                rewarmPlexResolver()
                state = .authenticated
            } else {
                Task { await loadServers() }
            }
        } else if ConnectionStore.shared.hasAnyUsable {
            // Signed out of Plex but another source is configured.
            state = .authenticated
        } else {
            state = .signedOut
        }
    }

    private func rewarmPlexResolver() {
        if let server = authStore.loadServer() {
            let token = server.accessToken.isEmpty
                ? (authStore.loadActiveProfileToken() ?? authStore.loadToken() ?? "")
                : server.accessToken
            PlexConnectionResolver.shared.setActiveServer(server, token: token)
        }
    }

    // MARK: - Sign in

    func startSignIn() async {
        do {
            // tvOS has no in-app browser, so it shows the short 4-char code for
            // plex.tv/link. iOS uses the long "strong" PIN with web auth.
            #if os(tvOS)
            let pin = try await service.requestPin(strong: false)
            #else
            let pin = try await service.requestPin()
            #endif
            guard let authURL = service.buildAuthURL(pin: pin) else { return }
            state = .signingIn(url: authURL, pinCode: pin.code)
            startPolling(pin: pin)
        } catch {
            state = .signedOut
        }
    }

    private func startPolling(pin: PlexService.PlexPin) {
        pollTask?.cancel()
        pollTask = Task {
            // Poll aggressively for the first 30s after the user opens the auth
            // page (they tend to sign in within a few seconds), then back off.
            let schedule: [Int] = Array(repeating: 1, count: 30) + Array(repeating: 3, count: 100)
            for delaySeconds in schedule {
                try? await Task.sleep(for: .seconds(delaySeconds))
                guard !Task.isCancelled else { return }
                do {
                    if let token = try await service.pollPin(pin) {
                        await handleToken(token)
                        return
                    }
                } catch {
                    // A transient polling failure can recover on the next attempt.
                }
            }
            state = .signedOut
        }
    }

    private func handleToken(_ token: String) async {
        authStore.saveToken(token)
        // Server discovery must not leave the UI stuck on the sign-in spinner.
        state = .pickingServer([])
        if let info = try? await service.fetchAccountInfo(token: token) {
            authStore.saveAccountId(info.id)
            authStore.saveAccountName(info.title)
            if let thumb = info.thumb { authStore.saveAccountThumb(thumb) }
            authStore.saveActiveProfile(id: info.id, name: info.title, thumb: info.thumb)
            authStore.saveActiveProfileToken(token)
        }
        await loadServers()
    }

    func cancelSignIn() {
        pollTask?.cancel()
        state = .signedOut
    }

    // MARK: - Server selection

    func loadServers() async {
        guard let token = authStore.loadActiveProfileToken() ?? authStore.loadToken() else {
            state = .signedOut
            return
        }
        do {
            let servers = try await service.fetchServers(token: token)
            if servers.isEmpty {
                state = .pickingServer([])
            } else {
                await connectServers(servers, fallbackToken: token)
            }
        } catch {
            state = .pickingServer([])
        }
    }

    func selectServer(_ server: PlexServer) async {
        await connectServers([server])
    }

    func connectServers(_ servers: [PlexServer], fallbackToken: String? = nil) async {
        guard !servers.isEmpty else { return }
        guard let accountToken = fallbackToken ?? authStore.loadToken() else {
            state = .signedOut
            return
        }

        var entries: [(connection: ServerConnection, token: String)] = []
        for server in servers {
            let token = server.accessToken.isEmpty ? accountToken : server.accessToken
            let bestURL = await service.findBestConnection(server: server, token: token)
            let fallbackURL = server.uri.isEmpty ? (server.connections.first?.uri ?? "") : server.uri
            let connection = ServerConnection(
                id: ConnectionStore.shared.existingPlexConnectionID(machineIdentifier: server.id) ?? UUID(),
                name: server.name,
                url: bestURL ?? fallbackURL,
                type: .plex,
                username: authStore.loadActiveProfileName() ?? authStore.loadAccountName(),
                userId: server.id,
                isConnected: true,
                lastVerified: Date(),
                providerData: PlexConnectionMetadata.encode(server: server)
            )
            entries.append((connection, token))
        }

        ConnectionStore.shared.replacePlexConnections(entries)

        if let first = servers.first {
            let token = first.accessToken.isEmpty ? accountToken : first.accessToken
            authStore.saveServer(first)
            authStore.saveMachineIdentifier(first.id)
            authStore.saveServerAccessToken(token)
            PlexConnectionResolver.shared.setActiveServer(first, token: token)
            if let connection = entries.first?.connection {
                authStore.saveServerUrl(connection.url)
            }
        }
        state = .authenticated
    }

    // MARK: - Sign out

    func signOut() {
        pollTask?.cancel()
        authStore.clearAll()
        ConnectionStore.shared.removePlexConnections()
        PlexConnectionResolver.shared.clear()
        // Signing out of Plex shouldn't evict the user if they still have other
        // (Jellyfin/Emby/…) sources connected.
        state = ConnectionStore.shared.hasAnyUsable ? .authenticated : .signedOut
    }
}
