import SwiftUI

struct ServerManagementScreen: View {
    @ObservedObject var vm: SettingsViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.marquee) private var marquee

    var body: some View {
        NavigationStack {
            ZStack {
                marquee.bg.ignoresSafeArea()
                Group {
                    if vm.isLoadingServers {
                        ProgressView("Loading servers…")
                            .tint(marquee.ember)
                    } else if vm.servers.isEmpty {
                        emptyState
                    } else {
                        serverList
                    }
                }
            }
            .navigationTitle("Servers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(marquee.ember)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await vm.loadServers() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .tint(marquee.ember)
                    .accessibilityLabel("Refresh servers")
                }
            }
            .task { await vm.loadServers() }
        }
    }

    private var serverList: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: 10) {
                ForEach(vm.servers) { server in
                    serverRow(server)
                }
                Text("Refresh updates every Plex server visible to this account. Enve keeps them all connected; there is no single active server to choose.")
                    .font(.marqueeUI(12))
                    .foregroundStyle(marquee.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                    .padding(.top, 8)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .marqueeReadable()
        }
    }

    private func serverRow(_ server: PlexServer) -> some View {
        let connection = connectedConnection(for: server)
        return HStack(spacing: 12) {
            Image(systemName: "server.rack")
                .font(.marqueeUI(18, weight: .medium))
                .foregroundStyle(marquee.ember)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 4) {
                Text(server.name)
                    .font(.marqueeUI(15, weight: .semibold))
                    .foregroundStyle(marquee.text)

                if let url = connection?.url, !url.isEmpty {
                    Text(URL(string: url)?.host ?? url)
                        .font(.marqueeUI(12))
                        .foregroundStyle(marquee.textSecondary)
                        .lineLimit(1)
                }

                HStack(spacing: 8) {
                    MarqueeStatusBadge(
                        text: server.owned ? "Owned" : "Shared",
                        color: server.owned ? marquee.ember : marquee.textSecondary
                    )
                    if connection != nil {
                        MarqueeStatusBadge(text: "Connected", color: marquee.statusOK)
                    } else {
                        MarqueeStatusBadge(text: "Visible", color: marquee.textSecondary)
                    }
                }
            }

            Spacer()
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .background {
            MarqueeChrome(
                shape: .rounded(Marquee.radiusInner),
                fill: marquee.bgElevated,
                stroke: marquee.hairline,
                tint: marquee.bgElevated,
                interactive: false
            )
        }
    }

    private func connectedConnection(for server: PlexServer) -> ServerConnection? {
        ConnectionStore.shared.libraryStyleConnections.first { $0.type == .plex && $0.userId == server.id }
    }

    private var emptyState: some View {
        MarqueeEmpty(
            glyph: "server.rack",
            title: "No Servers Found",
            line: "Make sure your Plex Media Server is running and connected to your plex.tv account.",
            actionTitle: "Refresh Servers",
            action: { Task { await vm.loadServers() } }
        )
    }
}
