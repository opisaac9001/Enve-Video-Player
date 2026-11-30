import SwiftUI

// MARK: - Jellyfin

struct JellyfinConnectScreen: View {
    let onConnected: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.marquee) private var marquee

    @State private var scheme: ConnectURLScheme = .https
    @State private var serverURL = ""
    @State private var authMethod: JellyfinAuthMethod = .password
    @State private var username = ""
    @State private var password = ""

    @State private var quickConnectCode: String?
    @State private var quickConnectSecret: String?
    @State private var quickConnectProvider: JellyfinMediaProvider?
    @State private var isPollingQuickConnect = false
    @State private var quickConnectTask: Task<Void, Never>?

    @State private var isBusy = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    private var normalizedURL: String {
        scheme.resolvedURL(from: serverURL)
    }

    private var connectDisabled: Bool {
        if isBusy { return true }
        if serverURL.trimmingCharacters(in: .whitespaces).isEmpty { return true }
        if authMethod == .password {
            return username.trimmingCharacters(in: .whitespaces).isEmpty
        }
        return false
    }

    private var connectButtonTitle: String {
        switch authMethod {
        case .password: return "Connect"
        case .quickConnect: return quickConnectCode == nil ? "Get Quick Connect Code" : "Connect"
        }
    }

    var body: some View {
        MarqueeSettingsLayout(title: "Jellyfin") {
            MarqueeConnectHeader(asset: "JellyfinLogo", title: "Jellyfin", tagline: "Connect to your Jellyfin media server.")
            MarqueeConnectServerCard(scheme: $scheme, serverURL: $serverURL)
            authMethodPicker
            switch authMethod {
            case .password: credentialsSection
            case .quickConnect: MarqueeQuickConnectCard(code: quickConnectCode, isPolling: isPollingQuickConnect)
            }
            if let status = statusMessage { MarqueeConnectStatusBanner(message: status) }
            if let error = errorMessage  { MarqueeConnectErrorBanner(message: error) }
            MarqueeConnectButton(
                title: connectButtonTitle,
                isBusy: isBusy,
                isDisabled: connectDisabled,
                action: { Task { await connect() } }
            )
        }
        .navigationTitle("Jellyfin")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    quickConnectTask?.cancel()
                    dismiss()
                }
                .foregroundStyle(marquee.ember)
            }
        }
        .onDisappear { quickConnectTask?.cancel() }
    }

    private var authMethodPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Sign-In Method").padding(.leading, 4)
            MarqueeSettingsCard {
                Picker("Method", selection: $authMethod) {
                    ForEach(JellyfinAuthMethod.allCases) { m in
                        Text(m.displayName).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: authMethod) { _, _ in
                    errorMessage = nil
                    statusMessage = nil
                    quickConnectTask?.cancel()
                    quickConnectCode = nil
                    quickConnectSecret = nil
                    isPollingQuickConnect = false
                }
            }
        }
    }

    private var credentialsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Credentials").padding(.leading, 4)
            MarqueeSettingsCard {
                VStack(spacing: 16) {
                    MarqueeConnectField(label: "Username", text: $username, icon: "person")
                    MarqueeConnectField(label: "Password", text: $password, isSecure: true, icon: "lock")
                }
            }
        }
    }

    private func connect() async {
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }

        switch authMethod {
        case .password:
            statusMessage = "Connecting…"
            let err = await SourceConnector.connectJellyfinLike(
                type: .jellyfin,
                serverURL: normalizedURL,
                username: username,
                password: password,
                onConnected: onConnected
            )
            statusMessage = nil
            if let err { errorMessage = err }

        case .quickConnect:
            if quickConnectCode == nil {
                statusMessage = "Generating code…"
                do {
                    let result = try await SourceConnector.startJellyfinQuickConnect(
                        type: .jellyfin,
                        serverURL: normalizedURL
                    )
                    quickConnectCode = result.code
                    quickConnectSecret = result.secret
                    quickConnectProvider = result.provider
                    statusMessage = nil
                    isPollingQuickConnect = true
                    let provider = result.provider
                    let secret = result.secret
                    quickConnectTask = Task {
                        let err = await SourceConnector.pollJellyfinQuickConnect(
                            provider: provider,
                            secret: secret,
                            onConnected: onConnected
                        )
                        isPollingQuickConnect = false
                        if let err { errorMessage = err }
                    }
                } catch {
                    statusMessage = nil
                    errorMessage = "Couldn't connect: \(error.localizedDescription)"
                }
            }
            // If code already visible, nothing to do — polling task is already running.
        }
    }
}

// MARK: - Emby

struct EmbyConnectScreen: View {
    let onConnected: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.marquee) private var marquee

    @State private var scheme: ConnectURLScheme = .https
    @State private var serverURL = ""
    @State private var authMethod: EmbyAuthMethod = .password
    @State private var username = ""
    @State private var password = ""
    @State private var apiKey = ""

    // Populated once an API key validates; the form then prompts which profile.
    @State private var apiKeyProvider: EmbyMediaProvider?
    @State private var userChoices: [JFUserSummary] = []

    // Populated once Emby Connect signs in; the form then prompts which server.
    @State private var connectAuth: EmbyConnectService.ConnectAuth?
    @State private var serverChoices: [EmbyConnectService.ConnectServer] = []

    @State private var isDiscovering = false
    @State private var discoveredServers: [EmbyDiscoveredServer] = []

    @State private var isBusy = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    private var normalizedURL: String {
        scheme.resolvedURL(from: serverURL)
    }

    private var connectDisabled: Bool {
        if isBusy { return true }
        if authMethod != .connect, serverURL.trimmingCharacters(in: .whitespaces).isEmpty { return true }
        switch authMethod {
        case .password: return username.trimmingCharacters(in: .whitespaces).isEmpty
        case .apiKey:   return apiKey.trimmingCharacters(in: .whitespaces).isEmpty
        case .connect:  return username.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty
        }
    }

    private var connectButtonTitle: String {
        switch authMethod {
        case .password: return "Connect"
        case .apiKey:   return userChoices.isEmpty ? "Verify API Key" : "Connect"
        case .connect:  return "Sign In"
        }
    }

    var body: some View {
        MarqueeSettingsLayout(title: "Emby") {
            MarqueeConnectHeader(asset: "EmbyLogo", title: "Emby", tagline: "Connect to your Emby media server.")
            if authMethod != .connect {
                MarqueeConnectServerCard(scheme: $scheme, serverURL: $serverURL)
                discoverySection
            }
            if serverChoices.isEmpty { authMethodPicker }
            switch authMethod {
            case .password: credentialsSection
            case .apiKey:
                apiKeySection
                if !userChoices.isEmpty { userPickerSection }
            case .connect:
                if serverChoices.isEmpty { connectCredentialsSection } else { serverPickerSection }
            }
            if let status = statusMessage { MarqueeConnectStatusBanner(message: status) }
            if let error = errorMessage  { MarqueeConnectErrorBanner(message: error) }
            if userChoices.isEmpty && serverChoices.isEmpty {
                MarqueeConnectButton(
                    title: connectButtonTitle,
                    isBusy: isBusy,
                    isDisabled: connectDisabled,
                    action: { Task { await connect() } }
                )
            }
        }
        .navigationTitle("Emby")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    if let provider = apiKeyProvider { SourceConnector.cancelEmbyAPIKey(provider) }
                    dismiss()
                }
                .foregroundStyle(marquee.ember)
            }
        }
        .onDisappear {
            if userChoices.isEmpty, let provider = apiKeyProvider {
                SourceConnector.cancelEmbyAPIKey(provider)
            }
        }
    }

    private var authMethodPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Sign-In Method").padding(.leading, 4)
            MarqueeSettingsCard {
                Picker("Method", selection: $authMethod) {
                    ForEach(EmbyAuthMethod.allCases) { m in
                        Text(m.displayName).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: authMethod) { _, _ in resetMethodState() }
            }
        }
    }

    private var credentialsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Credentials").padding(.leading, 4)
            MarqueeSettingsCard {
                VStack(spacing: 16) {
                    MarqueeConnectField(label: "Username", text: $username, icon: "person")
                    MarqueeConnectField(label: "Password", text: $password, isSecure: true, icon: "lock")
                }
            }
        }
    }

    private var apiKeySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("API Key").padding(.leading, 4)
            MarqueeSettingsCard {
                VStack(alignment: .leading, spacing: 12) {
                    MarqueeConnectField(label: "Admin API Key", text: $apiKey, isSecure: true,
                                        icon: "key", isEnabled: userChoices.isEmpty)
                    Text("Create a key in your Emby dashboard under Advanced › API Keys. You'll pick which profile to use next.")
                        .font(.marqueeUI(12))
                        .foregroundStyle(marquee.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var discoverySection: some View {
        VStack(spacing: 8) {
            Button {
                Task { await discoverEmbyServers() }
            } label: {
                HStack(spacing: 8) {
                    if isDiscovering {
                        ProgressView().scaleEffect(0.8).tint(marquee.ember)
                    } else {
                        Image(systemName: "magnifyingglass")
                    }
                    Text(isDiscovering ? "Searching…" : "Find Emby Servers")
                        .font(.marqueeUI(15, weight: .medium))
                }
                .foregroundStyle(marquee.text)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .background {
                    MarqueeChrome(
                        shape: .rounded(Marquee.radiusInner),
                        fill: marquee.bgSunken,
                        stroke: marquee.hairline,
                        tint: marquee.bgElevated
                    )
                }
            }
            .buttonStyle(PressableStyle())
            .disabled(isDiscovering || isBusy)

            ForEach(discoveredServers) { server in
                Button {
                    serverURL = server.address
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(server.name)
                            .font(.marqueeUI(15, weight: .medium))
                            .foregroundStyle(marquee.text)
                        Text(server.address)
                            .font(.marqueeUI(12))
                            .foregroundStyle(marquee.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background {
                        MarqueeChrome(
                            shape: .rounded(Marquee.radiusInner),
                            fill: marquee.bgSunken,
                            stroke: marquee.hairline,
                            tint: marquee.bgElevated
                        )
                    }
                }
                .buttonStyle(PressableStyle())
            }
        }
    }

    private var connectCredentialsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Emby Connect").padding(.leading, 4)
            MarqueeSettingsCard {
                VStack(alignment: .leading, spacing: 12) {
                    MarqueeConnectField(label: "Username or Email", text: $username, icon: "person")
                    MarqueeConnectField(label: "Password", text: $password, isSecure: true, icon: "lock")
                    Text("Signs in with your emby.media account and finds servers the admin has linked to you.")
                        .font(.marqueeUI(12))
                        .foregroundStyle(marquee.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var serverPickerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Choose a Server").padding(.leading, 4)
            MarqueeSettingsCard {
                VStack(spacing: 0) {
                    ForEach(serverChoices) { server in
                        Button {
                            Task { await selectConnectServer(server) }
                        } label: {
                            HStack {
                                Image(systemName: "server.rack")
                                    .foregroundStyle(marquee.ember)
                                Text(server.name)
                                    .font(.marqueeUI(15))
                                    .foregroundStyle(marquee.text)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.marqueeUI(12, weight: .semibold))
                                    .foregroundStyle(marquee.textTertiary)
                            }
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isBusy)
                        if server.id != serverChoices.last?.id { MarqueeDivider() }
                    }
                }
            }
        }
    }

    private var userPickerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Choose Profile").padding(.leading, 4)
            MarqueeSettingsCard {
                VStack(spacing: 0) {
                    ForEach(userChoices) { user in
                        Button {
                            Task { await selectUser(user) }
                        } label: {
                            HStack {
                                Image(systemName: "person.crop.circle")
                                    .foregroundStyle(marquee.ember)
                                Text(user.Name ?? "User")
                                    .font(.marqueeUI(15))
                                    .foregroundStyle(marquee.text)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.marqueeUI(12, weight: .semibold))
                                    .foregroundStyle(marquee.textTertiary)
                            }
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isBusy)
                        if user.id != userChoices.last?.id { MarqueeDivider() }
                    }
                }
            }
        }
    }

    private func resetMethodState() {
        errorMessage = nil
        statusMessage = nil
        if let provider = apiKeyProvider { SourceConnector.cancelEmbyAPIKey(provider) }
        apiKeyProvider = nil
        userChoices = []
        connectAuth = nil
        serverChoices = []
    }

    private func connect() async {
        errorMessage = nil
        isBusy = true
        defer { isBusy = false; statusMessage = nil }

        switch authMethod {
        case .password:
            statusMessage = "Connecting…"
            let err = await SourceConnector.connectJellyfinLike(
                type: .emby,
                serverURL: normalizedURL,
                username: username,
                password: password,
                onConnected: onConnected
            )
            if let err { errorMessage = err }

        case .apiKey:
            statusMessage = "Verifying API key…"
            do {
                let result = try await SourceConnector.listEmbyAPIKeyUsers(
                    serverURL: normalizedURL,
                    apiKey: apiKey
                )
                apiKeyProvider = result.provider
                if result.users.count == 1 {
                    SourceConnector.finishEmbyAPIKey(
                        provider: result.provider, apiKey: apiKey,
                        userId: result.users[0].Id, onConnected: onConnected
                    )
                } else {
                    userChoices = result.users
                }
            } catch {
                apiKeyProvider = nil
                errorMessage = "Couldn't verify the API key. Check the URL and key."
            }

        case .connect:
            statusMessage = "Signing in to Emby Connect…"
            do {
                let result = try await SourceConnector.connectEmbyConnect(
                    nameOrEmail: username,
                    password: password
                )
                guard !result.servers.isEmpty else {
                    errorMessage = "No Emby servers are linked to this Connect account. The server admin must link your account first."
                    return
                }
                connectAuth = result.auth
                if result.servers.count == 1 {
                    statusMessage = "Connecting to \(result.servers[0].name)…"
                    if let err = await SourceConnector.finishEmbyConnectServer(
                        auth: result.auth, server: result.servers[0], onConnected: onConnected
                    ) {
                        errorMessage = err
                    }
                } else {
                    serverChoices = result.servers
                }
            } catch {
                errorMessage = "Couldn't sign in to Emby Connect. Check your username/email and password."
            }
        }
    }

    private func selectUser(_ user: JFUserSummary) async {
        guard let provider = apiKeyProvider else { return }
        isBusy = true
        defer { isBusy = false }
        SourceConnector.finishEmbyAPIKey(
            provider: provider, apiKey: apiKey, userId: user.Id, onConnected: onConnected
        )
    }

    private func selectConnectServer(_ server: EmbyConnectService.ConnectServer) async {
        guard let auth = connectAuth else { return }
        errorMessage = nil
        isBusy = true
        statusMessage = "Connecting to \(server.name)…"
        defer { isBusy = false; statusMessage = nil }
        if let err = await SourceConnector.finishEmbyConnectServer(
            auth: auth, server: server, onConnected: onConnected
        ) {
            errorMessage = err
        }
    }

    private func discoverEmbyServers() async {
        errorMessage = nil
        isDiscovering = true
        defer { isDiscovering = false }
        let servers = await EmbyDiscoveryService().discover()
        discoveredServers = servers
        if servers.isEmpty {
            errorMessage = "No Emby servers found on this network."
        }
    }
}
