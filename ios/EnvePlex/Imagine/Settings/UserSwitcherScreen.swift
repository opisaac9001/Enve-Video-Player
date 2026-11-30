import SwiftUI

struct UserSwitcherScreen: View {
    @ObservedObject var vm: SettingsViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var pinPromptUser: PlexHomeUser?
    @State private var enteredPin = ""
    @State private var switchError: String?
    @State private var isSwitching = false
    @State private var switchingUserID: String?

    @Environment(\.marquee) private var marquee

    var body: some View {
        NavigationStack {
            ZStack {
                marquee.bg.ignoresSafeArea()
                Group {
                    if vm.isLoadingUsers {
                        ProgressView("Loading profiles…").tint(marquee.ember)
                    } else if vm.homeUsers.isEmpty {
                        emptyState
                    } else {
                        userList
                    }
                }
            }
            .navigationTitle("Switch Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(marquee.ember)
                }
            }
            .task { await vm.loadUsers() }
            .alert("Enter PIN", isPresented: .init(
                get: { pinPromptUser != nil },
                set: { if !$0 { pinPromptUser = nil; enteredPin = "" } }
            )) {
                SecureField("PIN", text: $enteredPin)
                    .keyboardType(.numberPad)
                Button("Switch") {
                    guard let user = pinPromptUser else { return }
                    Task { await switchToUser(user, pin: enteredPin) }
                }
                .disabled(enteredPin.isEmpty)
                Button("Cancel", role: .cancel) { pinPromptUser = nil; enteredPin = "" }
            } message: {
                Text("Enter PIN for \(pinPromptUser?.title ?? "this profile").")
            }
            .overlay {
                if let error = switchError {
                    VStack {
                        Spacer()
                        Text(error)
                            .font(.marqueeUI(12))
                            .padding(10)
                            .background(marquee.statusError.opacity(0.9))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                            .padding()
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
        }
    }

    private var userList: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: 10) {
                ForEach(vm.homeUsers) { user in
                    Button {
                        if user.id == vm.activeProfileID {
                            dismiss()
                        } else if user.hasPin {
                            pinPromptUser = user
                        } else {
                            Task { await switchToUser(user, pin: nil) }
                        }
                    } label: {
                        userRow(user)
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(isSwitching)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .marqueeReadable()
        }
    }

    private func userRow(_ user: PlexHomeUser) -> some View {
        HStack(spacing: 14) {
            PlexProfileAvatar(name: user.title, thumb: user.thumb, size: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(user.title)
                    .font(.marqueeUI(15, weight: .semibold))
                    .foregroundStyle(marquee.text)
                HStack(spacing: 6) {
                    if user.isAdmin {
                        MarqueeStatusBadge(text: "Admin", color: marquee.ember)
                    }
                    if user.isManaged {
                        Text("Managed")
                            .font(.marqueeUI(12))
                            .foregroundStyle(marquee.textSecondary)
                    }
                    if user.isGuest {
                        Text("Guest")
                            .font(.marqueeUI(12))
                            .foregroundStyle(marquee.textSecondary)
                    }
                    if user.hasPin {
                        Image(systemName: "lock.fill")
                            .font(.marqueeUI(10))
                            .foregroundStyle(marquee.textSecondary)
                    }
                }
            }

            Spacer()
            if switchingUserID == user.id {
                ProgressView().tint(marquee.ember)
            } else if user.id == vm.activeProfileID {
                Image(systemName: "checkmark.circle.fill")
                    .font(.marqueeUI(18, weight: .semibold))
                    .foregroundStyle(marquee.ember)
            } else {
                Image(systemName: "chevron.right")
                    .font(.marqueeUI(12, weight: .semibold))
                    .foregroundStyle(marquee.textTertiary)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .background {
            MarqueeChrome(
                shape: .rounded(Marquee.radiusInner),
                fill: marquee.bgElevated,
                stroke: marquee.hairline,
                tint: marquee.bgElevated
            )
        }
    }

    private func switchToUser(_ user: PlexHomeUser, pin: String?) async {
        isSwitching = true
        switchingUserID = user.id
        switchError = nil
        do {
            try await vm.switchToUser(user, pin: pin)
            dismiss()
        } catch {
            switchError = error.localizedDescription
        }
        isSwitching = false
        switchingUserID = nil
        pinPromptUser = nil
        enteredPin = ""
    }

    private var emptyState: some View {
        MarqueeEmpty(
            glyph: "person.2",
            title: "No Profiles Found",
            line: vm.errorText ?? "No home users found on your Plex account."
        )
    }
}

struct QuickProfileButton: View {
    @ObservedObject var vm: SettingsViewModel
    let action: () -> Void

    @Environment(\.marquee) private var marquee

    var body: some View {
        Button(action: action) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    PlexProfileAvatar(name: vm.activeProfileName, thumb: vm.activeProfileThumb, size: 34)
                    Text(vm.activeProfileName)
                        .font(.marqueeUI(13, weight: .semibold))
                        .foregroundStyle(marquee.text)
                        .lineLimit(1)
                }
                PlexProfileAvatar(name: vm.activeProfileName, thumb: vm.activeProfileThumb, size: 34)
            }
            .padding(5)
            .background {
                MarqueeChrome(
                    shape: .capsule,
                    fill: marquee.bgElevated,
                    stroke: marquee.hairline,
                    tint: marquee.bgElevated
                )
            }
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Switch Plex profile. Current profile \(vm.activeProfileName)")
    }
}

private struct PlexProfileAvatar: View {
    let name: String
    let thumb: String?
    let size: CGFloat

    @Environment(\.marquee) private var marquee

    var body: some View {
        Group {
            if let thumb, let url = URL(string: thumb) {
                RemoteImage(url: url) { fallback }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            Circle().strokeBorder(marquee.hairline, lineWidth: 1)
        }
    }

    private var fallback: some View {
        Circle()
            .fill(marquee.emberSoft)
            .overlay {
                Text(String(name.prefix(1)).uppercased())
                    .font(.marqueeDisplay(size * 0.38, weight: .semibold))
                    .foregroundStyle(marquee.ember)
            }
    }
}
