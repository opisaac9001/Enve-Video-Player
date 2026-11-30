import SwiftUI

/// A season's episodes as EpisodeRows. Pushed from ShowDetailScreen, or
/// presented directly as a sheet (the old SeasonSheet role — the back glyph
/// dismisses the presentation).
struct SeasonDetailScreen: View {
    let season: PlexSeason
    let showThumbURL: URL?
    let context: MediaContext?
    let onPlay: (PlexPlayable) -> Void

    @State private var episodes: [PlexEpisode] = []
    @State private var isLoading = true
    @State private var selectedEpisode: PlexEpisode?
    @State private var isUpdatingWatched = false

    @Environment(\.marquee) private var marquee
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            marquee.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                if isLoading {
                    ProgressView()
                        .tint(marquee.ember)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    episodeList
                }
            }
            .marqueeReadable()
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .task { await loadEpisodes() }
        .onReceive(NotificationCenter.default.publisher(for: .playbackSessionEnded)) { _ in
            Task { await refreshEpisodes() }
        }
        .sheet(item: $selectedEpisode) { ep in
            EpisodeDetailScreen(episode: ep, context: context) { playable in
                selectedEpisode = nil
                onPlay(playable)
            }
            .presentationDragIndicator(.visible)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                GlyphButton(systemImage: "chevron.left", label: "Back") { dismiss() }
                Spacer()
                GlyphMenu {
                    Button {
                        Task { await markSeasonWatched() }
                    } label: {
                        Label("Mark Season as Watched", systemImage: "checkmark.circle")
                    }
                    Button {
                        Task { await markSeasonUnwatched() }
                    } label: {
                        Label("Mark Season as Unwatched", systemImage: "eye.slash")
                    }
                }
                .disabled(isUpdatingWatched)
            }
            Text(season.title)
                .font(.marqueeScreenTitle)
                .foregroundStyle(marquee.text)
                .lineLimit(1)
        }
        .padding(.horizontal, 24)
        .padding(.top, 4)
        .padding(.bottom, 10)
    }

    private var episodeList: some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                ForEach(episodes) { episode in
                    EpisodeRow(
                        episode: episode,
                        imageURL: epThumb(episode),
                        provider: context?.provider,
                        onTap: { selectedEpisode = episode },
                        onToggleWatched: { Task { await toggleEpisodeWatched(episode) } }
                    )
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 32)
        }
    }

    private func epThumb(_ ep: PlexEpisode) -> URL? {
        guard let path = ep.thumbPath else { return nil }
        return context?.provider.imageURL(path: path, width: 200, height: 112)
    }

    // Silent reload (no spinner) for post-playback watch-state updates.
    private func refreshEpisodes() async {
        guard let provider = context?.provider,
              let fresh = try? await provider.fetchEpisodes(season: season) else { return }
        episodes = fresh
    }

    private func toggleEpisodeWatched(_ episode: PlexEpisode) async {
        guard let provider = context?.provider else { return }
        if episode.isWatched {
            await provider.setUnwatched(ratingKey: episode.ratingKey)
        } else {
            await provider.setWatched(ratingKey: episode.ratingKey)
        }
        await refreshEpisodes()
        NotificationCenter.default.post(name: .watchedStateChanged, object: nil)
    }

    private func markSeasonWatched() async {
        guard let provider = context?.provider, !isUpdatingWatched else { return }
        isUpdatingWatched = true
        defer { isUpdatingWatched = false }
        await provider.setWatched(ratingKey: season.ratingKey)
        episodes = (try? await provider.fetchEpisodes(season: season)) ?? episodes
        NotificationCenter.default.post(name: .watchedStateChanged, object: nil)
    }

    private func markSeasonUnwatched() async {
        guard let provider = context?.provider, !isUpdatingWatched else { return }
        isUpdatingWatched = true
        defer { isUpdatingWatched = false }
        await provider.setUnwatched(ratingKey: season.ratingKey)
        episodes = (try? await provider.fetchEpisodes(season: season)) ?? episodes
        NotificationCenter.default.post(name: .watchedStateChanged, object: nil)
    }

    private func loadEpisodes() async {
        guard let provider = context?.provider else { isLoading = false; return }
        isLoading = true
        episodes = (try? await provider.fetchEpisodes(season: season)) ?? []
        isLoading = false
    }
}

/// Episode detail as a marquee sheet: hero with show overline, Play/Resume,
/// prev/next within the season, breadcrumbs, up-next, metadata. Same data
/// flow as the old EpisodeDetailView, including the synthetic-season fetch.
struct EpisodeDetailScreen: View {
    let context: MediaContext?
    let onPlay: (PlexPlayable) -> Void

    @State private var episode: PlexEpisode
    @State private var fullMeta: PlexFullMetadata?
    @State private var show: PlexShow?
    @State private var libraries: [PlexLibrary] = []
    @State private var seasonEpisodes: [PlexEpisode] = []
    @State private var presentedShow: PlexShow?
    @State private var presentedSeason: PlexSeason?
    @State private var presentedLibrary: PlexLibrary?
    @State private var isUpdatingWatched = false
    @State private var ambient: Color?

    @Environment(\.marquee) private var marquee

    init(episode: PlexEpisode, context: MediaContext?, onPlay: @escaping (PlexPlayable) -> Void) {
        self.context = context
        self.onPlay = onPlay
        self._episode = State(initialValue: episode)
    }

    var body: some View {
        ZStack(alignment: .top) {
            marquee.bg.ignoresSafeArea()

            ScreenGlow(tint: ambient ?? marquee.ember, isBreathing: false, intensity: 0.5)
                .frame(height: 480)
                .offset(y: -140)
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    BackdropHero(
                        title: episode.title,
                        overline: episode.grandparentTitle,
                        meta: heroMeta,
                        imageURL: heroURL,
                        height: 340
                    )

                    actionRow.padding(.horizontal, 24)

                    MetadataMatchButton(provider: context?.provider, ratingKey: episode.ratingKey)
                        .padding(.horizontal, 24)

                    if previousEpisode != nil || nextEpisodeInSeason != nil {
                        prevNextRow.padding(.horizontal, 24)
                    }

                    breadcrumbRow.padding(.horizontal, 24)

                    if let summary = episode.summary, !summary.isEmpty {
                        Text(summary)
                            .font(.marqueeUI(14))
                            .foregroundStyle(marquee.textSecondary)
                            .lineSpacing(3)
                            .padding(.horizontal, 24)
                    }

                    if let next = fullMeta?.nextEpisode {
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

                    if let meta = fullMeta {
                        metadataSection(meta).padding(.horizontal, 24)
                    }
                }
                .padding(.bottom, 32)
                .marqueeReadable()
            }
            .ignoresSafeArea(edges: .top)
        }
        .marqueeDetailClose()
        .marqueePresentationBackground()
        .task { await loadDetails() }
        .task(id: episode.ratingKey) { await resolveAmbient() }
        .sheet(item: $presentedShow) { show in
            ShowDetailScreen(show: show, context: context) { playable in
                presentedShow = nil
                onPlay(playable)
            }
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $presentedSeason) { season in
            SeasonDetailScreen(
                season: season,
                showThumbURL: showThumbURL,
                context: context
            ) { playable in
                presentedSeason = nil
                onPlay(playable)
            }
            .presentationDragIndicator(.visible)
            .marqueePresentationBackground()
        }
        .sheet(item: $presentedLibrary) { lib in
            LibraryGridScreen(library: lib, provider: context?.provider)
                .presentationDragIndicator(.visible)
                .marqueePresentationBackground()
        }
    }

    private var heroMeta: [String] {
        var items: [String] = []
        let label = episode.seasonEpisodeLabel
        if !label.isEmpty { items.append(label) }
        if let dur = episode.durationMillis { items.append(MarqueeFormat.duration(Double(dur) / 1000)) }
        if episode.isWatched { items.append("Watched") }
        return items
    }

    // MARK: - Action row

    private var actionRow: some View {
        HStack(spacing: 12) {
            EmberButton(
                title: episode.hasResume ? "Resume" : "Play",
                systemImage: episode.hasResume ? "play.circle" : "play.fill",
                tint: ambient
            ) {
                VideoPlayerViewModel.shared.selectedMediaIndex = 0
                onPlay(.episode(episode))
            }
            .frame(maxWidth: .infinity)

            WatchedGlyph(isWatched: episode.isWatched, isBusy: isUpdatingWatched) {
                Task { await toggleWatched() }
            }
            DetailDownloadButton(provider: context?.provider, item: .episode(episode))
        }
    }

    // MARK: - Prev / next

    private var prevNextRow: some View {
        HStack(spacing: 10) {
            prevNextButton(ep: previousEpisode, label: "Previous", icon: "chevron.left", isLeading: true)
            prevNextButton(ep: nextEpisodeInSeason, label: "Next", icon: "chevron.right", isLeading: false)
        }
    }

    private func prevNextButton(ep: PlexEpisode?, label: String, icon: String, isLeading: Bool) -> some View {
        Button {
            if let ep { navigateTo(ep) }
        } label: {
            HStack(spacing: 8) {
                if isLeading { Image(systemName: icon).font(.marqueeUI(12, weight: .semibold)) }
                VStack(alignment: isLeading ? .leading : .trailing, spacing: 2) {
                    Overline(label)
                    if let ep {
                        Text(ep.seasonEpisodeLabel.isEmpty ? ep.title : "\(ep.seasonEpisodeLabel) · \(ep.title)")
                            .font(.marqueeUI(14, weight: .medium))
                            .foregroundStyle(marquee.text)
                            .lineLimit(1)
                    } else {
                        Text("—")
                            .font(.marqueeUI(14))
                            .foregroundStyle(marquee.textTertiary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: isLeading ? .leading : .trailing)
                if !isLeading { Image(systemName: icon).font(.marqueeUI(12, weight: .semibold)) }
            }
            .foregroundStyle(marquee.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background {
                MarqueeChrome(
                    shape: .rounded(Marquee.radiusInner),
                    fill: marquee.bgElevated,
                    stroke: marquee.hairline,
                    tint: marquee.bgElevated
                )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .disabled(ep == nil)
        .opacity(ep == nil ? 0.4 : 1)
    }

    // MARK: - Breadcrumbs

    private var breadcrumbRow: some View {
        VStack(spacing: 0) {
            if let title = episode.grandparentTitle {
                BreadcrumbButton(
                    icon: "tv",
                    label: "Go to Show",
                    value: title,
                    isEnabled: episode.grandparentRatingKey != nil
                ) {
                    Task { await openShow() }
                }
                Divider().overlay(marquee.hairline)
            }
            BreadcrumbButton(
                icon: "rectangle.stack",
                label: "Go to Season",
                value: seasonValueText,
                isEnabled: episode.parentRatingKey != nil
            ) {
                openSeason()
            }
            if let lib = libraryForEpisode {
                Divider().overlay(marquee.hairline)
                BreadcrumbButton(icon: lib.kind.systemImage, label: "Go to Library", value: lib.title) {
                    presentedLibrary = lib
                }
            }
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

    private var seasonValueText: String {
        if let title = episode.parentTitle, !title.isEmpty { return title }
        if let i = episode.parentIndex { return "Season \(i)" }
        return "Season"
    }

    // MARK: - Metadata

    private func metadataSection(_ meta: PlexFullMetadata) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if !meta.genres.isEmpty { DetailTagRow(label: "Genres", tags: meta.genres) }
            if !meta.directors.isEmpty { DetailMetaRow(label: "Director", value: meta.directors.joined(separator: ", ")) }
            if !meta.writers.isEmpty { DetailMetaRow(label: "Writer", value: meta.writers.joined(separator: ", ")) }
            if let version = meta.versions.first {
                DetailMetaRow(label: "Quality", value: version.displayLabel)
            }
            if !meta.cast.isEmpty { CastStrip(cast: meta.cast) }
            if let rating = meta.audienceRating { DetailMetaRow(label: "Rating", value: String(format: "%.1f / 10", rating)) }
        }
    }

    // MARK: - Loading

    private func loadDetails() async {
        guard let provider = context?.provider else { return }
        let episodeKey = episode.ratingKey
        let showKey = episode.grandparentRatingKey
        let seasonKey = episode.parentRatingKey
        let parentIndex = episode.parentIndex
        let grandparentTitle = episode.grandparentTitle
        let needsLibraries = episode.librarySectionID != nil && libraries.isEmpty

        async let metaTask: PlexFullMetadata? = try? provider.fetchFullMetadata(
            ratingKey: episodeKey,
            includeNextEpisode: true
        )

        fullMeta = await metaTask

        if let key = showKey,
           case .show(let s) = try? await provider.fetchItem(ratingKey: key) {
            show = s
        }

        if let key = seasonKey, !key.isEmpty {
            let synthetic = PlexSeason(
                id: key, ratingKey: key, title: "",
                index: parentIndex,
                leafCount: nil, viewedLeafCount: nil,
                thumbPath: nil, artPath: nil,
                parentRatingKey: showKey,
                parentTitle: grandparentTitle
            )
            seasonEpisodes = (try? await provider.fetchEpisodes(season: synthetic)) ?? []
        }

        if needsLibraries {
            libraries = (try? await provider.fetchLibraries()) ?? []
        }
    }

    private func reloadAfterNavigate() async {
        guard let provider = context?.provider else { return }
        fullMeta = try? await provider.fetchFullMetadata(
            ratingKey: episode.ratingKey,
            includeNextEpisode: true
        )
    }

    private func navigateTo(_ ep: PlexEpisode) {
        episode = ep
        fullMeta = nil
        Task { await reloadAfterNavigate() }
    }

    // MARK: - Derived

    private var currentIndex: Int? {
        seasonEpisodes.firstIndex(where: { $0.ratingKey == episode.ratingKey })
    }

    private var previousEpisode: PlexEpisode? {
        guard let i = currentIndex, i > 0 else { return nil }
        return seasonEpisodes[i - 1]
    }

    private var nextEpisodeInSeason: PlexEpisode? {
        guard let i = currentIndex, i < seasonEpisodes.count - 1 else { return nil }
        return seasonEpisodes[i + 1]
    }

    private var libraryForEpisode: PlexLibrary? {
        guard let id = episode.librarySectionID else { return nil }
        return libraries.first(where: { $0.id == id })
    }

    private func openShow() async {
        if let show {
            presentedShow = show
            return
        }
        guard let provider = context?.provider, let key = episode.grandparentRatingKey else { return }
        if case .show(let s) = try? await provider.fetchItem(ratingKey: key) {
            show = s
            presentedShow = s
        }
    }

    private func openSeason() {
        guard let key = episode.parentRatingKey, !key.isEmpty else { return }
        presentedSeason = PlexSeason(
            id: key,
            ratingKey: key,
            title: seasonValueText,
            index: episode.parentIndex,
            leafCount: nil,
            viewedLeafCount: nil,
            thumbPath: nil,
            artPath: nil,
            parentRatingKey: episode.grandparentRatingKey,
            parentTitle: episode.grandparentTitle
        )
    }

    private func toggleWatched() async {
        guard let provider = context?.provider, !isUpdatingWatched else { return }
        isUpdatingWatched = true
        defer { isUpdatingWatched = false }
        if episode.isWatched {
            await provider.setUnwatched(ratingKey: episode.ratingKey)
        } else {
            await provider.setWatched(ratingKey: episode.ratingKey)
        }
        if case .episode(let fresh) = try? await provider.fetchItem(ratingKey: episode.ratingKey) {
            episode = fresh
        }
        NotificationCenter.default.post(name: .watchedStateChanged, object: nil)
    }

    // MARK: - Helpers

    private var heroURL: URL? {
        let path = episode.artPath ?? episode.thumbPath
        guard let path else { return nil }
        return context?.provider.imageURL(path: path, width: 800, height: 450)
    }

    private var showThumbURL: URL? {
        guard let path = show?.thumbPath ?? episode.grandparentThumbPath else { return nil }
        return context?.provider.imageURL(path: path, width: 200, height: 280)
    }

    private func nextThumbURL(_ ep: PlexEpisode) -> URL? {
        guard let path = ep.thumbPath else { return nil }
        return context?.provider.imageURL(path: path, width: 240, height: 135)
    }

    private func resolveAmbient() async {
        ambient = await AmbientColorStore.shared.resolve(id: episode.ratingKey, artworkURL: heroURL)
    }
}
