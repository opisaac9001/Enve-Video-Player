import SwiftUI
import Combine

struct LibraryGridScreen: View {
    let library: PlexLibrary
    let provider: MediaProvider?

    @State private var vm = LibraryViewModel()
    @State private var selectedItem: PlexHubItem?
    @State private var playingItem: PlexPlayable?
    private let playerVM = VideoPlayerViewModel.shared
    @State private var showSortSheet = false
    @State private var showAutomaticMetadataConfirmation = false
    @State private var scanAlert: ScanAlert?

    @Environment(\.marquee) private var marquee
    @Environment(\.bottomBarInset) private var bottomBarInset
    @Environment(\.dismiss) private var dismiss

    private var context: MediaContext? {
        provider.map { MediaContext.forProvider($0) }
    }

    var body: some View {
        ZStack {
            marquee.bg.ignoresSafeArea()

            GeometryReader { geo in
                VStack(spacing: 0) {
                    header
                    if vm.isLoading && vm.items.isEmpty {
                        VStack(spacing: 12) {
                            ProgressView().tint(marquee.ember)
                            if let progress = vm.catalogProgress {
                                Text(scanProgressText(progress))
                                    .font(.marqueeUI(14))
                                    .foregroundStyle(marquee.textSecondary)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let error = vm.errorText, vm.items.isEmpty {
                        errorView(error)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        gridContent(width: MarqueeAdaptive.readableWidth(for: geo.size.width))
                    }
                }
                .marqueeReadable()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .marqueeSwipeBack()
        .task {
            if let provider {
                await vm.load(library: library, provider: provider)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .playbackSessionEnded)) { _ in
            Task { await vm.refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .watchedStateChanged)) { _ in
            Task { await vm.refresh() }
        }
        .onReceive(
            PlexDownloadService.shared.$downloads
                .map { downloads in
                    downloads
                        .filter { $0.status == .completed }
                        .map { "\($0.sourceKey)|\($0.ratingKey)|\($0.addedAt.timeIntervalSinceReferenceDate)" }
                        .sorted()
                }
                .removeDuplicates()
        ) { _ in
            vm.downloadsDidChange()
        }
        .refreshable { await vm.refresh() }
        .alert(item: $scanAlert) { result in
            Alert(title: Text(result.title), message: Text(result.message), dismissButton: .default(Text("OK")))
        }
        .curtainCover(item: $playingItem) { item in
            VideoPlayerSheet(item: item)
        }
        .sheet(item: $selectedItem) { item in
            itemDetailSheet(item)
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Sort By", isPresented: $showSortSheet, titleVisibility: .visible) {
            ForEach(PlexLibrarySort.options(for: library.kind)) { sort in
                Button(sort.displayName) {
                    Task { await vm.applySort(sort) }
                }
            }
        }
        .confirmationDialog(
            "Match Missing Metadata?",
            isPresented: $showAutomaticMetadataConfirmation,
            titleVisibility: .visible
        ) {
            Button("Match Automatically") {
                Task {
                    guard let result = await vm.applyBestMetadataMatches() else { return }
                    scanAlert = metadataMatchAlert(result)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enve will search public movie and series metadata for every unmatched file. Existing manual matches stay unchanged.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                GlyphButton(systemImage: "chevron.left", label: "Back") { dismiss() }
                Spacer()
                if provider?.supportsServerScan == true {
                    GlyphButton(systemImage: "arrow.clockwise", label: "Scan Library on Server") {
                        scanLibrary()
                    }
                }
                if vm.supportsAutomaticMetadataMatching && vm.metadataMatchProgress == nil {
                    GlyphButton(systemImage: "wand.and.stars", label: "Match Missing Metadata") {
                        showAutomaticMetadataConfirmation = true
                    }
                }
                GlyphButton(systemImage: "arrow.up.arrow.down", label: "Sort") {
                    showSortSheet = true
                }
            }
            Text(library.title)
                .font(.marqueeScreenTitle)
                .foregroundStyle(marquee.text)
                .lineLimit(1)
            if let progress = vm.metadataMatchProgress {
                Text("Matching metadata \(progress.completed) of \(progress.total) · \(progress.matched) found")
                    .font(.marqueeUI(14))
                    .foregroundStyle(marquee.textSecondary)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 4)
        .padding(.bottom, 10)
    }

    private func gridContent(width: CGFloat) -> some View {
        let columns = MarqueeAdaptive.posterColumns(width: width)
        let tileWidth = MarqueeAdaptive.posterTileWidth(for: width, columnCount: columns.count)
        let filteredItems = vm.filteredItems

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if !vm.continueWatchingItems.isEmpty {
                    MarqueeShelf(
                        title: "Continue Watching",
                        items: vm.continueWatchingItems,
                        wide: true,
                        imageURL: { vm.imageURL(path: $0.wideArtKey, width: 400, height: 225) },
                        onSelect: { selectedItem = $0 },
                        onToggleWatched: { item in
                            Task { await vm.toggleWatched(item: item) }
                        }
                    )
                }

                LibraryFilterBar(vm: vm, libraryKind: library.kind)

                if filteredItems.isEmpty {
                    filterEmptyState
                } else {
                    LazyVGrid(columns: columns, spacing: MarqueeAdaptive.gridSpacing(for: width)) {
                        ForEach(filteredItems) { item in
                            Button {
                                selectedItem = item
                            } label: {
                                PosterTile(
                                    title: item.title,
                                    subtitle: item.subtitle,
                                    imageURL: vm.imageURL(path: item.thumbnailKey, width: 400, height: 600),
                                    progress: item.progressFraction,
                                    isWatched: item.isWatched,
                                    width: tileWidth,
                                    shadowed: false
                                )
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
                }
            }
            .padding(.top, 4)
            .padding(.bottom, bottomBarInset + 16)
        }
    }

    private var filterEmptyState: some View {
        MarqueeEmpty(
            glyph: "line.3.horizontal.decrease.circle",
            title: "No items match these filters"
        )
    }

    private func scanLibrary() {
        guard let provider, provider.supportsServerScan else { return }
        Task {
            do {
                try await provider.refreshLibrary(libraryID: library.id)
                scanAlert = ScanAlert(title: "Scan Started", message: "“\(library.title)” is rescanning on the server.")
            } catch {
                scanAlert = ScanAlert(title: "Scan Failed", message: LibraryScanError.message(error))
            }
        }
    }

    private func scanProgressText(_ progress: MediaCatalogProgress) -> String {
        let folders = progress.scannedFolders == 1 ? "folder" : "folders"
        let videos = progress.discoveredItems == 1 ? "video" : "videos"
        return "Scanning \(progress.scannedFolders) \(folders) · \(progress.discoveredItems) \(videos) found"
    }

    private func metadataMatchAlert(_ progress: MediaMetadataBatchProgress) -> ScanAlert {
        if progress.total == 0 {
            return ScanAlert(title: "Metadata Is Up to Date", message: "Every item already has matched metadata.")
        }
        if progress.failed == 0 {
            let noun = progress.matched == 1 ? "item" : "items"
            return ScanAlert(title: "Metadata Matched", message: "Matched metadata for \(progress.matched) \(noun).")
        }
        return ScanAlert(
            title: "Metadata Matching Finished",
            message: "Matched \(progress.matched) of \(progress.total) items; \(progress.failed) had no result."
        )
    }

    private func playItem(_ playable: PlexPlayable, mediaIndex: Int? = nil) {
        guard let context else { return }
        Task {
            await playerVM.present(item: playable, context: context, mediaIndex: mediaIndex)
            playingItem = playable
        }
    }

    @ViewBuilder
    private func itemDetailSheet(_ item: PlexHubItem) -> some View {
        switch item {
        case .movie(let movie):
            MovieDetailScreen(movie: movie, context: context) { playable, mediaIndex in
                selectedItem = nil
                playItem(playable, mediaIndex: mediaIndex)
            }
        case .show(let show):
            ShowDetailScreen(show: show, context: context) { playable in
                selectedItem = nil
                playItem(playable)
            }
        case .episode(let ep):
            EpisodeDetailScreen(episode: ep, context: context) { playable in
                selectedItem = nil
                playItem(playable)
            }
        case .album:
            EmptyView()
        }
    }

    private func errorView(_ message: String) -> some View {
        MarqueeEmpty(
            glyph: "exclamationmark.triangle",
            title: "Something's off",
            line: message
        )
    }
}
