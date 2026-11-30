import SwiftUI

struct InviteUserScreen: View {
    @State private var email = ""
    @State private var allowSync = true
    @State private var isSending = false
    @State private var successMessage: String?
    @State private var errorMessage: String?
    @State private var sharedUsers: [PlexSharedUser] = []
    @State private var isLoadingUsers = false
    @State private var confirmRemoveUser: PlexSharedUser?

    @Environment(\.marquee) private var marquee
    @Environment(\.dismiss) private var dismiss
    private let service = PlexService.shared
    private let authStore = PlexAuthStore.shared

    var body: some View {
        NavigationStack {
            ZStack {
                marquee.bg.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        inviteSection
                        sharedUsersSection
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                    .marqueeReadable()
                }
            }
            .navigationTitle("Share Access")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(marquee.ember)
                }
            }
            .task { await loadSharedUsers() }
            .confirmationDialog(
                "Remove Access",
                isPresented: .init(
                    get: { confirmRemoveUser != nil },
                    set: { if !$0 { confirmRemoveUser = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Remove \(confirmRemoveUser?.username ?? "user")", role: .destructive) {
                    if let user = confirmRemoveUser {
                        Task { await removeUser(user) }
                    }
                }
            } message: {
                Text("This will revoke their access to your shared libraries.")
            }
        }
    }

    private var inviteSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Invite by Email")
                .padding(.leading, 4)
            MarqueeSettingsCard {
                MarqueeConnectField(
                    label: "Email address",
                    text: $email,
                    keyboard: .emailAddress,
                    icon: "envelope"
                )
                Toggle("Allow Downloads", isOn: $allowSync)
                    .font(.marqueeUI(15, weight: .medium))
                    .foregroundStyle(marquee.text)
                    .tint(marquee.ember)

                MarqueeConnectButton(
                    title: "Send Invite",
                    busyTitle: "Sending invite…",
                    isBusy: isSending,
                    isDisabled: !email.contains("@"),
                    systemImage: "envelope"
                ) {
                    Task { await sendInvite() }
                }

                if let success = successMessage {
                    Label(success, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(marquee.statusOK)
                        .font(.marqueeUI(12))
                }
                if let error = errorMessage {
                    Label(error, systemImage: "exclamationmark.circle")
                        .foregroundStyle(marquee.statusError)
                        .font(.marqueeUI(12))
                }
            }
            Text("They'll receive a plex.tv invitation email. Once accepted, they can access your shared libraries.")
                .font(.marqueeUI(12))
                .foregroundStyle(marquee.textSecondary)
                .padding(.horizontal, 4)
        }
    }

    private var sharedUsersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Overline("People with Access")
                Spacer()
                Button {
                    Task { await loadSharedUsers() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.marqueeUI(12, weight: .medium))
                        .foregroundStyle(marquee.ember)
                }
                .accessibilityLabel("Refresh shared users")
            }
            .padding(.horizontal, 4)

            MarqueeSettingsCard {
                if isLoadingUsers {
                    HStack { Spacer(); ProgressView().tint(marquee.ember); Spacer() }
                        .padding(.vertical, 8)
                } else if sharedUsers.isEmpty {
                    Text("No shared users")
                        .font(.marqueeUI(14))
                        .foregroundStyle(marquee.textSecondary)
                } else {
                    ForEach(Array(sharedUsers.enumerated()), id: \.element.id) { index, user in
                        if index > 0 { MarqueeDivider() }
                        sharedUserRow(user)
                    }
                }
            }
        }
    }

    private func sharedUserRow(_ user: PlexSharedUser) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(marquee.emberSoft)
                .frame(width: 36, height: 36)
                .overlay(
                    Text(String(user.title.prefix(1)))
                        .font(.marqueeUI(14, weight: .semibold))
                        .foregroundStyle(marquee.ember)
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(user.title)
                    .font(.marqueeUI(14, weight: .medium))
                    .foregroundStyle(marquee.text)
                Text(user.email)
                    .font(.marqueeUI(12))
                    .foregroundStyle(marquee.textSecondary)
            }
            Spacer()
            Button {
                confirmRemoveUser = user
            } label: {
                Image(systemName: "person.crop.circle.badge.minus")
                    .foregroundStyle(marquee.statusError)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove user")
        }
        .padding(.vertical, 4)
    }

    private func sendInvite() async {
        guard let token = authStore.loadToken(),
              let machineId = authStore.loadMachineIdentifier() else { return }
        isSending = true
        successMessage = nil
        errorMessage = nil
        do {
            let opts = PlexService.PlexSharingOptions(allowSync: allowSync)
            try await service.inviteUserByEmail(
                token: token,
                machineIdentifier: machineId,
                email: email,
                options: opts
            )
            successMessage = "Invite sent to \(email)."
            email = ""
            await loadSharedUsers()
        } catch {
            errorMessage = error.localizedDescription
        }
        isSending = false
    }

    private func loadSharedUsers() async {
        guard let token = authStore.loadToken() else { return }
        isLoadingUsers = true
        sharedUsers = (try? await service.fetchSharedUsers(token: token)) ?? []
        isLoadingUsers = false
    }

    private func removeUser(_ user: PlexSharedUser) async {
        guard let token = authStore.loadToken() else { return }
        try? await service.removeSharedUser(token: token, userId: user.id)
        await loadSharedUsers()
        confirmRemoveUser = nil
    }
}
