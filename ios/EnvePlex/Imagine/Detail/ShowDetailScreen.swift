import SwiftUI

/// Show detail: backdrop hero, next-episode Play/Resume, seasons list,
/// up-next card, breadcrumb, metadata. Same discovery and watched logic as
/// the old ShowDetailView; seasons push SeasonDetailScreen.
struct ShowDetailScreen: View {
    let context: MediaContext?
    let onPlay: (PlexPlayable) -> Void

    @State private var show: PlexShow
    @State private var seasons: [PlexSeason] = []
    @State private var fullMeta: PlexFullMetadata?
    @State private var nextEpisode: PlexEpisode?
    @State private var libraries: [PlexLibrary] = []
    @State private var presentedLibrary: PlexLibrary?
    @State private var isLoading = true
    @State private var isUpdatingWatched = false
    @State private var ambient: Color?

    @Environment(\.marquee) private var marquee

    init(show: PlexShow, context: MediaContext?, onPlay: @escaping (PlexPlayable) -> Void) {
        self.context = context
        self.onPlay = onPlay
        self._show = State(initialValue: show)
    }

    private var thumbURL: URL? {
        guard let path = show.thumbPath else { return nil }
        return context?.provider.imageURL(path: path, width: 300, height: 450)
    }

    private var artURL: URL? {
        guard let path = show.artPath ?? show.thumbPath else { return nil }
        return context?.provider.imageURL(path: path, width: 800, height: 450)
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                marquee.bg.ignoresSafeArea()

                ScreenGlow(tint: ambient ?? marquee.ember, isBreathing: false, intensity: 0.5)
                    .frame(height: 480)
                    .offset(y: -140)
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        BackdropHero(
                            title: show.title,
                            meta: heroMeta,
                            imageURL: artURL,
                            height: 360
                        )

                        actionRow.padding(.horizontal, 24)

                        if let lib = libraryForShow {
                            breadcrumbRow(lib).padding(.horizontal, 24)
                        }

                        if let summary = show.summary, !summary.isEmpty {
                            Text(summary)
                                .font(.marqueeUI(14))
                                .foregroundStyle(marquee.textSecondary)
                                .lineSpacing(3)
                                .padding(.horizontal, 24)
                        }

                        if let next = nextEpisode {
                            UpNextCard(
                                episode: next,
                                imageURL: nextThumbURL(next),
                                tint: ambient
                            ) {
                                VideoPlayerViewModel.shared.selectedMediaIndex = 0
                                onPlay(.episode(next))
                            }
                            .padding(.horizontal, 24)
                        }

                        if isLoading {
                            ProgressView()
                                .tint(marquee.ember)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 20)
                        } else {
                            seasonsList
                        }

                        if let meta = fullMeta {
                            metadataSection(meta).padding(.horizontal, 24)
                        }
                    }
                    .padding(.bottom, 32)
                    .marqueeReadable()
                }
                .ignoresSafeArea(edges: .top)
            }
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .topLeading) {
                showMenu
                    .padding(.top, 16)
                    .padding(.leading, 16)
            }
            .marqueeDetailClose()
            .task { await loadDetails() }
            .onReceive(NotificationCenter.default.publisher(for: .watchedStateChanged)) { _ in
                Task { await refreshShowAndSeasons() }
            }
            .task(id: show.ratingKey) { await resolveAmbient() }
            .onReceive(NotificationCenter.default.publisher(for: .playbackSessionEnded)) { _ in
                Task { await loadDetails() }
            }
            .sheet(item: $presentedLibrary) { lib in
                LibraryGridScreen(library: lib, provider: context?.provider)
                    .presentationDragIndicator(.visible)
                    .marqueePresentationBackground()
            }
        }
        .marqueePresentationBackground()
    }

    private var heroMeta: [String] {
        var items: [String] = []
        if let year = show.year { items.append(String(year)) }
        if let rating = show.contentRating { items.append(rating) }
        if let count = show.childCount { items.append("\(count) season\(count == 1 ? "" : "s")") }
        if show.isWatched { items.append("Watched") }
        return items
    }

    private var showMenu: some View {
        GlyphMenu {
            Button {
                Task { await playRandomEpisode() }
            } label: {
                Label("Play Random Episode", systemImage: "shuffle")
            }
            Divider()
            Button {
                Task { await markShowWatched() }
            } label: {
                Label("Mark Show as Watched", systemImage: "checkmark.circle")
            }
            Button {
                Task { await markShowUnwatched() }
            } label: {
                Label("Mark Show as Unwatched", systemImage: "eye.slash")
            }
        }
        .disabled(isUpdatingWatched)
    }

    // MARK: - Action row

    private var actionRow: some View {
        HStack(spacing: 12) {
            EmberButton(
                title: playButtonLabel,
                systemImage: nextEpisode?.hasResume == true ? "play.circle" : "play.fill",
                tint: ambient
            ) {
                if let next = nextEpisode {
                    VideoPlayerViewModel.shared.selectedMediaIndex = 0
                    onPlay(.episode(next))
                }
            }
            .frame(maxWidth: .infinity)
            .disabled(nextEpisode == nil)
            .opacity(nextEpisode == nil ? 0.6 : 1)

            WatchedGlyph(isWatched: show.isWatched, isBusy: isUpdatingWatched) {
                Task {
                    if show.isWatched { await markShowUnwatched() }
                    else { await markShowWatched() }
                }
            }

            if let next = nextEpisode {
                DetailDownloadButton(provider: context?.provider, item: .episode(next))
            }
        }
    }

    private var playButtonLabel: String {
        guard let next = nextEpisode else { return "Play" }
        let label = next.seasonEpisodeLabel
        let verb = next.hasResume ? "Resume" : "Play"
        return label.isEmpty ? verb : "\(verb) \(label)"
    }

    private func breadcrumbRow(_ lib: PlexLibrary) -> some View {
        BreadcrumbButton(icon: lib.kind.systemImage, label: "Go to Library", value: lib.title) {
            presentedLibrary = lib
        }
        .background {
            MarqueeChrome(
                shape: .rounded(Marquee.radiusInner),
                fill: marquee.bgElevated,
                stroke: marquee.hairline,
                tint: marquee.bgElevated
            )
        }
    }

    // MARK: - Seasons

    private var seasonsList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Seasons").padding(.horizontal, 24)

            ForEach(seasons) { season in
                NavigationLink(
                    destination: SeasonDetailScreen(
                        season: season,
                        showThumbURL: thumbURL,
                        context: context,
                        onPlay: onPlay
                    )
                ) {
                    HStack(spacing: 14) {
                        MarqueeArtwork(
                            imageURL: seasonThumb(season),
                            placeholderGlyph: "rectangle.stack",
                            progress: nil,
                            isWatched: season.unwatchedCount == 0
                        )
                        .frame(width: 96, height: 54)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(season.title)
                                .font(.marqueeUI(15, weight: .semibold))
                                .foregroundStyle(marquee.text)
                            if let count = season.leafCount {
                                Text("\(count) episodes")
                                    .font(.marqueeUI(12))
                                    .foregroundStyle(marquee.textSecondary)
                            }
                            if let unwatched = season.unwatchedCount, unwatched > 0 {
                                Text("\(unwatched) unwatched")
                                    .font(.marqueeUI(12, weight: .medium))
                                    .foregroundStyle(marquee.ember)
                            }
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.marqueeUI(12, weight: .semibold))
                            .foregroundStyle(marquee.textTertiary)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
            }
        }
    }

    // MARK: - Metadata

    private func metadataSection(_ meta: PlexFullMetadata) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if !show.genres.isEmpty || !meta.genres.isEmpty {
                DetailTagRow(label: "Genres", tags: show.genres.isEmpty ? meta.genres : show.genres)
            }
            if !meta.directors.isEmpty {
                DetailMetaRow(label: "Creator", value: meta.directors.joined(separator: ", "))
            }
            if !meta.writers.isEmpty {
                DetailMetaRow(label: "Writer", value: meta.writers.joined(separator: ", "))
            }
            if let studio = show.studio ?? meta.studio, !studio.isEmpty {
                DetailMetaRow(label: "Studio", value: studio)
            }
            if !meta.cast.isEmpty {
                CastStrip(cast: meta.cast)
            }
            if let rating = meta.audienceRating {
                DetailMetaRow(label: "Rating", value: String(format: "%.1f / 10", rating))
            }
        }
    }

    // MARK: - Derived

    private var libraryForShow: PlexLibrary? {
        guard let id = show.librarySectionID else { return nil }
        return libraries.first(where: { $0.id == id })
    }

    private func seasonThumb(_ season: PlexSeason) -> URL? {
        guard let path = season.thumbPath else { return nil }
        return context?.provider.imageURL(path: path, width: 160, height: 112)
    }

    private func nextThumbURL(_ ep: PlexEpisode) -> URL? {
        guard let path = ep.thumbPath else { return nil }
        return context?.provider.imageURL(path: path, width: 240, height: 135)
    }

    // MARK: - Loading + actions

    private func loadDetails() async {
        guard let provider = context?.provider else { isLoading = false; return }
        isLoading = true
        let showCopy = show
        let needsLibraries = show.librarySectionID != nil && libraries.isEmpty
        let cachedLibraries = libraries

        async let metaTask: PlexFullMetadata? = try? provider.fetchFullMetadata(
            ratingKey: showCopy.ratingKey,
            includeNextEpisode: false
        )
        async let seasonsTask: [PlexSeason] = (try? await provider.fetchSeasons(show: showCopy)) ?? []

        fullMeta = await metaTask
        seasons = await seasonsTask

        if needsLibraries {
            libraries = (try? await provider.fetchLibraries()) ?? cachedLibraries
        }

        isLoading = false
        await findNextEpisode()
    }

    /// Walks seasons in order and stops at the first episode that's in progress
    /// or unwatched. Seasons the server reports fully watched are skipped without
    /// fetching their episode lists, so deep shows stay cheap to resolve — no
    /// season cap, which previously sent viewers past season 3 back to the pilot.
    private func findNextEpisode() async {
        guard let provider = context?.provider else { return }
        let orderedSeasons = seasons.filter { ($0.index ?? 0) > 0 }
        for season in orderedSeasons {
            if let leaf = season.leafCount, leaf > 0,
               let viewed = season.viewedLeafCount, viewed >= leaf { continue }
            guard let eps = try? await provider.fetchEpisodes(season: season) else { continue }
            if let next = eps.first(where: { $0.hasResume || !$0.isWatched }) {
                nextEpisode = next
                return
            }
        }
        if nextEpisode == nil, let first = orderedSeasons.first,
           let eps = try? await provider.fetchEpisodes(season: first),
           let firstEp = eps.first {
            nextEpisode = firstEp
        }
    }

    private func playRandomEpisode() async {
        guard let provider = context?.provider else { return }
        var pool: [PlexEpisode] = []
        for season in seasons {
            if let eps = try? await provider.fetchEpisodes(season: season) {
                pool.append(contentsOf: eps)
            }
        }
        guard let pick = pool.randomElement() else { return }
        VideoPlayerViewModel.shared.selectedMediaIndex = 0
        onPlay(.episode(pick))
    }

    private func markShowWatched() async {
        guard let provider = context?.provider, !isUpdatingWatched else { return }
        isUpdatingWatched = true
        defer { isUpdatingWatched = false }
        await provider.setWatched(ratingKey: show.ratingKey)
        await refreshShowAndSeasons()
        NotificationCenter.default.post(name: .watchedStateChanged, object: nil)
    }

    private func markShowUnwatched() async {
        guard let provider = context?.provider, !isUpdatingWatched else { return }
        isUpdatingWatched = true
        defer { isUpdatingWatched = false }
        await provider.setUnwatched(ratingKey: show.ratingKey)
        await refreshShowAndSeasons()
        NotificationCenter.default.post(name: .watchedStateChanged, object: nil)
    }

    private func refreshShowAndSeasons() async {
        guard let provider = context?.provider else { return }
        if case .show(let fresh) = try? await provider.fetchItem(ratingKey: show.ratingKey) {
            show = fresh
        }
        seasons = (try? await provider.fetchSeasons(show: show)) ?? seasons
        nextEpisode = nil
        await findNextEpisode()
    }

    private func resolveAmbient() async {
        ambient = await AmbientColorStore.shared.resolve(id: show.ratingKey, artworkURL: artURL)
    }
}
