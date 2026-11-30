import SwiftUI

struct ServerPickerScreen: View {
    let servers: [PlexServer]
    @State private var auth = AuthViewModel.shared
    @Environment(\.marquee) private var marquee

    var body: some View {
        NavigationStack {
            ZStack {
                marquee.bg.ignoresSafeArea()
                Group {
                    if servers.isEmpty {
                        emptyState
                    } else {
                        serverList
                    }
                }
            }
            .navigationTitle("Plex Servers")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Sign Out") { auth.signOut() }
                        .foregroundStyle(marquee.textSecondary)
                }
            }
        }
    }

    private var serverList: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 10) {
                Overline("Available Servers")
                    .padding(.leading, 4)
                ForEach(servers) { server in
                    Button {
                        Task { await auth.selectServer(server) }
                    } label: {
                        serverRow(server)
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .marqueeReadable()
        }
    }

    private func serverRow(_ server: PlexServer) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "server.rack")
                .font(.marqueeUI(18, weight: .medium))
                .foregroundStyle(marquee.ember)
                .frame(width: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(server.name)
                    .font(.marqueeUI(16))
                    .foregroundStyle(marquee.text)
                if !server.owned {
                    Text("Shared")
                        .font(.marqueeUI(12))
                        .foregroundStyle(marquee.textSecondary)
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.marqueeUI(12, weight: .semibold))
                .foregroundStyle(marquee.textTertiary)
        }
        .padding(.vertical, 13)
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

    private var emptyState: some View {
        MarqueeEmpty(
            glyph: "server.rack",
            title: "No Servers Found",
            line: "Make sure your Plex Media Server is running and connected to your account.",
            actionTitle: "Refresh",
            action: { Task { await auth.loadServers() } }
        )
    }
}
