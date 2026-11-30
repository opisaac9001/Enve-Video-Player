import AuthenticationServices
import Foundation

@MainActor
enum SourceConnector {
    static func connectJellyfinLike(
        type: ProviderType,
        serverURL: String,
        username: String,
        password: String,
        onConnected: @escaping () -> Void
    ) async -> String? {
        let url = normalizedURL(serverURL, type: type)
        let connection = ServerConnection(
            name: defaultName(type: type, url: url),
            url: url,
            type: type,
            username: username
        )
        let provider = jellyfinProvider(for: connection)
        do {
            try await provider.authenticate(username: username, password: password)
        } catch {
            return validationMessage(error)
        }
        var stored = provider.connection
        stored.isConnected = true
        ConnectionStore.shared.add(stored)
        ProviderRegistry.shared.invalidate(stored.id)
        AuthViewModel.shared.refresh()
        onConnected()
        return nil
    }

    static func listEmbyAPIKeyUsers(
        serverURL: String,
        apiKey: String
    ) async throws -> (provider: EmbyMediaProvider, users: [JFUserSummary]) {
        let url = normalizedURL(serverURL, type: .emby)
        let connection = ServerConnection(
            name: defaultName(type: .emby, url: url),
            url: url,
            type: .emby
        )
        let provider = EmbyMediaProvider(connection: connection)
        provider.stageAPIKey(apiKey)
        do {
            let users = try await provider.fetchUsers()
            guard !users.isEmpty else { throw JellyfinError.unauthorized }
            return (provider, users)
        } catch {
            _ = try? KeychainHelper.shared.remove(connection.tokenKey)
            throw error
        }
    }

    static func finishEmbyAPIKey(
        provider: EmbyMediaProvider,
        apiKey: String,
        userId: String,
        onConnected: @escaping () -> Void
    ) {
        provider.authenticate(apiKey: apiKey, userId: userId)
        var stored = provider.connection
        stored.isConnected = true
        ConnectionStore.shared.add(stored)
        ProviderRegistry.shared.invalidate(stored.id)
        AuthViewModel.shared.refresh()
        onConnected()
    }

    static func cancelEmbyAPIKey(_ provider: EmbyMediaProvider) {
        _ = try? KeychainHelper.shared.remove(provider.connection.tokenKey)
    }

    private static let embyConnectService = EmbyConnectService()

    static func connectEmbyConnect(
        nameOrEmail: String,
        password: String
    ) async throws -> (auth: EmbyConnectService.ConnectAuth, servers: [EmbyConnectService.ConnectServer]) {
        let auth = try await embyConnectService.authenticate(
            nameOrEmail: nameOrEmail.trimmingCharacters(in: .whitespaces),
            password: password
        )
        let servers = await embyConnectService.servers(auth: auth)
        return (auth, servers)
    }

    static func finishEmbyConnectServer(
        auth: EmbyConnectService.ConnectAuth,
        server: EmbyConnectService.ConnectServer,
        onConnected: @escaping () -> Void
    ) async -> String? {
        let exchange = await embyConnectService.exchange(
            server: server,
            connectUserId: auth.connectUserId,
            deviceId: PlexAuthStore.shared.loadClientIdentifier()
        )
        guard let exchange else {
            return "Couldn't reach \(server.name). Make sure remote access is enabled, or add it by URL."
        }
        var connection = ServerConnection(
            name: server.name,
            url: exchange.serverUrl,
            type: .emby,
            userId: exchange.localUserId,
            providerData: ["connectUserId": auth.connectUserId]
        )
        connection.isConnected = true
        ConnectionStore.shared.add(connection, token: exchange.accessToken)
        ProviderRegistry.shared.invalidate(connection.id)
        AuthViewModel.shared.refresh()
        onConnected()
        return nil
    }

    enum SiloConnectOutcome {
        case connected
        case needsProfile(provider: SiloMediaProvider, profiles: [SiloProfile])
        case failure(String)
    }

    static func connectSilo(
        serverURL: String,
        username: String,
        password: String,
        name: String? = nil,
        replacing original: ServerConnection? = nil,
        onConnected: @escaping () -> Void
    ) async -> SiloConnectOutcome {
        let url = normalizedURL(serverURL, type: .silo)
        var connection = original ?? ServerConnection(name: defaultName(type: .silo, url: url), url: url, type: .silo)
        if original != nil { connection.id = UUID() }
        connection.url = url
        connection.username = username
        if let name { connection.name = name }
        let provider = SiloMediaProvider(connection: connection)
        return await resolveSiloProfiles(provider: provider, replacing: original, onConnected: onConnected) {
            try await provider.authenticate(username: username, password: password)
        }
    }

    static func siloSignInProviders(serverURL: String) async throws -> (provider: SiloMediaProvider, options: [SiloAuthProvider]) {
        let url = normalizedURL(serverURL, type: .silo)
        let provider = SiloMediaProvider(connection: ServerConnection(name: defaultName(type: .silo, url: url), url: url, type: .silo))
        let options = try await provider.fetchSignInProviders().filter(\.offersNativeSignIn)
        guard !options.isEmpty else { throw SiloError.signInUnavailable }
        return (provider, options)
    }

#if os(iOS)
    static func connectSiloBrowser(
        provider: SiloMediaProvider,
        option: SiloAuthProvider,
        presenter: ASWebAuthenticationPresentationContextProviding,
        onConnected: @escaping () -> Void
    ) async -> SiloConnectOutcome {
        await resolveSiloProfiles(provider: provider, replacing: nil, onConnected: onConnected) {
            try await provider.authenticate(with: option, presenter: presenter)
        }
    }
#endif

    private static func resolveSiloProfiles(
        provider: SiloMediaProvider,
        replacing original: ServerConnection?,
        onConnected: @escaping () -> Void,
        signIn: () async throws -> [SiloProfile]
    ) async -> SiloConnectOutcome {
        let profiles: [SiloProfile]
        do {
            profiles = try await signIn()
            try Task.checkCancellation()
        } catch {
            discard(provider.connection)
            return .failure(validationMessage(error))
        }
        if profiles.count == 1, let only = profiles.first, !only.hasPIN {
            if let err = await finishSilo(
                provider: provider, profile: only, pin: nil, replacing: original, onConnected: onConnected
            ) {
                discard(provider.connection)
                return .failure(err)
            }
            return .connected
        }
        return .needsProfile(provider: provider, profiles: profiles)
    }

    static func finishSilo(
        provider: SiloMediaProvider,
        profile: SiloProfile,
        pin: String?,
        replacing original: ServerConnection? = nil,
        onConnected: @escaping () -> Void
    ) async -> String? {
        do {
            try await provider.selectProfile(profile, pin: pin)
            try Task.checkCancellation()
        } catch SiloError.invalidPIN {
            return SiloError.invalidPIN.localizedDescription
        } catch {
            return validationMessage(error)
        }
        if let original {
            commit(provider.connection, onto: original)
            discard(provider.connection)
        } else {
            var stored = provider.connection
            stored.isConnected = true
            ConnectionStore.shared.add(stored)
            ProviderRegistry.shared.invalidate(stored.id)
            AuthViewModel.shared.refresh()
        }
        onConnected()
        return nil
    }

    static func cancelSilo(provider: SiloMediaProvider) {
        discard(provider.connection)
    }

    static func connectJellyfinToken(
        type: ProviderType,
        serverURL: String,
        token: String,
        onConnected: @escaping () -> Void
    ) async -> String? {
        let url = normalizedURL(serverURL, type: type)
        let connection = ServerConnection(
            name: defaultName(type: type, url: url),
            url: url,
            type: type
        )
        let provider = jellyfinProvider(for: connection)
        do {
            try await provider.authenticate(accessToken: token)
        } catch {
            return validationMessage(error)
        }
        var stored = provider.connection
        stored.isConnected = true
        ConnectionStore.shared.add(stored)
        ProviderRegistry.shared.invalidate(stored.id)
        AuthViewModel.shared.refresh()
        onConnected()
        return nil
    }

    static func startJellyfinQuickConnect(
        type: ProviderType,
        serverURL: String,
        name: String? = nil,
        replacing original: ServerConnection? = nil
    ) async throws -> (code: String, secret: String, provider: JellyfinMediaProvider) {
        let url = normalizedURL(serverURL, type: type)
        var connection = original ?? ServerConnection(name: defaultName(type: type, url: url), url: url, type: type)
        if original != nil { connection.id = UUID() }
        connection.url = url
        if let name { connection.name = name }
        let provider = jellyfinProvider(for: connection)
        let result = try await provider.startQuickConnect()
        return (result.code, result.secret, provider)
    }

    static func pollJellyfinQuickConnect(
        provider: JellyfinMediaProvider,
        secret: String,
        replacing original: ServerConnection? = nil,
        onConnected: @escaping () -> Void
    ) async -> String? {
        do {
            try await provider.pollQuickConnect(secret: secret)
        } catch is CancellationError {
            discard(provider.connection)
            return nil
        } catch {
            discard(provider.connection)
            return validationMessage(error)
        }
        guard !Task.isCancelled else {
            discard(provider.connection)
            return nil
        }
        commit(provider.connection, onto: original ?? provider.connection)
        if original != nil { discard(provider.connection) }
        onConnected()
        return nil
    }

    static func probeJellyfinQuickConnect(serverURL: String) async -> String? {
        let url = normalizedURL(serverURL, type: .jellyfin)
        let connection = ServerConnection(name: "Jellyfin", url: url, type: .jellyfin)
        let provider = JellyfinMediaProvider(connection: connection)
        do {
            guard try await provider.isQuickConnectEnabled() else {
                return "The server is reachable, but Quick Connect is turned off."
            }
            return nil
        } catch {
            return validationMessage(error)
        }
    }

    static func connectWebDAVLike(
        type: ProviderType,
        name: String,
        serverURL: String,
        username: String,
        password: String,
        onConnected: @escaping () -> Void
    ) async -> String? {
        let url = normalizedURL(serverURL, type: type)
        var connection = ServerConnection(
            name: name,
            url: url,
            type: type,
            username: username
        )
        connection.isConnected = true
        return await finalize(connection, token: nil, password: password, onConnected: onConnected)
    }

    static func connectTokenBased(
        type: ProviderType,
        name: String,
        url: String,
        token: String,
        onConnected: @escaping () -> Void
    ) async -> String? {
        var connection = ServerConnection(name: name, url: url, type: type)
        connection.isConnected = true
        return await finalize(connection, token: token, password: nil, onConnected: onConnected)
    }

    private static func finalize(
        _ connection: ServerConnection,
        token: String?,
        password: String?,
        onConnected: @escaping () -> Void
    ) async -> String? {
        if let token { KeychainHelper.shared.set(token, key: connection.tokenKey) }
        if let password { KeychainHelper.shared.set(password, key: connection.passwordKey) }

        let registry = ProviderRegistry.shared
        if connection.type.isLibraryStyle, let provider = registry.mediaProvider(for: connection) {
            do { try await provider.validate() }
            catch {
                registry.invalidate(connection.id)
                cleanupSecrets(connection)
                return validationMessage(error)
            }
        } else if connection.type.isFileBrowser, let provider = registry.fileProvider(for: connection) {
            do { try await provider.validate() }
            catch {
                registry.invalidate(connection.id)
                cleanupSecrets(connection)
                return validationMessage(error)
            }
        }
        ConnectionStore.shared.add(connection)
        AuthViewModel.shared.refresh()
        onConnected()
        return nil
    }

    private static func cleanupSecrets(_ connection: ServerConnection) {
        _ = try? KeychainHelper.shared.remove(connection.tokenKey)
        _ = try? KeychainHelper.shared.remove(connection.passwordKey)
    }

    enum StagedAuth {
        case saved
        case password(String)
        case accessToken(String)
    }

    static func testSource(
        _ draft: ServerConnection,
        original: ServerConnection? = nil,
        auth: StagedAuth
    ) async -> String? {
        let staged = stage(draft, original: original, auth: auth)
        defer { finishStaging(staged, original: original, auth: auth) }
        do {
            _ = try await authenticateStaged(staged, auth: auth)
            return nil
        } catch {
            return validationMessage(error)
        }
    }

    static func saveSource(
        _ draft: ServerConnection,
        original: ServerConnection? = nil,
        auth: StagedAuth,
        onConnected: @escaping () -> Void
    ) async -> String? {
        let staged = stage(draft, original: original, auth: auth)
        defer { finishStaging(staged, original: original, auth: auth) }
        let resolved: ServerConnection
        do {
            resolved = try await authenticateStaged(staged, auth: auth)
            try Task.checkCancellation()
        } catch {
            return validationMessage(error)
        }
        commit(resolved, onto: original ?? draft)
        onConnected()
        return nil
    }

    private static func stage(_ draft: ServerConnection, original: ServerConnection?, auth: StagedAuth) -> ServerConnection {
        var staged = draft
        staged.id = UUID()
        if case .saved = auth, let original { copySecrets(from: original, to: staged) }
        return staged
    }

    private static func authenticateStaged(_ staged: ServerConnection, auth: StagedAuth) async throws -> ServerConnection {
        switch staged.type {
        case .jellyfin, .emby:
            let provider = jellyfinProvider(for: staged)
            switch auth {
            case .saved:
                break
            case .password(let password):
                try await provider.authenticate(username: staged.username ?? "", password: password)
            case .accessToken(let token):
                try await provider.authenticate(accessToken: token)
            }
            try await provider.validate()
            return provider.connection
        case .silo:
            let provider = SiloMediaProvider(connection: staged)
            if case .password(let password) = auth {
                _ = try await provider.authenticate(username: staged.username ?? "", password: password)
            } else {
                try await provider.validate()
            }
            return provider.connection
        default:
            switch auth {
            case .saved:
                break
            case .password(let password):
                KeychainHelper.shared.set(password, key: staged.passwordKey)
            case .accessToken(let token):
                KeychainHelper.shared.set(token, key: staged.tokenKey)
            }
            guard let provider = ProviderRegistry.shared.fileProvider(for: staged) else {
                throw URLError(.unsupportedURL)
            }
            try await provider.validate()
            return staged
        }
    }

    private static func finishStaging(_ staged: ServerConnection, original: ServerConnection?, auth: StagedAuth) {
        if case .saved = auth, let original, original.type == .silo {
            let stagedKeys = secretKeys(staged), originalKeys = secretKeys(original)
            // Silo rotates its refresh token on use, so the staged pair is now the only valid one.
            if let refresh = KeychainHelper.shared.get(stagedKeys[2]),
               refresh != KeychainHelper.shared.get(originalKeys[2]),
               let access = KeychainHelper.shared.get(stagedKeys[0]) {
                KeychainHelper.shared.set(access, key: originalKeys[0])
                KeychainHelper.shared.set(refresh, key: originalKeys[2])
            }
        }
        discard(staged)
    }

    private static func commit(_ resolved: ServerConnection, onto target: ServerConnection) {
        let store = ConnectionStore.shared
        let existing = store.connections.first { $0.id == target.id }
        var final = existing ?? target
        final.name = resolved.name
        final.url = resolved.url
        final.username = resolved.username
        final.userId = resolved.userId
        final.providerData = resolved.providerData
        final.isConnected = true
        final.lastVerified = Date()
        if resolved.id != final.id { copySecrets(from: resolved, to: final) }
        if existing != nil {
            store.update(final)
        } else {
            store.add(final)
            ProviderRegistry.shared.invalidate(final.id)
        }
        AuthViewModel.shared.refresh()
    }

    private static func discard(_ connection: ServerConnection) {
        for key in secretKeys(connection) { _ = try? KeychainHelper.shared.remove(key) }
        ProviderRegistry.shared.invalidate(connection.id)
    }

    private static func copySecrets(from source: ServerConnection, to destination: ServerConnection) {
        for (from, to) in zip(secretKeys(source), secretKeys(destination)) {
            if let value = KeychainHelper.shared.get(from) {
                KeychainHelper.shared.set(value, key: to)
            } else {
                _ = try? KeychainHelper.shared.remove(to)
            }
        }
    }

    private static func secretKeys(_ connection: ServerConnection) -> [String] {
        var keys = [connection.tokenKey, connection.passwordKey]
        if connection.type == .silo { keys += SiloMediaProvider.secretKeys(for: connection) }
        return keys
    }

    private static func jellyfinProvider(for connection: ServerConnection) -> JellyfinMediaProvider {
        connection.type == .emby
            ? EmbyMediaProvider(connection: connection)
            : JellyfinMediaProvider(connection: connection)
    }

    private static func defaultName(type: ProviderType, url: String) -> String {
        "\(type.displayName) — \(URL(string: url)?.host ?? url)"
    }

    private static func validationMessage(_ error: Error) -> String {
        "Couldn't connect: \(error.localizedDescription)"
    }

    private static func normalizedURL(_ raw: String, type: ProviderType = .webdav) -> String {
        ServerURLNormalizer.normalizedString(rawURL: raw, providerType: type)
            ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
