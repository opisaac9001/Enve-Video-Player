import SwiftUI

struct AddSourceScreen: View {
    @State private var selectedSource: ProviderType?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.marquee) private var marquee

    var body: some View {
        NavigationStack {
            MarqueeSettingsLayout(title: "Add a Source") {
                MarqueeSettingsHero(
                    title: "Add a Source",
                    subtitle: "Connect a server, network share, or cloud account."
                )
                MarqueeSourceTileGrid { type in
                    selectedSource = type
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(marquee.ember)
                }
            }
        }
        .sheet(item: $selectedSource) { source in
            SourceConnectRouter(
                type: source,
                // Plex kicks off the PIN flow at the root, so the whole sheet
                // stack must come down, matching the old AddSourceView.
                onPlexStarted: { selectedSource = nil; dismiss() }
            ) {
                selectedSource = nil
                dismiss()
            }
        }
    }
}

/// Routes a picked provider type to its Marquee connect flow. Shared by
/// AddSourceScreen and the Sources & Servers hub.
struct SourceConnectRouter: View {
    let type: ProviderType
    var onPlexStarted: (() -> Void)?
    let onConnected: () -> Void

    var body: some View {
        switch type {
        case .plex:
            PlexConnectSheet(onStarted: onPlexStarted ?? onConnected)
        case .silo:
            NavigationStack { SiloConnectScreen(onConnected: onConnected) }
        case .jellyfin:
            NavigationStack { JellyfinConnectScreen(onConnected: onConnected) }
        case .emby:
            NavigationStack { EmbyConnectScreen(onConnected: onConnected) }
        case .webdav:
            NavigationStack { WebDAVConnectScreen(onConnected: onConnected) }
        case .torbox:
            NavigationStack { WebDAVConnectScreen(onConnected: onConnected, initialPreset: .torbox) }
        case .premiumize:
            NavigationStack { WebDAVConnectScreen(onConnected: onConnected, initialPreset: .premiumize) }
        case .local:
            NavigationStack { LocalSourceScreen(onConnected: onConnected) }
        }
    }
}

/// Plex sign-in kickoff (the PIN flow continues via AuthViewModel + the root).
struct PlexConnectSheet: View {
    let onStarted: () -> Void
    @State private var auth = AuthViewModel.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.marquee) private var marquee

    var body: some View {
        NavigationStack {
            ZStack {
                marquee.bg.ignoresSafeArea()
                VStack(spacing: 24) {
                    Image("PlexLogo")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 72, height: 72)
                    Text("Sign in to Plex")
                        .font(.marqueeDisplay(24))
                        .foregroundStyle(marquee.text)
                    Text("You'll authenticate at plex.tv, then Enve connects every visible Plex server.")
                        .font(.marqueeUI(14))
                        .foregroundStyle(marquee.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    EmberButton(title: "Continue with Plex", systemImage: "person.circle") {
                        Task { await auth.startSignIn() }
                        onStarted()
                    }
                }
            }
            .navigationTitle("Plex")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(marquee.ember)
                }
            }
        }
    }
}

// MARK: - Source tile grid

struct MarqueeSourceTileGrid: View {
    let onSelect: (ProviderType) -> Void

    private let importFiles: [ProviderType] = [.local]
    private let mediaServers: [ProviderType] = [.plex, .silo, .jellyfin, .emby]
    private let networkStorage: [ProviderType] = [.webdav]

    var body: some View {
        VStack(spacing: 28) {
            category("Import Files", importFiles)
            category("Media Servers", mediaServers)
            category("Network Storage", networkStorage)
        }
    }

    private func category(_ title: String, _ types: [ProviderType]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Overline(title)
                .padding(.leading, 4)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                ForEach(types, id: \.self) { type in
                    MarqueeSourceTile(type: type) { onSelect(type) }
                }
            }
        }
    }
}

struct MarqueeSourceTile: View {
    let type: ProviderType
    let action: () -> Void

    @Environment(\.marquee) private var marquee

    var body: some View {
        Button(action: action) {
            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(type.brandColor.opacity(0.12))
                        .frame(width: 60, height: 60)
                    if type.assetIconName != nil {
                        ProviderIcon(type: type, size: 34)
                    } else {
                        Image(systemName: type.systemImage)
                            .font(.marqueeUI(25, weight: .medium))
                            .foregroundStyle(type.brandColor)
                    }
                }
                Text(type.displayName)
                    .font(.marqueeUI(14, weight: .semibold))
                    .foregroundStyle(marquee.text)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 22)
            .background {
                MarqueeChrome(
                    shape: .rounded(Marquee.radiusCard),
                    fill: marquee.bgElevated,
                    stroke: marquee.hairline,
                    tint: marquee.bgElevated
                )
            }
        }
        .buttonStyle(PressableStyle())
    }
}
