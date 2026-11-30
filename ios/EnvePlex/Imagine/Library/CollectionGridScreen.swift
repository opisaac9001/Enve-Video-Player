import SwiftUI
import Combine

/// A collection's children as a poster grid. Same contracts as the old
/// CollectionGridView: full paged fetch on CollectionViewModel, watched
/// context menu, detail sheet, player fullScreenCover.
struct CollectionGridScreen: View {
    let collection: MediaCollection
    let provider: MediaProvider?

    @State private var vm = CollectionViewModel()
    @State private var selectedItem: PlexHubItem?
    @State private var playingItem: PlexPlayable?
    private let playerVM = VideoPlayerViewModel.shared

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
                        ProgressView()
                            .tint(marquee.ember)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let error = vm.errorText, vm.items.isEmpty {
                        errorView(error)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if vm.items.isEmpty {
                        emptyView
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
                await vm.load(collectionId: collection.id, provider: provider)
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .playbackSessionEnded)
                .merge(with: NotificationCenter.default.publisher(for: .watchedStateChanged))
        ) { _ in
            guard let provider else { return }
            Task { await vm.load(collectionId: collection.id, provider: provider) }
        }
        .refreshable {
            if let provider {
                await vm.load(collectionId: collection.id, provider: provider)
            }
        }
        .curtainCover(item: $playingItem) { item in
            VideoPlayerSheet(item: item)
        }
        .sheet(item: $selectedItem) { item in
            itemDetailSheet(item)
                .presentationDragIndicator(.visible)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                GlyphButton(systemImage: "chevron.left", label: "Back") { dismiss() }
                Spacer()
            }
            Text(collection.title)
                .font(.marqueeScreenTitle)
                .foregroundStyle(marquee.text)
                .lineLimit(1)
        }
        .padding(.horizontal, 24)
        .padding(.top, 4)
        .padding(.bottom, 10)
    }

    private func gridContent(width: CGFloat) -> some View {
        let columns = MarqueeAdaptive.posterColumns(width: width)
        let tileWidth = MarqueeAdaptive.posterTileWidth(for: width, columnCount: columns.count)

        return ScrollView {
            LazyVGrid(columns: columns, spacing: MarqueeAdaptive.gridSpacing(for: width)) {
                ForEach(vm.items) { item in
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
            .padding(.top, 4)
            .padding(.bottom, bottomBarInset + 16)
        }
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

    private var emptyView: some View {
        MarqueeEmpty(
            glyph: "rectangle.stack",
            title: "No Items",
            line: "This collection is empty."
        )
    }

    private func errorView(_ message: String) -> some View {
        MarqueeEmpty(
            glyph: "exclamationmark.triangle",
            title: "Something's off",
            line: message
        )
    }
}
