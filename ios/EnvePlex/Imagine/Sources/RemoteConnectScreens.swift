import SwiftUI
import UniformTypeIdentifiers

// MARK: - WebDAV (unified — covers Generic WebDAV, TorBox, and Premiumize)

struct WebDAVConnectScreen: View {
    let onConnected: () -> Void
    var initialPreset: WebDAVPreset = .generic

    @Environment(\.dismiss) private var dismiss
    @Environment(\.marquee) private var marquee

    @State private var preset: WebDAVPreset = .generic
    @State private var authMethod: WebDAVAuthMethod = .usernamePassword
    @State private var scheme: ConnectURLScheme = .https
    @State private var serverURL = ""
    @State private var connectionName = ""
    @State private var username = ""
    @State private var password = ""
    @State private var token = ""
    @State private var isBusy = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    private var resolvedServerURL: String {
        if let fixed = preset.resolvedURL { return fixed }
        return scheme.resolvedURL(from: serverURL)
    }

    private var resolvedName: String {
        let n = connectionName.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? (preset.suggestedName ?? "WebDAV") : n
    }

    private var urlPlaceholder: String {
        if let fixed = preset.resolvedURL {
            return fixed
                .replacingOccurrences(of: "https://", with: "")
                .replacingOccurrences(of: "http://", with: "")
        }
        return "192.168.1.100"
    }

    private var connectDisabled: Bool {
        if isBusy { return true }
        if resolvedServerURL.isEmpty { return true }
        switch authMethod {
        case .usernamePassword:
            return username.trimmingCharacters(in: .whitespaces).isEmpty ||
                   password.trimmingCharacters(in: .whitespaces).isEmpty
        case .token:
            return token.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    var body: some View {
        MarqueeSettingsLayout(title: "Connect to WebDAV") {
            MarqueeConnectHeader(glyph: "globe", title: "WebDAV", tagline: "Connect to a WebDAV server or cloud service.")
            MarqueeWebDAVPresetCard(preset: $preset)
                .onChange(of: preset) { _, newPreset in applyPreset(newPreset) }
            MarqueeWebDAVServerCard(
                scheme: $scheme,
                serverURL: $serverURL,
                connectionName: $connectionName,
                placeholder: urlPlaceholder,
                isURLEditable: preset.resolvedURL == nil
            )
            MarqueeAuthMethodPicker(method: $authMethod)
            credentialsSection
            if let status = statusMessage { MarqueeConnectStatusBanner(message: status) }
            if let error = errorMessage  { MarqueeConnectErrorBanner(message: error) }
            MarqueeConnectButton(
                title: "Connect",
                isBusy: isBusy,
                isDisabled: connectDisabled,
                action: { Task { await connect() } }
            )
        }
        .navigationTitle("Connect to WebDAV")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
                    .foregroundStyle(marquee.ember)
            }
        }
        .onAppear {
            applyPreset(initialPreset)
            preset = initialPreset
        }
    }

    @ViewBuilder
    private var credentialsSection: some View {
        switch authMethod {
        case .usernamePassword:
            VStack(alignment: .leading, spacing: 10) {
                Overline("Credentials").padding(.leading, 4)
                MarqueeSettingsCard {
                    VStack(spacing: 16) {
                        MarqueeConnectField(label: preset.usernameLabel, text: $username, icon: "person")
                        MarqueeConnectField(label: preset.passwordLabel, text: $password, isSecure: true, icon: "lock")
                    }
                }
            }
        case .token:
            VStack(alignment: .leading, spacing: 10) {
                Overline("Token").padding(.leading, 4)
                MarqueeSettingsCard {
                    MarqueeConnectField(label: "API Token", text: $token, isSecure: true, icon: "key")
                }
            }
        }
    }

    private func applyPreset(_ newPreset: WebDAVPreset) {
        authMethod = newPreset.preferredAuthMethod
        connectionName = newPreset.suggestedName ?? ""
        serverURL = ""
        username = ""
        password = ""
        token = ""
        errorMessage = nil
        statusMessage = nil
    }

    private var providerType: ProviderType {
        switch preset {
        case .generic:    return .webdav
        case .torbox:     return .torbox
        case .premiumize: return .premiumize
        }
    }

    private func connect() async {
        errorMessage = nil
        isBusy = true
        statusMessage = "Connecting…"
        defer { isBusy = false; statusMessage = nil }
        let err: String?
        switch authMethod {
        case .token:
            err = await SourceConnector.connectTokenBased(
                type: providerType,
                name: resolvedName,
                url: resolvedServerURL,
                token: token,
                onConnected: onConnected
            )
        case .usernamePassword:
            err = await SourceConnector.connectWebDAVLike(
                type: providerType,
                name: resolvedName,
                serverURL: resolvedServerURL,
                username: username,
                password: password,
                onConnected: onConnected
            )
        }
        if let err { errorMessage = err }
    }
}

// MARK: - Local files

struct LocalSourceScreen: View {
    let onConnected: () -> Void

    @Environment(\.marquee) private var marquee

    @State private var showImporter = false
    @State private var statusText: String?

    var body: some View {
        ZStack {
            marquee.bg.ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "folder")
                    .font(.system(size: Marquee.scaled(52)))
                    .foregroundStyle(marquee.ember)
                Text("On This Device")
                    .font(.marqueeDisplay(24))
                    .foregroundStyle(marquee.text)
                Text("Import video files from the Files app. They'll appear in your library and play offline.")
                    .font(.marqueeUI(14))
                    .foregroundStyle(marquee.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                EmberButton(title: "Import Video Files", systemImage: "square.and.arrow.down") {
                    showImporter = true
                }

                if let statusText {
                    Text(statusText)
                        .font(.marqueeUI(12))
                        .foregroundStyle(marquee.textSecondary)
                }
            }
        }
        .navigationTitle("On This Device")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie, .video],
            allowsMultipleSelection: true
        ) { result in
            handleImport(result)
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            let summary = LocalLibraryStore.shared.importFiles(urls)
            statusText = summary.statusText
            if summary.changedCount > 0 {
                LocalLibraryStore.shared.ensureConnection()
                AuthViewModel.shared.refresh()
                onConnected()
            }
        case .failure(let error):
            statusText = error.localizedDescription
        }
    }
}
