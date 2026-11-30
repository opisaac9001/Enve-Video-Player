import SwiftUI

enum MarqueeTab: Int, CaseIterable {
    case home, libraries, search, files, downloads

    var title: String {
        switch self {
        case .home: "Home"
        case .libraries: "Libraries"
        case .search: "Search"
        case .files: "Files"
        case .downloads: "Downloads"
        }
    }

    var glyph: String {
        switch self {
        case .home: "house"
        case .libraries: "square.grid.2x2"
        case .search: "magnifyingglass"
        case .files: "folder"
        case .downloads: "arrow.down.circle"
        }
    }

    /// Filled variant when selected; magnifyingglass has none.
    var selectedGlyph: String {
        self == .search ? glyph : glyph + ".fill"
    }

    var debugName: String {
        switch self {
        case .home: "home"
        case .libraries: "libraries"
        case .search: "search"
        case .files: "files"
        case .downloads: "downloads"
        }
    }
}

// Keep visited tabs mounted so switching tabs preserves their state.
struct ImagineShellView: View {
    let initialTab: MarqueeTab
    var presentSettingsOnLaunch = false

    @State private var selectedTab: MarqueeTab = .home
    @State private var visitedTabs: Set<MarqueeTab> = []
    @State private var showServerSwitcher = false
    @State private var showDebugSettings = false
    @State private var pillPlayingItem: PlexPlayable?
    @State private var pillSelectedItem: PlexHubItem?
    @State private var pillSourcePicker: PlexHubItem?
    @StateObject private var settingsVM = SettingsViewModel()
    @Environment(\.marquee) private var marquee

    private var home: HomeViewModel { .shared }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                marquee.bg.ignoresSafeArea()

                tabContent
                    .environment(\.bottomBarInset, MarqueeBar.totalHeight + geo.safeAreaInsets.bottom)
                    .zIndex(0)

                MarqueeBar(
                    selectedTab: $selectedTab,
                    onHomeLongPress: { showServerSwitcher = true },
                    onPillTap: { handlePillTap($0) }
                )
                .padding(.bottom, geo.safeAreaInsets.bottom)
                .zIndex(1)
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .onAppear {
            if visitedTabs.isEmpty {
                selectedTab = initialTab
                visitedTabs = [initialTab]
            }
            if initialTab != .home && home.onDeck.isEmpty {
                Task { await home.load() }
            }
            if presentSettingsOnLaunch {
                showDebugSettings = true
            }
        }
        .onChange(of: selectedTab) { _, tab in visitedTabs.insert(tab) }
        .onOpenURL { url in handleDeepLink(url) }
        .onReceive(NotificationCenter.default.publisher(for: .playbackSessionEnded)) { _ in
            Task { await home.load() }
        }
        .sheet(isPresented: $showServerSwitcher) {
            ServerManagementScreen(vm: settingsVM)
        }
        .curtainCover(item: $pillPlayingItem) { item in
            VideoPlayerSheet(item: item)
        }
        .sheet(item: $pillSelectedItem) { item in
            pillDetailSheet(item)
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $showDebugSettings) {
            NavigationStack { SettingsScreen() }
        }
        .confirmationDialog(
            "Play from",
            isPresented: .init(
                get: { pillSourcePicker != nil },
                set: { if !$0 { pillSourcePicker = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let picker = pillSourcePicker {
                ForEach(home.sources(forItemID: picker.id), id: \.item.id) { entry in
                    Button(sourceLabel(for: entry.provider)) {
                        pillSourcePicker = nil
                        pillSelectedItem = entry.item
                    }
                }
            }
        }
    }

    // Old surfaces render here until their Marquee phase lands; each keeps
    // working because the dock publishes the same bottomBarInset.
    private var tabContent: some View {
        ZStack {
            tabLayer(.home) { HomeScreen() }
            tabLayer(.libraries) { LibrariesScreen() }
            tabLayer(.search) { SearchScreen() }
            tabLayer(.files) { FilesScreen() }
            tabLayer(.downloads) { DownloadsScreen() }
        }
    }

    @ViewBuilder
    private func tabLayer<Content: View>(_ tab: MarqueeTab, @ViewBuilder content: () -> Content) -> some View {
        if visitedTabs.contains(tab) || selectedTab == tab {
            content()
                .opacity(selectedTab == tab ? 1 : 0)
                .allowsHitTesting(selectedTab == tab)
        }
    }

    // MARK: - Deep link (widget / Live Activity → resume)

    /// `enveplex://resume/<ratingKey>` opens Home and resumes the matching
    /// continue-watching item through the pill's launch semantics. Best-effort:
    /// if the item isn't in the loaded on-deck feed, it just surfaces Home.
    private func handleDeepLink(_ url: URL) {
        guard url.scheme == "enveplex", url.host == "resume" else { return }
        let ratingKey = url.lastPathComponent
        guard !ratingKey.isEmpty else { return }
        selectedTab = .home
        visitedTabs.insert(.home)
        Task {
            if home.onDeck.isEmpty { await home.load() }
            if let item = home.onDeck.first(where: { $0.ratingKey == ratingKey }) {
                handlePillTap(item)
            }
        }
    }

    // MARK: - Now-showing pill actions (HomeScreen's launch semantics)

    private func handlePillTap(_ item: PlexHubItem) {
        if home.sources(forItemID: item.id).count > 1 {
            pillSourcePicker = item
            return
        }
        switch item {
        case .movie(let movie):
            playPill(.movie(movie), context: MediaContext.forItemID(item.id, in: home))
        case .episode(let episode):
            playPill(.episode(episode), context: MediaContext.forItemID(item.id, in: home))
        case .show, .album:
            pillSelectedItem = item
        }
    }

    private func playPill(_ playable: PlexPlayable, context: MediaContext?, mediaIndex: Int? = nil) {
        guard let context else { return }
        Task {
            await VideoPlayerViewModel.shared.present(item: playable, context: context, mediaIndex: mediaIndex)
            pillPlayingItem = playable
        }
    }

    private func sourceLabel(for provider: MediaProvider) -> String {
        ConnectionStore.shared.mediaSourceConnections
            .first { $0.id == provider.connectionId }
            .map { "\($0.name) · \($0.type.displayName)" }
            ?? "Source"
    }

    @ViewBuilder
    private func pillDetailSheet(_ item: PlexHubItem) -> some View {
        let context = MediaContext.forItemID(item.id, in: home)
        switch item {
        case .movie(let movie):
            MovieDetailScreen(
                movie: movie,
                context: context,
                onPlay: { playable, mediaIndex in
                    pillSelectedItem = nil
                    playPill(playable, context: context, mediaIndex: mediaIndex)
                }
            )
        case .episode(let ep):
            EpisodeDetailScreen(
                episode: ep,
                context: context,
                onPlay: { playable in
                    pillSelectedItem = nil
                    playPill(playable, context: context)
                }
            )
        case .show(let show):
            ShowDetailScreen(
                show: show,
                context: context,
                onPlay: { playable in
                    pillSelectedItem = nil
                    playPill(playable, context: context)
                }
            )
        case .album:
            EmptyView()
        }
    }
}
