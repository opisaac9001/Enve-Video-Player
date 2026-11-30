import SwiftUI

struct SearchScreen: View {
    @State private var vm = SearchViewModel()
    @State private var selectedItem: PlexHubItem?
    @State private var playingItem: PlexPlayable?
    @State private var sourcePickerItem: PlexHubItem?
    private let playerVM = VideoPlayerViewModel.shared

    @Environment(\.marquee) private var marquee
    @Environment(\.bottomBarInset) private var bottomBarInset

    var body: some View {
        NavigationStack {
            ZStack {
                marquee.bg.ignoresSafeArea()

                GeometryReader { geo in
                    VStack(spacing: 0) {
                        header
                        searchBar
                        resultContent(width: MarqueeAdaptive.readableWidth(for: geo.size.width))
                    }
                    .marqueeReadable()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .curtainCover(item: $playingItem) { VideoPlayerSheet(item: $0) }
        .onReceive(NotificationCenter.default.publisher(for: .watchedStateChanged)) { _ in
            Task { await vm.performSearch() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .connectionsChanged)) { _ in
            vm.reloadAfterConnectionChange()
        }
        .sheet(item: $selectedItem) { item in
            itemDetailSheet(item)
                .presentationDragIndicator(.visible)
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
                ForEach(vm.sources(forItemID: picker.id), id: \.item.id) { entry in
                    Button(sourceLabel(for: entry.provider)) {
                        sourcePickerItem = nil
                        selectedItem = entry.item
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack {
            Text("Search")
                .font(.marqueeScreenTitle)
                .foregroundStyle(marquee.text)
            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.marqueeUI(15, weight: .medium))
                .foregroundStyle(marquee.textSecondary)
            TextField("Search movies, shows, episodes…", text: $vm.query)
                .font(.marqueeBody)
                .foregroundStyle(marquee.text)
                .autocorrectionDisabled()
                .onChange(of: vm.query) { vm.onQueryChange() }
            if !vm.query.isEmpty {
                Button {
                    vm.query = ""
                    vm.results = []
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.marqueeUI(15))
                        .foregroundStyle(marquee.textSecondary)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background {
            MarqueeChrome(
                shape: .capsule,
                fill: marquee.bgElevated,
                stroke: marquee.hairline,
                tint: marquee.bgElevated
            )
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func resultContent(width: CGFloat) -> some View {
        if vm.isLoading && vm.results.isEmpty {
            ProgressView()
                .tint(marquee.ember)
                .padding(.top, 40)
            Spacer()
        } else if let error = vm.errorText, vm.results.isEmpty, !vm.query.isEmpty {
            MarqueeEmpty(
                glyph: "exclamationmark.triangle",
                title: "Couldn't reach your server",
                line: error
            )
            Spacer()
        } else if vm.results.isEmpty && !vm.query.isEmpty {
            MarqueeEmpty(
                glyph: "magnifyingglass",
                title: "No results for “\(vm.query)”"
            )
            Spacer()
        } else if vm.results.isEmpty {
            MarqueeEmpty(
                glyph: "film.stack",
                title: "Search your library",
                line: "Find movies, TV shows, and episodes across all your libraries."
            )
            Spacer()
        } else {
            resultGrid(width: width)
        }
    }

    private func resultGrid(width: CGFloat) -> some View {
        let columns = MarqueeAdaptive.posterColumns(width: width)
        let tileWidth = MarqueeAdaptive.posterTileWidth(for: width, columnCount: columns.count)

        return ScrollView {
            LazyVGrid(columns: columns, spacing: MarqueeAdaptive.gridSpacing(for: width)) {
                ForEach(vm.results) { item in
                    Button {
                        handleSelect(item)
                    } label: {
                        resultTile(item, width: tileWidth)
                    }
                    .buttonStyle(PressableStyle())
                    .contextMenu {
                        Button {
                            Task { await vm.toggleWatched(item: item) }
                        } label: {
                            if item.isWatched {
                                Label("Mark as Unwatched", systemImage: "eye.slash")
                            } else {
                                Label("Mark as Watched", systemImage: "checkmark.circle")
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, MarqueeAdaptive.horizontalPadding(for: width))
            .padding(.top, 8)
            .padding(.bottom, bottomBarInset + 16)
        }
    }

    private func resultTile(_ item: PlexHubItem, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            PosterTile(
                title: item.title,
                subtitle: item.subtitle,
                imageURL: vm.imageURL(forItemID: item.id, path: item.thumbnailKey, width: 400, height: 600),
                progress: item.progressFraction,
                isWatched: item.isWatched,
                width: width,
                shadowed: false
            )

            HStack(spacing: 6) {
                Text(itemTypeLabel(item))
                    .font(.marqueeUI(11))
                    .foregroundStyle(marquee.textTertiary)
                if vm.sources(forItemID: item.id).count > 1 {
                    Text("Multiple Sources")
                        .font(.marqueeUI(10, weight: .medium))
                        .foregroundStyle(marquee.ember)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(marquee.emberSoft, in: Capsule())
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 2)
        }
        .frame(width: width, alignment: .leading)
    }

    private func itemTypeLabel(_ item: PlexHubItem) -> String {
        switch item {
        case .movie:   return "Movie"
        case .show:    return "TV Show"
        case .episode: return "Episode"
        case .album:   return "Album"
        }
    }

    private func playItem(_ playable: PlexPlayable, context: MediaContext?, mediaIndex: Int? = nil) {
        guard let context else { return }
        Task {
            await playerVM.present(item: playable, context: context, mediaIndex: mediaIndex)
            playingItem = playable
        }
    }

    private func handleSelect(_ item: PlexHubItem) {
        if vm.sources(forItemID: item.id).count > 1 {
            sourcePickerItem = item
        } else {
            selectedItem = item
        }
    }

    private func sourceLabel(for provider: MediaProvider) -> String {
        ConnectionStore.shared.mediaSourceConnections
            .first { $0.id == provider.connectionId }
            .map { "\($0.name) · \($0.type.displayName)" }
            ?? "Source"
    }

    @ViewBuilder
    private func itemDetailSheet(_ item: PlexHubItem) -> some View {
        let context = vm.provider(forItemID: item.id).map { MediaContext.forProvider($0) }
        switch item {
        case .movie(let m):
            MovieDetailScreen(movie: m, context: context) { p, mediaIndex in selectedItem = nil; playItem(p, context: context, mediaIndex: mediaIndex) }
        case .show(let s):
            ShowDetailScreen(show: s, context: context) { p in selectedItem = nil; playItem(p, context: context) }
        case .episode(let e):
            EpisodeDetailScreen(episode: e, context: context) { p in selectedItem = nil; playItem(p, context: context) }
        case .album:
            EmptyView()
        }
    }
}
