import SwiftUI

/// Per-source library toggles. Hidden libraries disappear from Home, Libraries,
/// and Search; the toggle takes effect immediately via `connectionsChanged`.
struct VisibleLibrariesScreen: View {
    @State private var sections: [(connection: ServerConnection, libraries: [PlexLibrary])] = []
    @State private var isLoading = true
    @State private var visibility = LibraryVisibilityStore.shared

    @Environment(\.marquee) private var marquee

    var body: some View {
        MarqueeSettingsLayout(title: "Visible Libraries") {
            MarqueeSettingsHero(
                title: "Visible Libraries",
                subtitle: "Choose which libraries appear in Home, Libraries, and Search."
            )

            if isLoading {
                ProgressView()
                    .tint(marquee.ember)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
            } else if sections.isEmpty {
                MarqueeSettingsCard {
                    Text("No libraries found. Connect a source first.")
                        .font(.marqueeUI(13))
                        .foregroundStyle(marquee.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }
            } else {
                ForEach(sections, id: \.connection.id) { section in
                    VStack(alignment: .leading, spacing: 10) {
                        Overline(section.connection.name)
                            .padding(.leading, 4)
                        MarqueeSettingsCard {
                            ForEach(Array(section.libraries.enumerated()), id: \.element.id) { index, library in
                                if index > 0 { MarqueeDivider() }
                                MarqueeSettingsToggleRow(
                                    title: library.title,
                                    subtitle: kindLabel(library.kind),
                                    icon: kindIcon(library.kind),
                                    isOn: visibilityBinding(connectionID: section.connection.id, libraryID: library.id)
                                )
                            }
                        }
                    }
                }
            }
        }
        .task { await load() }
    }

    private func visibilityBinding(connectionID: UUID, libraryID: String) -> Binding<Bool> {
        Binding(
            get: { !visibility.isHidden(connectionID: connectionID, libraryID: libraryID) },
            set: { visibility.setHidden(!$0, connectionID: connectionID, libraryID: libraryID) }
        )
    }

    private func load() async {
        var result: [(connection: ServerConnection, libraries: [PlexLibrary])] = []
        for connection in ConnectionStore.shared.mediaSourceConnections {
            guard let provider = ProviderRegistry.shared.mediaProvider(for: connection),
                  let libraries = try? await provider.fetchLibraries(),
                  !libraries.isEmpty else { continue }
            result.append((connection, libraries))
        }
        sections = result
        isLoading = false
    }

    private func kindLabel(_ kind: PlexLibraryKind) -> String {
        switch kind {
        case .movie: "Movies"
        case .show:  "TV Shows"
        case .music: "Music"
        case .photo: "Photos"
        }
    }

    private func kindIcon(_ kind: PlexLibraryKind) -> String {
        switch kind {
        case .movie: "film"
        case .show:  "tv"
        case .music: "music.note"
        case .photo: "photo"
        }
    }
}
