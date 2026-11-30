import SwiftUI

struct HomeView_tvOS: View {
    let onOpenDetail: (DetailRoute_tvOS) -> Void
    let onOpenLibrary: (LibraryRoute_tvOS) -> Void

    @State private var vm = HomeViewModel.shared
    @Environment(\.hearth) private var hearth

    init(
        onOpenDetail: @escaping (DetailRoute_tvOS) -> Void = { _ in },
        onOpenLibrary: @escaping (LibraryRoute_tvOS) -> Void = { _ in }
    ) {
        self.onOpenDetail = onOpenDetail
        self.onOpenLibrary = onOpenLibrary
    }

    var body: some View {
        ZStack {
            if vm.isLoading && vm.onDeck.isEmpty && vm.recentlyAdded.isEmpty {
                HomeSkeleton_tvOS()
            } else if let error = vm.errorText, vm.libraries.isEmpty {
                emptyState(error)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: TVMetrics.shelfGap) {
                        if let heroKind {
                            let items = heroKind == .continueWatching ? vm.onDeck : vm.recentlyAdded
                            CinematicHome_tvOS(
                                kind: heroKind,
                                items: items,
                                backdropURL: { vm.imageURL(forItemID: $0.id, path: $0.wideArtKey, width: 1920, height: 1080) },
                                onPlay: { play($0) },
                                onDetails: { openDetail($0) },
                                onRestart: { play($0, startOver: true) },
                                onToggleWatched: { vm.toggleWatched(item: $0) }
                            )
                            .id(heroKind)
                        } else {
                            brandHeader
                        }

                        if vm.filterProviders.count > 1 {
                            SourceFilterRow_tvOS(sources: vm.filterProviders, selection: $vm.selectedProviderID)
                                .padding(.horizontal, 40)
                                .focusSection()
                        }

                        if heroKind == .continueWatching, !vm.recentlyAdded.isEmpty {
                            mediaRow("Recently Added", vm.recentlyAdded)
                        }
                        if !vm.recentlyWatched.isEmpty { mediaRow("Recently Watched", vm.recentlyWatched) }
                        if !videoLibraries.isEmpty { librariesRow }
                    }
                    .padding(.bottom, 80)
                }
            }
        }
        .task { await vm.load() }
        .onReceive(NotificationCenter.default.publisher(for: .connectionsChanged)) { _ in
            Task { await vm.load(clearExisting: true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .playbackSessionEnded)) { _ in
            Task { await vm.load() }
        }
    }

    private var heroKind: CinematicHome_tvOS.Kind? {
        if !vm.onDeck.isEmpty { return .continueWatching }
        if !vm.recentlyAdded.isEmpty { return .recentlyAdded }
        return nil
    }

    private func play(_ item: PlexHubItem, startOver: Bool = false) {
        guard let provider = vm.provider(forItemID: item.id) else { return }
        let playable: PlexPlayable
        switch item {
        case .movie(let movie): playable = .movie(movie)
        case .episode(let episode): playable = .episode(episode)
        case .show, .album:
            openDetail(item)
            return
        }
        Task {
            await VideoPlayerViewModel.shared.present(
                item: playable,
                context: MediaContext(provider: provider),
                startFromBeginning: startOver
            )
        }
    }

    private func openDetail(_ item: PlexHubItem) {
        guard let provider = vm.provider(forItemID: item.id) else { return }
        onOpenDetail(DetailRoute_tvOS(item: item, provider: provider))
    }

    private var brandHeader: some View {
        HStack(spacing: 22) {
            EnveLogoMark_tvOS()
            Text("Enve Video Player")
                .font(.hearthDisplay(52))
                .foregroundStyle(hearth.text)
            Spacer()
        }
        .padding(.horizontal, 50)
        .padding(.top, TVMetrics.screenTop + 40)
        .accessibilityElement(children: .combine)
    }

    private func mediaRow(_ title: String, _ items: [PlexHubItem]) -> some View {
        MediaRow_tvOS(title: title, items: items) { item in
            PosterCard_tvOS(
                title: item.title,
                subtitle: item.subtitle,
                imageURL: vm.imageURL(forItemID: item.id, path: item.thumbnailKey),
                progress: item.progressFraction,
                watched: item.isWatched,
                onPlay: item.isPlayableDirectly ? { play(item) } : nil,
                onToggleWatched: { vm.toggleWatched(item: item) }
            ) {
                openDetail(item)
            }
        }
    }

    private var librariesRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            ShelfHeader_tvOS(title: "Libraries").padding(.leading, 50)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 30) {
                    ForEach(videoLibraries) { library in
                        Button {
                            if let p = vm.provider(forLibrary: library) {
                                onOpenLibrary(LibraryRoute_tvOS(library: library, provider: p))
                            }
                        } label: {
                            homeLibraryCard(library)
                        }
                        .buttonStyle(.card)
                    }
                }
                .padding(.horizontal, 50)
                .padding(.vertical, 24)
            }
            .background(alignment: .bottom) {
                ShelfLedge_tvOS()
                    .padding(.horizontal, 30)
                    .padding(.bottom, 4)
            }
        }
        .focusSection()
    }

    private var videoLibraries: [PlexLibrary] {
        vm.libraries.filter { $0.kind.isVideo }
    }

    @ViewBuilder
    private func homeLibraryCard(_ library: PlexLibrary) -> some View {
        if let provider = vm.provider(forLibrary: library) {
            let artPath = library.artPath ?? library.thumbPath
            let imageURL = artPath.flatMap { provider.imageURL(path: $0, width: 640, height: 360) }
            let sourceName = vm.filterProviders.first(where: { $0.id == provider.connectionId })?.name

            ZStack(alignment: .bottomLeading) {
                RemoteImage_tvOS(url: imageURL) {
                    homeLibraryFallback(kind: library.kind)
                }
                .frame(width: 320, height: 200)
                .clipped()

                LinearGradient(
                    colors: [.clear, hearth.outline.opacity(0.25), hearth.outline.opacity(0.88)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // The scrim is always dark ink, so the label stays cream in every theme.
                VStack(alignment: .leading, spacing: 6) {
                    Text(library.title)
                        .font(.system(.title3, design: .serif).weight(.semibold))
                        .foregroundStyle(hearth.cream)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    Text(homeLibrarySubtitle(library, sourceName: sourceName))
                        .font(.caption)
                        .foregroundStyle(hearth.cream.opacity(0.78))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: 56, maxHeight: 56, alignment: .bottomLeading)
                .padding(18)
            }
            .frame(width: 320, height: 200)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(hearth.outline, lineWidth: 2)
            }
        }
    }

    private func homeLibraryFallback(kind: PlexLibraryKind) -> some View {
        ZStack(alignment: .topTrailing) {
            LinearGradient(
                colors: [hearth.bgElevated, hearth.wood.opacity(0.6)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: kind.systemImage)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(hearth.ember)
                .padding(16)
        }
    }

    private func homeLibrarySubtitle(_ library: PlexLibrary, sourceName: String?) -> String {
        var parts = [library.kind.displayName]
        if vm.selectedProviderID == nil, vm.filterProviders.count > 1, let sourceName {
            parts.append(sourceName)
        }
        return parts.joined(separator: "  ·  ")
    }

    private func emptyState(_ message: String) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "tv.slash")
                .font(.system(size: 72))
                .foregroundStyle(hearth.textTertiary)
            Text(message)
                .font(.title3)
                .foregroundStyle(hearth.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 900)
            Button {
                Task { await vm.load() }
            } label: {
                if vm.isLoading {
                    ProgressView()
                } else {
                    Label("Retry", systemImage: "arrow.clockwise")
                }
            }
            .buttonStyle(.envePrimary)
            .disabled(vm.isLoading)
            .padding(.top, 12)
            .accessibilityIdentifier("home.retry")
        }
        .padding(.top, TVMetrics.screenTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusSection()
    }
}

struct HomeSkeleton_tvOS: View {
    @State private var shimmer = false
    @Environment(\.hearth) private var hearth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: TVMetrics.shelfGap) {
            RoundedRectangle(cornerRadius: 0)
                .fill(fill)
                .frame(height: 520)
                .overlay(alignment: .bottomLeading) {
                    HStack(spacing: TVMetrics.cardGap) {
                        ForEach(0..<4, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(fill)
                                .frame(width: 460, height: 258)
                        }
                    }
                    .padding(.leading, 60)
                    .padding(.bottom, 28)
                }
                .clipped()

            ForEach(0..<2, id: \.self) { _ in
                shelf
            }
            Spacer(minLength: 0)
        }
        .ignoresSafeArea(edges: .top)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                shimmer = true
            }
        }
    }

    private var shelf: some View {
        VStack(alignment: .leading, spacing: 16) {
            RoundedRectangle(cornerRadius: 6)
                .fill(fill)
                .frame(width: 240, height: 26)
                .padding(.leading, TVMetrics.shelfLead)
            HStack(spacing: TVMetrics.cardGap) {
                ForEach(0..<6, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(fill)
                        .frame(width: 280, height: 420)
                }
            }
            .padding(.leading, TVMetrics.shelfLead)
        }
    }

    private var fill: Color {
        hearth.bgElevated.opacity(shimmer ? 0.9 : 0.5)
    }
}
