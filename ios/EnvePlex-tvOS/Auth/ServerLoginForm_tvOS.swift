import SwiftUI

struct ServerLoginForm_tvOS: View {
    let backend: TVBackend
    var connection: ServerConnection? = nil

    @Environment(\.dismiss) private var dismiss

    enum Method: Hashable { case saved, usernamePassword, token, quickConnect }

    private enum TestStatus: Equatable {
        case testing
        case passed(String)
        case failed(String)
    }

    @State private var didPrepare = false
    @State private var method: Method = .usernamePassword
    @State private var displayName = ""
    @State private var serverURL = ""
    @State private var username = ""
    @State private var password = ""
    @State private var token = ""
    @State private var isBusy = false
    @State private var connectionTask: Task<Void, Never>?
    @State private var errorMessage: String?
    @State private var testStatus: TestStatus?
    @State private var hasSavedSession = false
    @State private var savedFileMethod: Method?

    @State private var siloProvider: SiloMediaProvider?
    @State private var siloProfiles: [SiloProfile] = []
    @State private var siloSelectedProfile: SiloProfile?
    @State private var siloPIN = ""

    private var isEditing: Bool { connection != nil }
    private var isFileSource: Bool { backend.providerType.isFileBrowser }
    private var isTesting: Bool { testStatus == .testing }
    private var isWorking: Bool { isBusy || isTesting }

    private var availableMethods: [Method] {
        var methods: [Method] = hasSavedSession ? [.saved] : []
        if !backend.defaultsToToken { methods.append(.usernamePassword) }
        if backend.supportsToken { methods.append(.token) }
        if backend.supportsQuickConnect { methods.append(.quickConnect) }
        return methods
    }

    private var normalizedURL: String {
        if let preset = backend.presetURL { return preset }
        return ServerURLNormalizer.normalizedString(rawURL: serverURL, providerType: backend.providerType) ?? ""
    }

    private var trimmedUsername: String { username.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedToken: String { token.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var usesSavedFileSecret: Bool {
        guard isFileSource, isEditing, method == savedFileMethod else { return false }
        switch method {
        case .usernamePassword: return password.isEmpty
        case .token: return trimmedToken.isEmpty
        case .saved, .quickConnect: return false
        }
    }

    private var credentialsReady: Bool {
        guard !normalizedURL.isEmpty else { return false }
        switch method {
        case .saved, .quickConnect:
            return true
        case .usernamePassword:
            guard !trimmedUsername.isEmpty else { return false }
            return backend == .jellyfin || backend == .emby || usesSavedFileSecret || !password.isEmpty
        case .token:
            return usesSavedFileSecret || !trimmedToken.isEmpty
        }
    }

    private var stagedAuth: SourceConnector.StagedAuth {
        switch method {
        case .saved, .quickConnect: return .saved
        case .usernamePassword: return usesSavedFileSecret ? .saved : .password(password)
        case .token: return usesSavedFileSecret ? .saved : .accessToken(trimmedToken)
        }
    }

    private var draft: ServerConnection {
        var draft = connection ?? ServerConnection(name: "", url: "", type: backend.providerType)
        draft.name = resolvedName
        draft.url = normalizedURL
        switch method {
        case .usernamePassword: draft.username = trimmedUsername
        case .token: draft.username = nil
        case .saved, .quickConnect: break
        }
        return draft
    }

    private var testInputs: [String] {
        ["\(method)", displayName, serverURL, username, password, token]
    }

    var body: some View {
        ZStack {
            DynamicBackground_tvOS()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if siloProvider == nil {
                        Group {
                            if availableMethods.count > 1 { methodPicker }
                            serverSection
                            credentialSection
                        }
                        .disabled(isWorking)
                    } else {
                        siloProfileSection
                    }
                    if let errorMessage { banner(errorMessage, isError: true) }
                    if siloProvider == nil {
                        testBanner
                        actionButtons
                    } else {
                        siloProfileActionButton
                    }
                }
                .frame(maxWidth: 1180)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 78)
                .padding(.top, 32)
                .padding(.bottom, 150)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear(perform: prepare)
        .onChange(of: testInputs) { _, _ in
            if !isTesting { testStatus = nil }
        }
        .onDisappear { connectionTask?.cancel() }
        .onExitCommand {
            connectionTask?.cancel()
            if siloProvider != nil { abandonSiloProfiles() } else { dismiss() }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(providerTint.opacity(0.16))
                    .frame(width: 76, height: 76)
                providerIcon(size: 42)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(isEditing ? "Edit \(backend.displayName)" : backend.displayName)
                    .font(.hearthDisplay(42))
                Text(headerDescription)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 780, alignment: .leading)
            }
        }
    }

    private var methodPicker: some View {
        group("Sign-in method") {
            HStack(spacing: 14) {
                ForEach(availableMethods, id: \.self) { m in
                    Button {
                        method = m
                        errorMessage = nil
                    } label: {
                        Text(label(for: m))
                            .font(.body.weight(method == m ? .bold : .regular))
                            .frame(minWidth: 150)
                    }
                    .buttonStyle(method == m ? .envePrimary : .enveSecondary)
                }
            }
        }
    }

    @ViewBuilder
    private var serverSection: some View {
        group("Server") {
            VStack(spacing: 16) {
                formField("Display name (optional)", text: $displayName, systemImage: "textformat")
                if let preset = backend.presetURL {
                    HStack {
                        Label("Server URL", systemImage: "link")
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 20)
                        Text(preset)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.trailing)
                    }
                    .font(.body)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 22)
                    .background(formSurface)
                } else {
                    formField("Server URL (e.g. 192.168.1.10:8096)", text: $serverURL, systemImage: "link")
                        .keyboardType(.URL)
                }
            }
        }
    }

    @ViewBuilder
    private var credentialSection: some View {
        switch method {
        case .saved:
            group("Saved sign-in") {
                Text(savedSessionDescription)
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
        case .usernamePassword:
            group("Credentials") {
                VStack(alignment: .leading, spacing: 16) {
                    formField(backend.usernameLabel, text: $username, systemImage: "person")
                    secureFormField(secretPlaceholder(backend.passwordLabel), text: $password, systemImage: "lock")
                    if isEditing, backend == .silo {
                        caption("Signing in again lets you pick the profile to use.")
                    }
                }
            }
        case .token:
            group(backend.tokenLabel) {
                VStack(alignment: .leading, spacing: 10) {
                    formField(secretPlaceholder(backend.tokenLabel), text: $token, systemImage: "key")
                    if backend == .jellyfin || backend == .emby {
                        caption("Use a personal access token from your account — not a server-wide API key.")
                    }
                }
            }
        case .quickConnect:
            group("Quick Connect") {
                Text("Quick Connect signs you in without a password — you'll get a code to approve in your \(backend.displayName) account.")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var testBanner: some View {
        switch testStatus {
        case .passed(let message): banner(message, isError: false)
        case .failed(let message): banner(message, isError: true)
        case .testing, nil: EmptyView()
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 18) {
            Button {
                connectionTask = Task { await runTest() }
            } label: {
                HStack(spacing: 10) {
                    if isTesting { ProgressView().controlSize(.small) }
                    Text(isTesting ? "Testing…" : (method == .quickConnect ? "Test Server" : "Test Connection"))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
            .buttonStyle(.enveSecondary)
            .disabled(isWorking || !credentialsReady)

            primaryAction
        }
        .frame(maxWidth: .infinity)
        .focusSection()
    }

    @ViewBuilder
    private var primaryAction: some View {
        if method == .quickConnect {
            NavigationLink {
                QuickConnectView_tvOS(
                    backend: backend,
                    serverURL: normalizedURL,
                    name: resolvedName,
                    replacing: connection,
                    onConnected: { dismiss() }
                )
            } label: {
                Label("Start Quick Connect", systemImage: "qrcode")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.envePrimary)
            .disabled(isWorking || normalizedURL.isEmpty)
        } else {
            Button {
                connectionTask = Task { await submit() }
            } label: {
                HStack(spacing: 10) {
                    if isBusy { ProgressView().controlSize(.small) }
                    Text(primaryTitle)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
            .buttonStyle(.envePrimary)
            .disabled(isWorking || !credentialsReady)
        }
    }

    private var primaryTitle: String {
        switch (isEditing, isBusy) {
        case (true, true): return "Saving…"
        case (true, false): return "Save Changes"
        case (false, true): return "Connecting…"
        case (false, false): return "Connect"
        }
    }

    private var siloProfileSection: some View {
        group("Choose a Profile") {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(siloProfiles) { profile in
                    Button {
                        errorMessage = nil
                        siloPIN = ""
                        siloSelectedProfile = profile
                        if !profile.hasPIN {
                            connectionTask = Task { await finishSiloProfile() }
                        }
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: profile.hasPIN ? "lock.circle" : "person.circle")
                            Text(profile.name)
                            if profile.isPrimary {
                                Text("Primary")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if siloSelectedProfile == profile {
                                Image(systemName: "checkmark")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(siloSelectedProfile == profile ? .envePrimary : .enveSecondary)
                    .disabled(isBusy)
                }
                if siloSelectedProfile?.hasPIN == true {
                    secureFormField("Profile PIN", text: $siloPIN, systemImage: "lock")
                }
            }
        }
    }

    @ViewBuilder
    private var siloProfileActionButton: some View {
        if siloSelectedProfile?.hasPIN == true {
            Button {
                connectionTask = Task { await finishSiloProfile() }
            } label: {
                HStack(spacing: 10) {
                    if isBusy { ProgressView().controlSize(.small) }
                    Text(isBusy ? "Verifying…" : "Unlock")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
            .buttonStyle(.envePrimary)
            .disabled(isBusy || siloPIN.isEmpty)
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .enveGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(.white.opacity(0.06), lineWidth: 1)
                }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
    }

    private func banner(_ message: String, isError: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
            Text(message)
        }
        .font(.body)
        .foregroundStyle(isError ? .red : .green)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((isError ? Color.red : Color.green).opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
    }

    private func formField(_ title: String, text: Binding<String>, systemImage: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 28)
            TextField(title, text: text)
                .textFieldStyle(.plain)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.body)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .background(formSurface)
    }

    private func secureFormField(_ title: String, text: Binding<String>, systemImage: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 28)
            SecureField(title, text: text)
                .textFieldStyle(.plain)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.body)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .background(formSurface)
    }

    private var formSurface: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(.white.opacity(0.07))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(.white.opacity(0.05), lineWidth: 1)
            }
    }

    private func label(for method: Method) -> String {
        switch method {
        case .saved: return "Saved Sign-in"
        case .usernamePassword: return "Password"
        case .token: return (backend == .jellyfin || backend == .emby) ? "Access Token" : "Token"
        case .quickConnect: return "Quick Connect"
        }
    }

    private func secretPlaceholder(_ label: String) -> String {
        isFileSource && isEditing && method == savedFileMethod ? "\(label) (leave blank to keep saved)" : label
    }

    private var savedSessionDescription: String {
        let account = connection?.username.map { " as \($0)" } ?? ""
        if backend == .silo, let profile = connection?.providerData?["profileName"] {
            return "Keeps the saved session\(account) and the \(profile) profile. Change the name or address, then test or save."
        }
        return "Keeps the saved session\(account). Change the name or address, then test or save."
    }

    private var resolvedName: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { return trimmed }
        if let connection { return connection.name }
        switch backend {
        case .jellyfin, .emby, .silo:
            return "\(backend.displayName) — \(URL(string: normalizedURL)?.host ?? normalizedURL)"
        case .webdav, .torbox, .premiumize:
            return backend.displayName
        }
    }

    private var headerDescription: String {
        if isEditing {
            return "Update the name or address, or sign in again. Nothing changes until you save."
        }
        switch backend {
        case .jellyfin:
            return "Use your server URL and sign in with a password, a personal access token, or Quick Connect."
        case .emby:
            return "Use your server URL and sign in with a password or a personal access token."
        case .silo:
            return "Enter your Silo server URL and account credentials."
        case .webdav:
            return "Enter the WebDAV endpoint and the credentials or token your provider issued."
        case .torbox:
            return "Use your TorBox email and password against the hosted WebDAV endpoint."
        case .premiumize:
            return "Use your Premiumize customer ID and API key or PIN."
        }
    }

    private var providerTint: Color {
        switch backend.providerType {
        case .plex: return Color(red: 0.96, green: 0.57, blue: 0.10)
        case .silo: return Color(red: 0.18, green: 0.62, blue: 0.72)
        case .jellyfin: return Color(red: 0.47, green: 0.36, blue: 0.78)
        case .emby: return Color(red: 0.32, green: 0.71, blue: 0.36)
        case .premiumize: return Color(red: 0.90, green: 0.18, blue: 0.18)
        case .torbox: return Color(red: 0.20, green: 0.55, blue: 0.95)
        case .webdav: return Color(red: 0.30, green: 0.64, blue: 0.78)
        case .local: return Color(red: 0.25, green: 0.55, blue: 0.95)
        }
    }

    private func providerIcon(size: CGFloat) -> some View {
        Image(systemName: backend.systemImage)
            .font(.system(size: size * 0.72, weight: .medium))
            .foregroundStyle(providerTint)
            .frame(width: size, height: size)
    }

    private func prepare() {
        guard !didPrepare else { return }
        didPrepare = true
        if let connection {
            displayName = connection.name
            serverURL = connection.url
            username = connection.username ?? ""
            let store = ConnectionStore.shared
            switch backend {
            case .jellyfin, .emby:
                hasSavedSession = store.token(for: connection) != nil && !(connection.userId ?? "").isEmpty
            case .silo:
                hasSavedSession = store.token(for: connection) != nil
                    && !(connection.providerData?["profileId"] ?? "").isEmpty
            case .webdav, .torbox, .premiumize:
                if store.token(for: connection) != nil {
                    savedFileMethod = .token
                } else if store.password(for: connection) != nil {
                    savedFileMethod = .usernamePassword
                }
            }
        }
        let preferred: Method? = hasSavedSession ? .saved : savedFileMethod
        if let preferred, availableMethods.contains(preferred) {
            method = preferred
        } else {
            method = availableMethods.first ?? .usernamePassword
        }
    }

    @MainActor
    private func runTest() async {
        let inputs = testInputs
        errorMessage = nil
        testStatus = .testing
        let err: String?
        let success: String
        if method == .quickConnect {
            err = await SourceConnector.probeJellyfinQuickConnect(serverURL: normalizedURL)
            success = "Server reachable and Quick Connect is on. Your account is verified when you approve the code."
        } else {
            err = await SourceConnector.testSource(draft, original: connection, auth: stagedAuth)
            if backend == .silo, case .password = stagedAuth {
                success = "Account verified. You'll choose a profile when you connect."
            } else {
                success = isFileSource ? "Connection verified." : "Signed in and loaded your libraries."
            }
        }
        guard !Task.isCancelled, inputs == testInputs else {
            testStatus = nil
            return
        }
        testStatus = err.map(TestStatus.failed) ?? .passed(success)
    }

    @MainActor
    private func submit() async {
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }

        let err: String?
        if backend == .silo, method == .usernamePassword {
            switch await SourceConnector.connectSilo(
                serverURL: normalizedURL,
                username: trimmedUsername,
                password: password,
                name: resolvedName,
                replacing: connection,
                onConnected: {}
            ) {
            case .connected:
                err = nil
            case .needsProfile(let provider, let profiles):
                siloProvider = provider
                siloProfiles = profiles
                return
            case .failure(let message):
                err = message
            }
        } else {
            err = await SourceConnector.saveSource(draft, original: connection, auth: stagedAuth, onConnected: {})
        }

        guard !Task.isCancelled else { return }
        if let err {
            errorMessage = err
        } else {
            dismiss()
        }
    }

    @MainActor
    private func finishSiloProfile() async {
        guard let siloProvider, let profile = siloSelectedProfile else { return }
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }
        let err = await SourceConnector.finishSilo(
            provider: siloProvider,
            profile: profile,
            pin: profile.hasPIN ? siloPIN : nil,
            replacing: connection,
            onConnected: {}
        )
        guard !Task.isCancelled else { return }
        if let err {
            errorMessage = err
        } else {
            dismiss()
        }
    }

    private func abandonSiloProfiles() {
        guard let siloProvider else { return }
        SourceConnector.cancelSilo(provider: siloProvider)
        self.siloProvider = nil
        siloProfiles = []
        siloSelectedProfile = nil
        siloPIN = ""
        errorMessage = nil
    }
}
