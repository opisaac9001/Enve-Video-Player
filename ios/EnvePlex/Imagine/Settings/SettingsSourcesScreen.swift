import SwiftUI

struct SourcesHubScreen: View {
    @ObservedObject var vm: SettingsViewModel
    @State private var store = ConnectionStore.shared
    @State private var selectedSource: ProviderType?
    @State private var showTutorial = false
    @State private var pendingRemoval: ServerConnection?
    @State private var siloProfileConnection: ServerConnection?

    @Environment(\.marquee) private var marquee

    var body: some View {
        MarqueeSettingsLayout(title: "Sources & Servers") {
            MarqueeSettingsHero(
                title: "Sources & Servers",
                subtitle: "All the places your media lives.",
                trailing: AnyView(helpButton)
            )

            connectedSourcesSection
            libraryVisibilitySection
            addSourceSection
            serverAdminSection
        }
        .sheet(item: $selectedSource) { source in
            SourceConnectRouter(type: source) { selectedSource = nil }
        }
        .sheet(item: $siloProfileConnection) { conn in
            SiloProfileSwitcherScreen(connection: conn)
        }
        .sheet(isPresented: $showTutorial) {
            sourcesHelpSheet
        }
        .confirmationDialog(
            "Remove Source",
            isPresented: .init(
                get: { pendingRemoval != nil },
                set: { if !$0 { pendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(pendingRemoval?.type == .plex ? "Sign Out of Plex" : "Remove", role: .destructive) {
                if let conn = pendingRemoval { store.remove(conn) }
                pendingRemoval = nil
            }
        } message: {
            Text(pendingRemoval?.type == .plex
                 ? "This signs you out of Plex and removes every Plex server from Enve Video Player."
                 : "This removes the source and its saved credentials.")
        }
    }

    private var helpButton: some View {
        GlyphButton(systemImage: "questionmark", size: 40, glyphSize: 16, label: "About Sources") {
            showTutorial = true
        }
    }

    // MARK: Connected Sources

    private var connectedSourcesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Connected Sources")
                .padding(.leading, 4)
            MarqueeSettingsCard {
                let connections = store.allConnections
                if connections.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "server.rack")
                            .font(.system(size: Marquee.scaled(32)))
                            .foregroundStyle(marquee.textTertiary)
                        Text("No sources connected yet")
                            .font(.marqueeUI(15, weight: .medium))
                            .foregroundStyle(marquee.text)
                        Text("Use \"Add a Source\" below to get started.")
                            .font(.marqueeUI(12))
                            .foregroundStyle(marquee.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                } else {
                    ForEach(Array(connections.enumerated()), id: \.element.id) { index, conn in
                        if index > 0 { MarqueeDivider() }
                        sourceRow(conn, showsRemoval: conn.type != .plex)
                    }
                    if let plex = connections.first(where: { $0.type == .plex }) {
                        MarqueeDivider()
                        plexSignOutRow(plex)
                    }
                }
            }
        }
    }

    private func sourceRow(_ conn: ServerConnection, showsRemoval: Bool = true) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(conn.type.brandColor.opacity(0.15))
                    .frame(width: 36, height: 36)
                ProviderIcon(type: conn.type, size: 22)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(conn.name)
                    .font(.marqueeUI(15, weight: .medium))
                    .foregroundStyle(marquee.text)
                    .lineLimit(1)
                Text(conn.type.displayName)
                    .font(.marqueeUI(12))
                    .foregroundStyle(marquee.textSecondary)
            }
            Spacer()
            if conn.type == .silo {
                Button {
                    siloProfileConnection = conn
                } label: {
                    Image(systemName: "person.2")
                        .foregroundStyle(marquee.textSecondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Switch Silo profile")
            }
            if conn.type == .plex {
                MarqueeStatusBadge(text: "Connected", color: marquee.statusOK)
            } else if showsRemoval {
                Button(role: .destructive) {
                    pendingRemoval = conn
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(marquee.statusError)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove source")
            }
        }
        .padding(.vertical, 4)
    }

    private func plexSignOutRow(_ conn: ServerConnection) -> some View {
        Button(role: .destructive) {
            pendingRemoval = conn
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "rectangle.portrait.and.arrow.right")
                    .foregroundStyle(marquee.statusError)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sign Out of Plex")
                        .font(.marqueeUI(15, weight: .medium))
                        .foregroundStyle(marquee.statusError)
                    Text("Removes all Plex servers from this device")
                        .font(.marqueeUI(12))
                        .foregroundStyle(marquee.textSecondary)
                }
                Spacer()
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private var libraryVisibilitySection: some View {
        MarqueeSettingsCard {
            MarqueeSettingsNavRow(
                title: "Visible Libraries",
                subtitle: "Choose which libraries appear in the app",
                icon: "eye"
            ) {
                VisibleLibrariesScreen()
            }
        }
    }

    // MARK: Add a Source

    private var addSourceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Overline("Add a Source")
                Text("Connect a server, network share, or cloud account")
                    .font(.marqueeUI(12))
                    .foregroundStyle(marquee.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4)

            MarqueeSourceTileGrid { type in
                selectedSource = type
            }
        }
    }

    // MARK: Server Admin

    private var serverAdminSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Overline("Server Admin")
                Text("Per-platform dashboards: account, servers, and users")
                    .font(.marqueeUI(12))
                    .foregroundStyle(marquee.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4)

            MarqueeSettingsCard {
                MarqueeSettingsNavRow(
                    title: "Plex",
                    subtitle: "Account, servers, and Home users",
                    icon: ProviderType.plex.systemImage,
                    iconColor: ProviderType.plex.brandColor
                ) {
                    PlexHubScreen(vm: vm)
                }
                MarqueeDivider()
                MarqueeSettingsNavRow(
                    title: "Silo",
                    subtitle: "Native server dashboard",
                    icon: ProviderType.silo.systemImage,
                    iconColor: ProviderType.silo.brandColor
                ) {
                    SiloAdminScreen()
                }
            }
        }
    }

    private var sourcesHelpSheet: some View {
        NavigationStack {
            MarqueeSettingsLayout(title: "About Sources") {
                MarqueeSettingsHero(
                    title: "Sources & Servers",
                    subtitle: "How the places your media lives fit together."
                )
                MarqueeSettingsCard {
                    MarqueeSettingsSection(
                        title: "Media Servers",
                        subtitle: "Plex, Jellyfin, and Emby"
                    )
                    Text("Library servers merge into Home, Libraries, and Search. The same title across servers is shown once; you pick a source at play time.")
                        .font(.marqueeUI(14))
                        .foregroundStyle(marquee.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                MarqueeSettingsCard {
                    MarqueeSettingsSection(
                        title: "Network & Cloud",
                        subtitle: "WebDAV, TorBox, Premiumize"
                    )
                    Text("These are browsed as folders in the Files tab — navigate and play a file directly.")
                        .font(.marqueeUI(14))
                        .foregroundStyle(marquee.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

// MARK: - Plex management hub

struct PlexHubScreen: View {
    @ObservedObject var vm: SettingsViewModel
    @State private var store = ConnectionStore.shared
    @State private var showUserSwitcher = false
    @State private var showServerManager = false
    @State private var showInviteUser = false
    @State private var showSignOutConfirmation = false

    @Environment(\.marquee) private var marquee
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        MarqueeSettingsLayout(title: "Plex") {
            MarqueeSettingsHero(
                title: "Plex",
                subtitle: "Account, servers, and Home users."
            )

            MarqueeSettingsCard {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(ProviderType.plex.brandColor.opacity(0.15))
                            .frame(width: 48, height: 48)
                        Image("PlexLogo")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 30, height: 30)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vm.accountName ?? "Plex Account")
                            .font(.marqueeUI(15, weight: .semibold))
                            .foregroundStyle(marquee.text)
                        Text("Signed in with Plex")
                            .font(.marqueeUI(12))
                            .foregroundStyle(marquee.textSecondary)
                    }
                    Spacer()
                }
            }

            MarqueeSettingsCard {
                MarqueeSettingsSection(
                    title: "Servers",
                    subtitle: "Plex servers connected to this account"
                )
                HStack(spacing: 12) {
                    MarqueeIconCircle(systemName: "server.rack")
                    Text("Connected Servers")
                        .font(.marqueeUI(15, weight: .medium))
                        .foregroundStyle(marquee.text)
                    Spacer()
                    let count = store.libraryStyleConnections.filter { $0.type == .plex }.count
                    if count > 0 {
                        Text("\(count) connected")
                            .font(.marqueeUI(12))
                            .foregroundStyle(marquee.textSecondary)
                            .lineLimit(1)
                    }
                }
                .padding(.vertical, 4)
                MarqueeDivider()
                MarqueeSettingsActionRow(
                    title: "Manage Servers",
                    subtitle: "Refresh the servers visible to Plex",
                    icon: "externaldrive.connected.to.line.below.fill"
                ) {
                    Task { await vm.loadServers() }
                    showServerManager = true
                }
            }

            MarqueeSettingsCard {
                MarqueeSettingsSection(
                    title: "Profile & Sharing",
                    subtitle: "Switch users or share your library"
                )
                MarqueeSettingsActionRow(
                    title: "Switch Profile",
                    subtitle: "Change the active Plex Home user",
                    icon: "person.2.fill"
                ) {
                    Task { await vm.loadUsers() }
                    showUserSwitcher = true
                }
                MarqueeDivider()
                MarqueeSettingsActionRow(
                    title: "Invite User by Email",
                    subtitle: "Share this library with someone",
                    icon: "envelope.fill"
                ) {
                    showInviteUser = true
                }
            }

            MarqueeSettingsCard {
                MarqueeSettingsActionRow(
                    title: "Sign Out of Plex",
                    subtitle: "Disconnect this Plex account",
                    icon: "rectangle.portrait.and.arrow.right.fill",
                    role: .destructive
                ) {
                    showSignOutConfirmation = true
                }
            }
        }
        .sheet(isPresented: $showUserSwitcher) { UserSwitcherScreen(vm: vm) }
        .sheet(isPresented: $showServerManager) { ServerManagementScreen(vm: vm) }
        .sheet(isPresented: $showInviteUser) { InviteUserScreen() }
        .confirmationDialog(
            "Sign Out",
            isPresented: $showSignOutConfirmation,
            titleVisibility: .visible
        ) {
            Button("Sign Out", role: .destructive) {
                vm.signOut()
                dismiss()
            }
        } message: {
            Text("You'll need to sign in again to use Enve Video Player.")
        }
    }
}
