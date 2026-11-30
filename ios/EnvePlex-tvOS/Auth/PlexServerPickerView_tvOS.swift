import SwiftUI

// Signed in to plex.tv, now choose which server to connect. Selecting one drives
// AuthViewModel.connectServers, which probes the best URL and writes the
// ServerConnection — after which RootView shows the tab shell.
struct PlexServerPickerView_tvOS: View {
    let servers: [PlexServer]
    @State private var auth = AuthViewModel.shared
    @State private var showSignOutConfirmation = false

    var body: some View {
        ZStack {
            DynamicBackground_tvOS()

            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Choose a Plex server")
                        .font(.hearthDisplay(52))
                    Text("Select the server this Apple TV should browse and play from.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }

                if servers.isEmpty {
                    VStack(spacing: 20) {
                        Text("No Plex servers were found on your account.")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        Button("Refresh") { Task { await auth.loadServers() } }
                            .buttonStyle(.envePrimary)
                        Button("Sign out") { showSignOutConfirmation = true }
                            .buttonStyle(.enveSecondary)
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 18) {
                            ForEach(servers) { server in
                                Button {
                                    Task { await auth.selectServer(server) }
                                } label: {
                                    serverRow(server)
                                }
                                .buttonStyle(.enveSecondary)
                            }
                        }
                    }
                    Button("Sign out") { showSignOutConfirmation = true }
                        .buttonStyle(.enveSecondary)
                }
            }
            .frame(maxWidth: 1200, alignment: .leading)
            .padding(70)
        }
        .confirmationDialog(
            "Sign Out of Plex",
            isPresented: $showSignOutConfirmation,
            titleVisibility: .visible
        ) {
            Button("Sign Out", role: .destructive) { auth.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You'll need to sign in again before choosing a Plex server.")
        }
    }

    private func serverRow(_ server: PlexServer) -> some View {
        HStack(spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(ThemeManager.shared.themeColor.opacity(0.16))
                    .frame(width: 70, height: 70)
                Image(systemName: "server.rack")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(ThemeManager.shared.themeColor)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(server.name)
                    .font(.title3.weight(.semibold))
                Text(server.owned ? "Your server" : "Shared with you")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()
            Image(systemName: "chevron.right")
                .font(.headline.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .enveGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(.white.opacity(0.06), lineWidth: 1)
        }
    }
}
