import SwiftUI

/// Movie detail as a marquee sheet: backdrop hero washed in the movie's
/// ambient color, Play/Resume, watched + download controls, version picker,
/// synopsis, and full metadata. Same data flow as the old MovieDetailView.
struct MovieDetailScreen: View {
    let context: MediaContext?
    /// Receives the movie and the chosen version's media index.
    let onPlay: (PlexPlayable, Int) -> Void

    @State private var movie: PlexMovie
    @State private var fullMeta: PlexFullMetadata?
    @State private var selectedVersionIndex: Int = 0
    @State private var isUpdatingWatched = false
    @State private var ambient: Color?

    @Environment(\.marquee) private var marquee

    init(movie: PlexMovie, context: MediaContext?, onPlay: @escaping (PlexPlayable, Int) -> Void) {
        self.context = context
        self.onPlay = onPlay
        self._movie = State(initialValue: movie)
    }

    private var artURL: URL? {
        guard let path = movie.artPath ?? movie.thumbPath else { return nil }
        return context?.provider.imageURL(path: path, width: 800, height: 450)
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
                        title: movie.title,
                        meta: heroMeta,
                        imageURL: artURL,
                        height: 360
                    )

                    actionRow.padding(.horizontal, 24)

                    MetadataMatchButton(provider: context?.provider, ratingKey: movie.ratingKey)
                        .padding(.horizontal, 24)

                    if let meta = fullMeta, meta.versions.count > 1 {
                        versionPicker(meta.versions).padding(.horizontal, 24)
                    }

                    if let summary = movie.summary, !summary.isEmpty {
                        Text(summary)
                            .font(.marqueeUI(14))
                            .foregroundStyle(marquee.textSecondary)
                            .lineSpacing(3)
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
        .task { await loadFullMeta() }
        .task(id: movie.ratingKey) { await resolveAmbient() }
    }

    static func mediaIndex(forVersionAt position: Int, in versions: [PlexMediaVersion]?) -> Int {
        guard let versions, versions.indices.contains(position) else { return 0 }
        return versions[position].mediaIndex
    }

    private var heroMeta: [String] {
        var items: [String] = []
        if let year = movie.year { items.append(String(year)) }
        if let rating = movie.contentRating { items.append(rating) }
        if let dur = movie.durationMillis { items.append(MarqueeFormat.duration(Double(dur) / 1000)) }
        return items
    }

    private var actionRow: some View {
        HStack(spacing: 12) {
            EmberButton(
                title: movie.hasResume ? "Resume" : "Play",
                systemImage: movie.hasResume ? "play.circle" : "play.fill",
                tint: ambient
            ) {
                onPlay(.movie(movie), Self.mediaIndex(forVersionAt: selectedVersionIndex, in: fullMeta?.versions))
            }
            .frame(maxWidth: .infinity)

            WatchedGlyph(isWatched: movie.isWatched, isBusy: isUpdatingWatched) {
                Task { await toggleWatched() }
            }
            DetailDownloadButton(provider: context?.provider, item: .movie(movie))
        }
    }

    private func versionPicker(_ versions: [PlexMediaVersion]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Overline("Version")
            Menu {
                ForEach(versions.indices, id: \.self) { i in
                    Button {
                        selectedVersionIndex = i
                    } label: {
                        if i == selectedVersionIndex {
                            Label(versions[i].displayLabel, systemImage: "checkmark")
                        } else {
                            Text(versions[i].displayLabel)
                        }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "film")
                        .foregroundStyle(marquee.ember)
                    Text(versions[min(selectedVersionIndex, versions.count - 1)].displayLabel)
                        .foregroundStyle(marquee.text)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.marqueeUI(11, weight: .semibold))
                        .foregroundStyle(marquee.textTertiary)
                }
                .font(.marqueeUI(14))
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background {
                    MarqueeChrome(
                        shape: .rounded(Marquee.radiusInner),
                        fill: marquee.bgElevated,
                        stroke: marquee.hairline,
                        tint: marquee.bgElevated
                    )
                }
            }
        }
    }

    private func metadataSection(_ meta: PlexFullMetadata) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if !meta.genres.isEmpty {
                DetailTagRow(label: "Genres", tags: meta.genres)
            }
            if !meta.directors.isEmpty {
                DetailMetaRow(label: "Director", value: meta.directors.joined(separator: ", "))
            }
            if !meta.cast.isEmpty {
                CastStrip(cast: meta.cast)
            }
            if let studio = meta.studio {
                DetailMetaRow(label: "Studio", value: studio)
            }
            if let rating = meta.audienceRating {
                DetailMetaRow(label: "Rating", value: String(format: "%.1f / 10", rating))
            }
        }
    }

    private func toggleWatched() async {
        guard let provider = context?.provider, !isUpdatingWatched else { return }
        isUpdatingWatched = true
        defer { isUpdatingWatched = false }
        if movie.isWatched {
            await provider.setUnwatched(ratingKey: movie.ratingKey)
        } else {
            await provider.setWatched(ratingKey: movie.ratingKey)
        }
        if case .movie(let fresh) = try? await provider.fetchItem(ratingKey: movie.ratingKey) {
            movie = fresh
        }
        NotificationCenter.default.post(name: .watchedStateChanged, object: nil)
    }

    private func loadFullMeta() async {
        guard let provider = context?.provider else { return }
        fullMeta = try? await provider.fetchFullMetadata(ratingKey: movie.ratingKey, includeNextEpisode: false)
    }

    private func resolveAmbient() async {
        ambient = await AmbientColorStore.shared.resolve(id: movie.ratingKey, artworkURL: artURL)
    }
}
