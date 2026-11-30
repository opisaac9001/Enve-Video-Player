import SwiftUI

struct SiloConnectScreen: View {
    let onConnected: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.marquee) private var marquee

    @State private var scheme: ConnectURLScheme = .https
    @State private var serverURL = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isBusy = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    @State private var pendingProvider: SiloMediaProvider?
    @State private var profiles: [SiloProfile] = []
    @State private var selectedProfile: SiloProfile?
    @State private var pin = ""

    @State private var signInPresenter = WebAuthPresenter()
    @State private var signInProvider: SiloMediaProvider?
    @State private var signInOptions: [SiloAuthProvider] = []
    @State private var showSignInOptions = false

    private var normalizedURL: String {
        scheme.resolvedURL(from: serverURL)
    }

    private var connectDisabled: Bool {
        isBusy ||
        serverURL.trimmingCharacters(in: .whitespaces).isEmpty ||
        username.trimmingCharacters(in: .whitespaces).isEmpty ||
        password.isEmpty
    }

    var body: some View {
        MarqueeSettingsLayout(title: "Silo") {
            MarqueeConnectHeader(asset: "SiloLogo", title: "Silo", tagline: "Connect directly to the native Silo API.")
            if pendingProvider == nil {
                MarqueeConnectServerCard(scheme: $scheme, serverURL: $serverURL, placeholder: "192.168.1.100:8080")
                credentialsSection
            } else {
                profileSection
            }
            if let status = statusMessage { MarqueeConnectStatusBanner(message: status) }
            if let error = errorMessage  { MarqueeConnectErrorBanner(message: error) }
            if pendingProvider == nil {
                MarqueeConnectButton(
                    title: "Connect",
                    isBusy: isBusy,
                    isDisabled: connectDisabled,
                    action: { Task { await connect() } }
                )
                Button {
                    Task { await loadSignInOptions() }
                } label: {
                    Label("Sign in with Single Sign-On", systemImage: "person.badge.key")
                        .font(.marqueeUI(14, weight: .semibold))
                        .foregroundStyle(marquee.ember)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderless)
                .disabled(isBusy || serverURL.trimmingCharacters(in: .whitespaces).isEmpty)
            } else if selectedProfile?.hasPIN == true {
                MarqueeConnectButton(
                    title: "Unlock",
                    isBusy: isBusy,
                    isDisabled: isBusy || pin.isEmpty,
                    action: { Task { await finishSelection() } }
                )
            }
        }
        .navigationTitle("Silo")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Sign in with", isPresented: $showSignInOptions, titleVisibility: .visible) {
            ForEach(signInOptions) { option in
                Button(option.displayName) { Task { await signIn(with: option) } }
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    if let pendingProvider { SourceConnector.cancelSilo(provider: pendingProvider) }
                    dismiss()
                }
                .foregroundStyle(marquee.ember)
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

    private var profileSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Choose a Profile").padding(.leading, 4)
            MarqueeSettingsCard {
                ForEach(Array(profiles.enumerated()), id: \.element.id) { index, profile in
                    if index > 0 { MarqueeDivider() }
                    profileRow(profile)
                }
                if selectedProfile?.hasPIN == true {
                    MarqueeDivider()
                    MarqueeConnectField(
                        label: "Profile PIN",
                        text: $pin,
                        isSecure: true,
                        keyboard: .numberPad,
                        icon: "lock"
                    )
                    .padding(.top, 6)
                }
            }
        }
    }

    private func profileRow(_ profile: SiloProfile) -> some View {
        Button {
            errorMessage = nil
            pin = ""
            selectedProfile = profile
            if !profile.hasPIN {
                Task { await finishSelection() }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: profile.hasPIN ? "lock.circle" : "person.circle")
                    .font(.system(size: Marquee.scaled(22)))
                    .foregroundStyle(selectedProfile == profile ? marquee.ember : marquee.textSecondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name)
                        .font(.marqueeUI(15, weight: .medium))
                        .foregroundStyle(marquee.text)
                    if profile.isPrimary {
                        Text("Primary")
                            .font(.marqueeUI(12))
                            .foregroundStyle(marquee.textSecondary)
                    }
                }
                Spacer()
                if selectedProfile == profile {
                    Image(systemName: "checkmark")
                        .foregroundStyle(marquee.ember)
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
    }

    private func connect() async {
        errorMessage = nil
        isBusy = true
        statusMessage = "Connecting..."
        defer { isBusy = false; statusMessage = nil }
        apply(await SourceConnector.connectSilo(
            serverURL: normalizedURL,
            username: username,
            password: password,
            onConnected: onConnected
        ))
    }

    private func loadSignInOptions() async {
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }
        do {
            let result = try await SourceConnector.siloSignInProviders(serverURL: normalizedURL)
            signInProvider = result.provider
            signInOptions = result.options
            if result.options.count == 1, let only = result.options.first {
                await signIn(with: only)
            } else {
                showSignInOptions = true
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func signIn(with option: SiloAuthProvider) async {
        guard let signInProvider else { return }
        errorMessage = nil
        isBusy = true
        statusMessage = "Waiting for sign-in..."
        defer { isBusy = false; statusMessage = nil }
        apply(await SourceConnector.connectSiloBrowser(
            provider: signInProvider,
            option: option,
            presenter: signInPresenter,
            onConnected: onConnected
        ))
    }

    private func apply(_ outcome: SourceConnector.SiloConnectOutcome) {
        switch outcome {
        case .connected:
            dismiss()
        case .needsProfile(let provider, let list):
            pendingProvider = provider
            profiles = list
        case .failure(let message):
            errorMessage = message
        }
    }

    private func finishSelection() async {
        guard let pendingProvider, let selectedProfile else { return }
        errorMessage = nil
        isBusy = true
        statusMessage = selectedProfile.hasPIN ? "Verifying PIN..." : "Connecting..."
        defer { isBusy = false; statusMessage = nil }
        let err = await SourceConnector.finishSilo(
            provider: pendingProvider,
            profile: selectedProfile,
            pin: selectedProfile.hasPIN ? pin : nil,
            onConnected: onConnected
        )
        if let err {
            errorMessage = err
        } else {
            dismiss()
        }
    }
}
