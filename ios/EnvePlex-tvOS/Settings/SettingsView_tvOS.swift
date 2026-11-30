import SwiftUI

struct SettingsView_tvOS: View {
    let onOpenAddSource: () -> Void

    @State private var auth = AuthViewModel.shared
    @State private var store = ConnectionStore.shared
    @State private var pendingRemoval: ServerConnection?
    @State private var showSignOutConfirmation = false
    @ObservedObject private var theme = ThemeManager.shared
    @Environment(\.hearth) private var hearth
    @StateObject private var settingsVM = SettingsViewModel()
    @State private var pinPromptUser: PlexHomeUser?
    @State private var enteredPin = ""
    @State private var isSwitchingUser = false
    @State private var switchError: String?
    @AppStorage("enveplex.vlcEnabled") private var vlcEnabled = true
    @AppStorage("enveplex.defaultVideoQuality") private var defaultVideoQuality = PlexVideoQuality.auto
    @AppStorage(PlaybackPreferences.preferredAudioKey) private var preferredAudioLanguage = ""
    @AppStorage(PlaybackPreferences.preferredSubtitleKey) private var preferredSubtitleLanguage = ""

    init(onOpenAddSource: @escaping () -> Void = {}) {
        self.onOpenAddSource = onOpenAddSource
    }

    var body: some View {
        TVScreen(title: "Settings") {
            VStack(alignment: .leading, spacing: 36) {
                if PlexAuthStore.shared.isAuthenticated {
                    profileSection
                }

                playbackSection

                appearanceSection

                sourcesSection

                VStack(alignment: .leading, spacing: 24) {
                    Button {
                        onOpenAddSource()
                    } label: {
                        settingsActionLabel("Add a source", systemImage: "plus.circle")
                    }
                    .buttonStyle(.card)

                    if auth.state.isPlexSignedIn {
                        Button(role: .destructive) {
                            showSignOutConfirmation = true
                        } label: {
                            settingsActionLabel("Sign out of Plex", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                        .buttonStyle(.card)
                    }
                }
                .settingsFocusRow()
            }
            .frame(maxWidth: 1200, alignment: .leading)
        }
        .confirmationDialog(
            "Remove Source",
            isPresented: .init(
                get: { pendingRemoval != nil },
                set: { if !$0 { pendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(pendingRemoval?.type == .plex ? "Sign Out of Plex" : "Remove Source", role: .destructive) {
                if let pendingRemoval { store.remove(pendingRemoval) }
                pendingRemoval = nil
            }
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
        } message: {
            Text(pendingRemoval?.type == .plex
                 ? "This signs you out of Plex and removes every Plex server from Enve Video Player."
                 : "This removes the source and its saved credentials.")
        }
        .confirmationDialog(
            "Sign Out of Plex",
            isPresented: $showSignOutConfirmation,
            titleVisibility: .visible
        ) {
            Button("Sign Out", role: .destructive) { auth.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You'll need to sign in again to use Plex on this Apple TV.")
        }
        .alert("Enter PIN", isPresented: .init(
            get: { pinPromptUser != nil },
            set: { if !$0 { pinPromptUser = nil; enteredPin = "" } }
        )) {
            SecureField("PIN", text: $enteredPin)
            Button("Switch") {
                guard let user = pinPromptUser else { return }
                Task { await switchToUser(user, pin: enteredPin) }
            }
            .disabled(enteredPin.isEmpty)
            Button("Cancel", role: .cancel) { pinPromptUser = nil; enteredPin = "" }
        } message: {
            Text("Enter the PIN for \(pinPromptUser?.title ?? "this profile").")
        }
        .task {
            if PlexAuthStore.shared.isAuthenticated {
                await settingsVM.loadUsers()
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(.title2, design: .serif).weight(.semibold))
            .foregroundStyle(hearth.text)
    }

    @ViewBuilder
    private var profileSection: some View {
        if !settingsVM.homeUsers.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                sectionTitle("Plex Profile")
                if let switchError {
                    Text(switchError)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 18) {
                        ForEach(settingsVM.homeUsers) { user in
                            Button {
                                if user.id == settingsVM.activeProfileID {
                                    return
                                } else if user.hasPin {
                                    pinPromptUser = user
                                } else {
                                    Task { await switchToUser(user, pin: nil) }
                                }
                            } label: {
                                profileCard(user)
                            }
                            .buttonStyle(.card)
                            .disabled(isSwitchingUser)
                        }
                    }
                    .padding(.vertical, 8)
                }
                .settingsFocusRow()
            }
        }
    }

    private func profileCard(_ user: PlexHomeUser) -> some View {
        PlexProfileCard_tvOS(
            user: user,
            isCurrent: user.id == settingsVM.activeProfileID
        )
    }

    private func switchToUser(_ user: PlexHomeUser, pin: String?) async {
        isSwitchingUser = true
        switchError = nil
        do {
            try await settingsVM.switchToUser(user, pin: pin)
            await HomeViewModel.shared.load()
        } catch {
            switchError = error.localizedDescription
        }
        isSwitchingUser = false
        pinPromptUser = nil
        enteredPin = ""
    }

    private var playbackSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("Playback")

            HStack(spacing: 14) {
                Menu {
                    ForEach(PlexVideoQuality.allCases) { quality in
                        Button {
                            defaultVideoQuality = quality
                        } label: {
                            if defaultVideoQuality == quality { Label(quality.label, systemImage: "checkmark") }
                            else { Text(quality.label) }
                        }
                    }
                } label: {
                    playbackControlLabel(icon: "dial.high", title: "Quality", value: defaultVideoQuality.label)
                }
                .buttonStyle(.enveSecondary)
                .accessibilityIdentifier("settings.playback.quality")

                Menu {
                    ForEach(PlaybackPreferences.languageOptions, id: \.value) { option in
                        Button {
                            preferredAudioLanguage = option.value
                        } label: {
                            if preferredAudioLanguage == option.value { Label(option.label, systemImage: "checkmark") }
                            else { Text(option.label) }
                        }
                    }
                } label: {
                    playbackControlLabel(icon: "waveform", title: "Audio", value: languageLabel(preferredAudioLanguage))
                }
                .buttonStyle(.enveSecondary)
                .accessibilityIdentifier("settings.playback.audio")

                Menu {
                    ForEach(PlaybackPreferences.languageOptions, id: \.value) { option in
                        Button {
                            preferredSubtitleLanguage = option.value
                        } label: {
                            if preferredSubtitleLanguage == option.value { Label(option.label, systemImage: "checkmark") }
                            else { Text(option.label) }
                        }
                    }
                } label: {
                    playbackControlLabel(icon: "captions.bubble", title: "Subtitles", value: languageLabel(preferredSubtitleLanguage))
                }
                .buttonStyle(.enveSecondary)
                .accessibilityIdentifier("settings.playback.subtitles")

                Button {
                    vlcEnabled.toggle()
                } label: {
                    playbackControlLabel(icon: "film.stack", title: "VLC Engine", value: vlcEnabled ? "On" : "Off")
                }
                .buttonStyle(.enveSecondary)
                .accessibilityIdentifier("settings.playback.vlc")
            }
            .settingsFocusRow()

            Text("VLC plays containers AVKit can't (MKV, AVI) without transcoding. Preferred languages pre-select matching tracks when playback starts.")
                .font(.caption)
                .foregroundStyle(hearth.textSecondary)
                .frame(maxWidth: 1000, alignment: .leading)
        }
    }

    private func playbackControlLabel(icon: String, title: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .medium))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.headline)
                    .lineLimit(1)
            }
        }
        .frame(minWidth: 150, alignment: .leading)
    }

    private func languageLabel(_ value: String) -> String {
        PlaybackPreferences.languageOptions.first(where: { $0.value == value })?.label ?? "Auto"
    }

    private func settingsActionLabel(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.headline)
            .padding(.horizontal, 30)
            .padding(.vertical, 18)
            .frame(width: 560, alignment: .leading)
    }

    private let accentPresets: [String] = [
        "#F5921A", "#EF4444", "#A855F7", "#3B82F6",
        "#22C55E", "#EC4899", "#14B8A6", "#F59E0B"
    ]
    private let accentColumns = Array(repeating: GridItem(.flexible(), spacing: 18), count: 4)

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("Theme")
            LazyVGrid(columns: accentColumns, spacing: 18) {
                ForEach(ThemeManager.AppTheme.allCases) { appTheme in
                    Button {
                        theme.selectedTheme = appTheme
                    } label: {
                        themeCard(appTheme, isSelected: theme.selectedTheme == appTheme)
                    }
                    .buttonStyle(.card)
                }
            }
            .settingsFocusRow()
            .padding(.bottom, 12)

            sectionTitle("Accent Color")
            LazyVGrid(columns: accentColumns, spacing: 18) {
                ForEach(accentPresets, id: \.self) { hex in
                    let isSelected = theme.currentThemeHex.caseInsensitiveCompare(hex) == .orderedSame
                    Button {
                        theme.updateThemeColorHex(hex)
                    } label: {
                        accentCard(hex: hex, isSelected: isSelected)
                    }
                    .buttonStyle(.card)
                }
            }
            .settingsFocusRow()
            .padding(.vertical, 4)
        }
    }

    private func themeCard(_ appTheme: ThemeManager.AppTheme, isSelected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(themePreviewGradient(appTheme))
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(hearth.outline, lineWidth: 2)
                    }
                    .frame(height: 56)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(hearth.readableOnEmber, hearth.ember)
                        .padding(12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }

            Text(appTheme.rawValue)
                .font(.headline)
                .foregroundStyle(hearth.text)
                .lineLimit(1)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .leading)
        .enveGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay { selectionEdge(isSelected) }
    }

    private func selectionEdge(_ isSelected: Bool) -> some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .stroke(hearth.ember, lineWidth: 3)
            .opacity(isSelected ? 1 : 0)
    }

    private func themePreviewGradient(_ appTheme: ThemeManager.AppTheme) -> LinearGradient {
        let paper = HearthTokens.paper(ember: hearth.ember)
        let ink = HearthTokens.ink(ember: hearth.ember)
        switch appTheme {
        case .system:
            return LinearGradient(colors: [paper.bg, ink.bg], startPoint: .leading, endPoint: .trailing)
        case .light:
            return LinearGradient(colors: [paper.bgElevated, paper.bgSunken], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .dark:
            return LinearGradient(colors: [ink.bgElevated, ink.bg], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .oled:
            return LinearGradient(colors: [.black, Color(white: 0.02)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private func accentCard(hex: String, isSelected: Bool) -> some View {
        let swatch = Color(hex: hex) ?? .gray
        return VStack(alignment: .leading, spacing: 14) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(swatch)
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(hearth.outline, lineWidth: 2)
                }
                .frame(height: 56)
                .overlay(alignment: .trailing) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(HearthTokens.readableForeground(on: swatch), hearth.outline.opacity(0.35))
                            .padding(.trailing, 12)
                    }
                }

            Text(accentName(hex: hex))
                .font(.headline)
                .foregroundStyle(hearth.text)
                .lineLimit(1)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .leading)
        .enveGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay { selectionEdge(isSelected) }
    }

    private func accentName(hex: String) -> String {
        switch hex.uppercased() {
        case "#F5921A": return "Orange"
        case "#EF4444": return "Red"
        case "#A855F7": return "Violet"
        case "#3B82F6": return "Blue"
        case "#22C55E": return "Green"
        case "#EC4899": return "Pink"
        case "#14B8A6": return "Teal"
        case "#F59E0B": return "Amber"
        default: return hex
        }
    }

    @ViewBuilder
    private var sourcesSection: some View {
        let connections = store.allConnections
        if !connections.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                sectionTitle("Connected Sources")
                ForEach(connections) { connection in
                    HStack(spacing: 20) {
                        Image(systemName: connection.type.systemImage)
                            .font(.title2)
                            .foregroundStyle(hearth.ember)
                            .frame(width: 44)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(connection.name)
                                .font(.headline)
                                .foregroundStyle(hearth.text)
                            Text(connection.type.displayName)
                                .font(.caption)
                                .foregroundStyle(hearth.textSecondary)
                        }
                        Spacer()
                        if let backend = editableBackend(for: connection) {
                            NavigationLink {
                                ServerLoginForm_tvOS(backend: backend, connection: connection)
                            } label: {
                                Label("Edit", systemImage: "pencil")
                            }
                            .buttonStyle(.enveSecondary)
                        }
                        Button(role: .destructive) {
                            pendingRemoval = connection
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                        .buttonStyle(.enveSecondary)
                    }
                    .padding(20)
                    .enveGlass(in: RoundedRectangle(cornerRadius: 14))
                    .settingsFocusRow()
                }
            }
        }
    }

    private func editableBackend(for connection: ServerConnection) -> TVBackend? {
        TVBackend.allCases.first { $0.providerType == connection.type }
    }
}

private extension View {
    func settingsFocusRow() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()
    }
}

private extension AuthViewModel.State {
    var isPlexSignedIn: Bool {
        PlexAuthStore.shared.isAuthenticated
    }
}
