import SwiftUI

struct PlexProfilePickerView_tvOS: View {
    let onComplete: () -> Void

    @StateObject private var vm = SettingsViewModel()
    @State private var pinPromptUser: PlexHomeUser?
    @State private var enteredPin = ""
    @State private var switchingUserID: String?
    @State private var showLoadingFallback = false
    @FocusState private var focusedProfileID: String?

    @Environment(\.hearth) private var hearth

    var body: some View {
        ZStack {
            DynamicBackground_tvOS()

            VStack(spacing: 42) {
                VStack(spacing: 10) {
                    Overline_tvOS("PLEX HOME", color: hearth.ember)
                    Text("Who’s watching?")
                        .font(.hearthDisplay(58))
                        .foregroundStyle(hearth.text)
                    Text("Choose a profile to keep recommendations and watch progress separate.")
                        .font(.title3)
                        .foregroundStyle(hearth.textSecondary)
                }

                if let errorText = vm.errorText, !vm.homeUsers.isEmpty {
                    Text(errorText)
                        .font(.callout)
                        .foregroundStyle(.red)
                }

                content
                    .frame(maxWidth: 1460)
            }
            .padding(.horizontal, 72)
            .padding(.vertical, 64)

            if switchingUserID != nil {
                Color.black.opacity(0.42).ignoresSafeArea()
                ProgressView("Switching profile…")
                    .font(.title3)
                    .controlSize(.large)
            }
        }
        .task { await loadProfiles() }
        .alert("Enter Profile PIN", isPresented: .init(
            get: { pinPromptUser != nil },
            set: { if !$0 { resetPINPrompt() } }
        )) {
            SecureField("PIN", text: $enteredPin)
            Button("Continue") {
                guard let user = pinPromptUser else { return }
                Task { await switchToUser(user, pin: enteredPin) }
            }
            .disabled(enteredPin.isEmpty)
            Button("Cancel", role: .cancel) { resetPINPrompt() }
        } message: {
            Text("Enter the PIN for \(pinPromptUser?.title ?? "this profile").")
        }
    }

    @ViewBuilder
    private var content: some View {
        if vm.isLoadingUsers {
            VStack(spacing: 24) {
                ProgressView()
                    .controlSize(.large)
                if showLoadingFallback {
                    Button("Continue as \(vm.activeProfileName)") {
                        onComplete()
                    }
                    .buttonStyle(.bordered)
                }
            }
            .frame(height: 250)
        } else if vm.homeUsers.isEmpty {
            unavailableState
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 28) {
                    ForEach(vm.homeUsers) { user in
                        Button {
                            choose(user)
                        } label: {
                            PlexProfileCard_tvOS(
                                user: user,
                                isCurrent: user.id == vm.activeProfileID
                            )
                        }
                        .buttonStyle(.card)
                        .focused($focusedProfileID, equals: user.id)
                        .disabled(switchingUserID != nil)
                        .onAppear {
                            guard user.id == preferredProfileID else { return }
                            Task { @MainActor in
                                await Task.yield()
                                focusedProfileID = user.id
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 20)
            }
            .focusSection()
        }
    }

    private var unavailableState: some View {
        VStack(spacing: 22) {
            Image(systemName: "person.2.slash")
                .font(.system(size: 56))
                .foregroundStyle(hearth.textSecondary)
            Text(vm.errorText ?? "Plex profiles aren’t available right now.")
                .font(.title3)
                .foregroundStyle(hearth.textSecondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 16) {
                Button("Try Again") {
                    Task { await loadProfiles() }
                }
                .buttonStyle(.borderedProminent)

                Button("Continue as \(vm.activeProfileName)") {
                    onComplete()
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: 760)
        .padding(42)
        .enveGlass(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func loadProfiles() async {
        showLoadingFallback = false
        let fallbackTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, vm.isLoadingUsers else { return }
            showLoadingFallback = true
        }
        await vm.loadUsers()
        fallbackTask.cancel()
        showLoadingFallback = false
    }

    private var preferredProfileID: String? {
        vm.homeUsers.first(where: { $0.id == vm.activeProfileID })?.id
            ?? vm.homeUsers.first?.id
    }

    private func choose(_ user: PlexHomeUser) {
        if user.hasPin {
            pinPromptUser = user
        } else if user.id == vm.activeProfileID {
            onComplete()
        } else {
            Task { await switchToUser(user, pin: nil) }
        }
    }

    private func switchToUser(_ user: PlexHomeUser, pin: String?) async {
        switchingUserID = user.id
        vm.errorText = nil
        do {
            try await vm.switchToUser(user, pin: pin)
            onComplete()
        } catch {
            vm.errorText = error.localizedDescription
        }
        switchingUserID = nil
        resetPINPrompt()
    }

    private func resetPINPrompt() {
        pinPromptUser = nil
        enteredPin = ""
    }
}

struct PlexProfileCard_tvOS: View {
    let user: PlexHomeUser
    let isCurrent: Bool

    @Environment(\.hearth) private var hearth

    var body: some View {
        VStack(spacing: 15) {
            ZStack(alignment: .bottomTrailing) {
                PlexProfileAvatar_tvOS(name: user.title, thumb: user.thumb)
                if isCurrent {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, hearth.ember)
                        .background(Circle().fill(.black))
                }
            }

            VStack(spacing: 5) {
                Text(user.title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                HStack(spacing: 7) {
                    Text(roleLabel)
                    if user.hasPin {
                        Image(systemName: "lock.fill")
                    }
                }
                .font(.caption)
                .foregroundStyle(hearth.textSecondary)
            }
        }
        .padding(24)
        .frame(width: 230, height: 220)
        .enveGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var roleLabel: String {
        if user.isAdmin { return "Admin" }
        if user.isGuest { return "Guest" }
        if user.isManaged { return "Managed" }
        return "Member"
    }
}

private struct PlexProfileAvatar_tvOS: View {
    let name: String
    let thumb: String?

    @Environment(\.hearth) private var hearth

    var body: some View {
        RemoteImage_tvOS(url: thumb.flatMap { URL(string: $0) }) {
            Circle()
                .fill(hearth.ember.opacity(0.18))
                .overlay {
                    Text(String(name.prefix(1)).uppercased())
                        .font(.hearthDisplay(38))
                        .foregroundStyle(hearth.ember)
                }
        }
        .frame(width: 104, height: 104)
        .clipShape(Circle())
        .overlay {
            Circle().stroke(.white.opacity(0.14), lineWidth: 1)
        }
    }
}
