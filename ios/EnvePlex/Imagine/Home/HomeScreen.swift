import SwiftUI

struct HomeScreen: View {
    @State private var model = HomeViewModel.shared
    private let playerVM = VideoPlayerViewModel.shared
    @State private var selectedItem: PlexHubItem?
    @State private var playingItem: PlexPlayable?
    @State private var unsupportedPrompt: UnsupportedLibraryPrompt?
    @State private var sourcePickerItem: PlexHubItem?
    @State private var showAddSource = false
    @State private var showSettings = false
    @State private var showProfileSwitcher = false
    @StateObject private var profileVM = SettingsViewModel()
    @State private var heroAmbients: [String: Color] = [:]
    @State private var heroPageID: String?

    @Environment(\.marquee) private var marquee
    @Environment(\.bottomBarInset) private var bottomBarInset
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var heroItems: [PlexHubItem] { Array(model.onDeck.prefix(3)) }

    private var heroHeight: CGFloat {
        horizontalSizeClass == .regular ? 420 : 340
    }

    private var currentHeroItem: PlexHubItem? {
        heroItems.first { $0.id == heroPageID } ?? heroItems.first
    }

    private var currentHeroAmbient: Color? {
        currentHeroItem.flatMap { heroAmbients[$0.id] }
    }

    /// "Tonight" once the lights would be down; "Today" while the sun is up.
    private var screenTitle: String {
        let hour = Calendar.current.component(.hour, from: .now)
        return (hour >= 17 || hour < 5) ? "Tonight" : "Today"
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                marquee.bg.ignoresSafeArea()

                if !heroItems.isEmpty {
                    ScreenGlow(
                        tint: currentHeroAmbient ?? marquee.ember,
                        isBreathing: false,
                        intensity: 0.55
                    )
                    .frame(height: 500)
                    .offset(y: -120)
                    .ignoresSafeArea()
                    .animation(reduceMotion ? nil : .smooth, value: currentHeroAmbient)
                }

                if model.isLoading && !model.hasLoaded {
                    ProgressView()
                        .tint(marquee.ember)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error = model.errorText, model.onDeck.isEmpty {
                    errorView(error)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    content
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showSettings) { SettingsScreen() }
            .refreshable { await model.load() }
            .task { await model.load() }
            .onChange(of: model.onDeck.isEmpty) { _, empty in
                guard debugAutoPlay, !empty, playingItem == nil, let first = model.onDeck.first else { return }
                switch first {
                case .movie(let m): playItem(.movie(m), context: MediaContext.forItemID(first.id, in: model))
                case .episode(let e): playItem(.episode(e), context: MediaContext.forItemID(first.id, in: model))
                default: break
                }
            }
            .task(id: heroItems.map(\.id).joined(separator: "|")) { await resolveHeroAmbients() }
            .onChange(of: model.onDeck.map { "\($0.id):\($0.progressFraction ?? 0)" }) { _, _ in
                ContinueWatchingWidgetWriter.publish(from: model)
            }
            .onReceive(NotificationCenter.default.publisher(for: .playbackSessionEnded)) { _ in
                Task { await model.load() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .connectionsChanged)) { _ in
                profileVM.reloadActiveProfile()
                Task { await model.load(clearExisting: true) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .watchedStateChanged)) { _ in
                Task { await model.load() }
            }
        }
        .curtainCover(item: $playingItem) { item in
            VideoPlayerSheet(item: item)
        }
        .sheet(item: $selectedItem) { item in
            itemDetailSheet(item)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showAddSource) {
            AddSourceScreen()
        }
        .sheet(isPresented: $showProfileSwitcher) {
            UserSwitcherScreen(vm: profileVM)
        }
        .confirmationDialog(
            "Play from",
            isPresented: .init(
                get: { sourcePickerItem != nil },
                set: { if !$0 { sourcePickerItem = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let picker = sourcePickerItem {
                ForEach(model.sources(forItemID: picker.id), id: \.item.id) { entry in
                    Button(sourceLabel(for: entry.provider)) {
                        sourcePickerItem = nil
                        selectedItem = entry.item
                    }
                }
            }
        }
        .alert(item: $unsupportedPrompt) { prompt in
            Alert(
                title: Text(prompt.title),
                message: Text(prompt.message),
                dismissButton: .default(Text("Got it"))
            )
        }
    }

    // MARK: - Content

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                header

                if !model.filterProviders.isEmpty {
                    sourceFilterChips
                }

                if !heroItems.isEmpty {
                    heroCarousel
                }

                let shelfDeck = Array(model.onDeck.dropFirst(heroItems.count))
                if !shelfDeck.isEmpty {
                    MarqueeShelf(
                        title: "Continue Watching",
                        items: shelfDeck,
                        wide: true,
                        imageURL: { model.imageURL(forItemID: $0.id, path: $0.wideArtKey, width: 400, height: 225) },
                        onSelect: { handleSelect($0) },
                        onToggleWatched: { model.toggleWatched(item: $0) }
                    )
                }

                if !model.recentlyWatched.isEmpty {
                    MarqueeShelf(
                        title: "Recently Watched",
                        items: model.recentlyWatched,
                        wide: true,
                        imageURL: { model.imageURL(forItemID: $0.id, path: $0.wideArtKey, width: 400, height: 225) },
                        onSelect: { handleSelect($0) },
                        onToggleWatched: { model.toggleWatched(item: $0) }
                    )
                }

                if !model.recentlyAdded.isEmpty {
                    MarqueeShelf(
                        title: "New on the Shelf",
                        items: model.recentlyAdded,
                        imageURL: { model.imageURL(forItemID: $0.id, path: $0.thumbnailKey) },
                        onSelect: { handleSelect($0) },
                        onToggleWatched: { model.toggleWatched(item: $0) }
                    )
                }

                if !model.libraries.isEmpty {
                    libraryShortcuts
                }
            }
            .padding(.top, 8)
            .padding(.bottom, bottomBarInset + 16)
            .marqueeReadable()
        }
    }

    private var collectionOverline: String {
        horizontalSizeClass == .regular
            ? "Enve Collection · \(MarqueeFormat.greeting())"
            : "Enve Collection"
    }

    private var logoSide: CGFloat {
        horizontalSizeClass == .regular ? 56 : 44
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                if !dynamicTypeSize.isAccessibilitySize {
                    Image("EnveLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: logoSide, height: logoSide)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Overline(collectionOverline)
                        .lineLimit(1)
                    Text(screenTitle)
                        .font(.marqueeScreenTitle)
                        .foregroundStyle(marquee.text)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if profileVM.isPlexAuthenticated {
                QuickProfileButton(vm: profileVM) {
                    showProfileSwitcher = true
                }
            }
            GlyphButton(systemImage: "gearshape", label: "Settings") {
                showSettings = true
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var heroCarousel: some View {
        if heroItems.count == 1, let hero = heroItems.first {
            heroCard(hero)
        } else {
            VStack(spacing: 10) {
                GeometryReader { geo in
                    TabView(selection: $heroPageID) {
                        ForEach(heroItems) { item in
                            heroCard(item, pageWidth: geo.size.width)
                                .tag(Optional(item.id))
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                }
                .frame(height: heroHeight)

                heroPageDots
            }
        }
    }

    private var heroPageDots: some View {
        HStack(spacing: 6) {
            ForEach(heroItems) { item in
                let isCurrent = item.id == currentHeroItem?.id
                Capsule()
                    .fill(isCurrent ? (currentHeroAmbient ?? marquee.ember) : marquee.textTertiary.opacity(0.45))
                    .frame(width: isCurrent ? 18 : 6, height: 6)
            }
        }
        .accessibilityHidden(true)
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? nil : .smooth, value: heroPageID)
    }

    // pageWidth pins the card inside the paging TabView, whose pages get an
    // unspecified width proposal and would otherwise size to the backdrop's
    // ideal width.
    private func heroCard(_ item: PlexHubItem, pageWidth: CGFloat? = nil) -> some View {
        let ambient = heroAmbients[item.id]
        return Button {
            handleSelect(item)
        } label: {
            BackdropHero(
                title: item.title,
                overline: "Continue Watching",
                meta: heroMeta(item),
                imageURL: model.imageURL(forItemID: item.id, path: item.wideArtKey, width: 1200, height: 675),
                height: heroHeight
            ) {
                HStack(spacing: 12) {
                    EmberButton(
                        title: (item.progressFraction ?? 0) > 0.001 ? "Resume" : "Play",
                        systemImage: "play.fill",
                        tint: ambient
                    ) {
                        heroPlay(item)
                    }
                    if let progress = item.progressFraction, progress > 0.001 {
                        Filmstrip(progress: progress, tint: ambient ?? marquee.ember)
                            .frame(width: 72)
                    }
                }
                .padding(.top, 6)
            }
            .frame(width: pageWidth.map { $0 - 32 })
            .clipShape(RoundedRectangle(cornerRadius: Marquee.radiusCard, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Marquee.radiusCard, style: .continuous)
                    .strokeBorder(marquee.outline, lineWidth: Marquee.outlineWidth)
            }
            .padding(.horizontal, 16)
        }
        .buttonStyle(PressableStyle())
    }

    private func heroMeta(_ item: PlexHubItem) -> [String] {
        var meta: [String] = []
        if let subtitle = item.subtitle { meta.append(subtitle) }
        if let year = item.year, item.subtitle?.contains(String(year)) != true {
            meta.append(String(year))
        }
        return meta
    }

    private var sourceFilterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                MarqueeChip(title: "All", isSelected: model.selectedProviderID == nil) {
                    model.selectedProviderID = nil
                }
                ForEach(model.filterProviders, id: \.id) { entry in
                    MarqueeChip(title: entry.name, isSelected: model.selectedProviderID == entry.id) {
                        model.selectedProviderID = entry.id
                    }
                }
            }
            .padding(.horizontal, 24)
        }
    }

    private var libraryShortcuts: some View {
        VStack(alignment: .leading, spacing: 10) {
            ShelfHeader(title: "Libraries")

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())],
                spacing: 10
            ) {
                ForEach(model.libraries) { lib in
                    libraryShortcutTile(lib)
                }
            }
            .padding(.horizontal, 24)
        }
    }

    @ViewBuilder
    private func libraryShortcutTile(_ lib: PlexLibrary) -> some View {
        if lib.isVideo {
            NavigationLink(destination: LibraryGridScreen(library: lib, provider: model.provider(forLibrary: lib))) {
                LibraryShortcutRow(library: lib)
            }
            .buttonStyle(PressableStyle())
        } else {
            Button {
                unsupportedPrompt = UnsupportedLibraryPrompt(library: lib)
            } label: {
                LibraryShortcutRow(library: lib)
            }
            .buttonStyle(PressableStyle())
        }
    }

    // MARK: - Actions

    private func handleSelect(_ item: PlexHubItem) {
        if model.sources(forItemID: item.id).count > 1 {
            sourcePickerItem = item
        } else {
            selectedItem = item
        }
    }

    private var debugAutoPlay: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-imagineAutoPlay")
        #else
        false
        #endif
    }

    private func heroPlay(_ item: PlexHubItem) {
        if model.sources(forItemID: item.id).count > 1 {
            sourcePickerItem = item
            return
        }
        switch item {
        case .movie(let movie):
            playItem(.movie(movie), context: MediaContext.forItemID(item.id, in: model))
        case .episode(let episode):
            playItem(.episode(episode), context: MediaContext.forItemID(item.id, in: model))
        case .show, .album:
            handleSelect(item)
        }
    }

    private func sourceLabel(for provider: MediaProvider) -> String {
        ConnectionStore.shared.mediaSourceConnections
            .first { $0.id == provider.connectionId }
            .map { "\($0.name) · \($0.type.displayName)" }
            ?? "Source"
    }

    private func playItem(_ playable: PlexPlayable, context: MediaContext?, mediaIndex: Int? = nil) {
        guard let context else { return }
        Task {
            await playerVM.present(item: playable, context: context, mediaIndex: mediaIndex)
            playingItem = playable
        }
    }

    private func resolveHeroAmbients() async {
        for item in heroItems {
            let url = model.imageURL(forItemID: item.id, path: item.wideArtKey, width: 400, height: 225)
            heroAmbients[item.id] = await AmbientColorStore.shared.resolve(id: item.id, artworkURL: url)
        }
    }

    @ViewBuilder
    private func itemDetailSheet(_ item: PlexHubItem) -> some View {
        let context = MediaContext.forItemID(item.id, in: model)
        switch item {
        case .movie(let movie):
            MovieDetailScreen(
                movie: movie,
                context: context,
                onPlay: { playable, mediaIndex in
                    selectedItem = nil
                    playItem(playable, context: context, mediaIndex: mediaIndex)
                }
            )
        case .episode(let ep):
            EpisodeDetailScreen(
                episode: ep,
                context: context,
                onPlay: { playable in
                    selectedItem = nil
                    playItem(playable, context: context)
                }
            )
        case .show(let show):
            ShowDetailScreen(
                show: show,
                context: context,
                onPlay: { playable in
                    selectedItem = nil
                    playItem(playable, context: context)
                }
            )
        case .album:
            EmptyView()
        }
    }

    private func errorView(_ message: String) -> some View {
        let noSource = message.localizedCaseInsensitiveContains("No source")
        return MarqueeEmpty(
            glyph: "exclamationmark.triangle",
            title: "Nothing showing",
            line: message,
            actionTitle: noSource ? "Add Source" : "Retry",
            action: {
                if noSource {
                    showAddSource = true
                } else {
                    Task { await model.load() }
                }
            },
            secondaryActionTitle: noSource ? "Retry" : "Settings",
            secondaryAction: noSource
                ? { Task { await model.load() } }
                : { showSettings = true }
        )
    }
}
