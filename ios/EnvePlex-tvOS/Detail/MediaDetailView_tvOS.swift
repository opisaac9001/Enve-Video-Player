import SwiftUI

@MainActor
private func presentPlayer(
    _ playable: PlexPlayable,
    provider: MediaProvider,
    mediaIndex: Int? = nil,
    audioTrackID: Int? = nil,
    subtitleTrackID: Int? = nil,
    startFromBeginning: Bool = false
) {
    Task {
        await VideoPlayerViewModel.shared.present(
            item: playable,
            context: MediaContext(provider: provider),
            mediaIndex: mediaIndex,
            audioTrackID: audioTrackID,
            subtitleTrackID: subtitleTrackID,
            startFromBeginning: startFromBeginning
        )
    }
}

struct MediaInfoStrip_tvOS: View {
    let version: PlexMediaVersion
    let audioLabel: String?
    @Environment(\.hearth) private var hearth

    private var specs: [String] {
        var out: [String] = []
        if let res = version.videoResolution, !res.isEmpty { out.append(res.uppercased()) }
        if let codec = version.videoCodec, !codec.isEmpty { out.append(codec.uppercased()) }
        if let audio = audioLabel, !audio.isEmpty { out.append(audio) }
        else if let ac = version.audioCodec, !ac.isEmpty { out.append(ac.uppercased()) }
        if let container = version.container?.uppercased(), !container.isEmpty { out.append(container) }
        if let kbps = version.bitrateKbps, kbps > 0 {
            out.append(kbps >= 1000 ? String(format: "%.1f Mbps", Double(kbps) / 1000) : "\(kbps) kbps")
        }
        if let bytes = version.partSizeBytes, bytes > 0 {
            out.append(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
        }
        return out
    }

    var body: some View {
        let specs = specs
        let split = (specs.count + 1) / 2
        ViewThatFits(in: .horizontal) {
            pills(specs)
            VStack(alignment: .leading, spacing: 12) {
                pills(Array(specs.prefix(split)))
                pills(Array(specs.dropFirst(split)))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Media info")
        .accessibilityValue(specs.joined(separator: ", "))
    }

    private func pills(_ items: [String]) -> some View {
        HStack(spacing: 12) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, spec in
                Text(spec)
                    .font(.hearthUI(17, weight: .semibold))
                    .foregroundStyle(hearth.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(hearth.bgElevated.opacity(0.7), in: Capsule())
                    .overlay { Capsule().stroke(hearth.hairline, lineWidth: 1) }
            }
        }
    }
}

struct RelatedRail_tvOS: View {
    let title: String
    let items: [PlexHubItem]
    let provider: MediaProvider
    let onOpen: (PlexHubItem) -> Void
    @Environment(\.hearth) private var hearth

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline_tvOS(title, color: hearth.text)
            ScrollView(.horizontal) {
                HStack(spacing: TVMetrics.cardGap) {
                    ForEach(items) { item in
                        PosterCard_tvOS(
                            title: item.title,
                            subtitle: item.subtitle,
                            imageURL: imageURL(for: item),
                            watched: item.isWatched
                        ) { onOpen(item) }
                        .accessibilityIdentifier("detail.related.\(item.id)")
                    }
                }
                .padding(.vertical, 28)
            }
            .scrollClipDisabled()
        }
        .focusSection()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.related")
        .task(id: artworkURLs) {
            await RemoteImageCache_tvOS.shared.prefetch(artworkURLs)
        }
    }

    private var artworkURLs: [URL] { items.compactMap(imageURL(for:)) }

    private func imageURL(for item: PlexHubItem) -> URL? {
        item.thumbnailKey.flatMap { provider.imageURL(path: $0, width: 300, height: 450) }
    }
}

struct MediaDetailView_tvOS: View {
    let route: DetailRoute_tvOS
    var onOpenDetail: (DetailRoute_tvOS) -> Void = { _ in }
    var onClose: () -> Void = {}

    var body: some View {
        Group {
            switch route.item {
            case .movie(let movie):
                MovieDetailView_tvOS(movie: movie, provider: route.provider, onOpenDetail: onOpenDetail)
            case .show(let show):
                ShowDetailView_tvOS(
                    show: show,
                    provider: route.provider,
                    preferredSeasonRatingKey: route.preferredSeasonRatingKey,
                    onOpenDetail: onOpenDetail
                )
            case .episode(let episode):
                EpisodeDetailView_tvOS(episode: episode, provider: route.provider, onOpenDetail: onOpenDetail)
            case .album:
                PlaceholderScreen_tvOS(title: route.item.title)
            }
        }
        .onExitCommand {
            onClose()
        }
    }
}

private struct DetailBackdrop_tvOS<Content: View>: View {
    let imageURL: URL?
    @ViewBuilder let content: () -> Content
    @Environment(\.hearth) private var hearth

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            hearth.bg.ignoresSafeArea()
            RemoteImage_tvOS(url: imageURL) { Color.clear }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()
            .overlay {
                ZStack {
                    hearth.bg.opacity(0.22)
                    LinearGradient(
                        colors: [hearth.bg.opacity(0.1), hearth.bg.opacity(0.72), hearth.bg],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    LinearGradient(
                        colors: [hearth.bg.opacity(0.85), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                }
                .ignoresSafeArea()
            }
            content()
        }
    }
}

private struct RatingBadge_tvOS: View {
    let systemImage: String
    let value: Double
    var tint: Color = .yellow
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage).foregroundStyle(tint)
            Text(String(format: "%.1f", value))
        }
        .font(.hearthUI(22, weight: .semibold))
        .fixedSize()
    }
}

private struct DetailMetaRow_tvOS: View {
    let meta: String
    var audienceRating: Double?
    var criticRating: Double?
    @Environment(\.hearth) private var hearth

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 22) {
                metaText
                badges
            }
            VStack(alignment: .leading, spacing: 10) {
                metaText
                badges
            }
        }
    }

    private var metaText: some View {
        Text(meta)
            .font(.hearthUI(22))
            .foregroundStyle(hearth.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var badges: some View {
        HStack(spacing: 22) {
            if let audienceRating, audienceRating > 0 {
                RatingBadge_tvOS(systemImage: "star.fill", value: audienceRating)
                    .accessibilityLabel("Audience rating \(String(format: "%.1f", audienceRating))")
            }
            if let criticRating, criticRating > 0 {
                RatingBadge_tvOS(systemImage: "checkmark.seal.fill", value: criticRating, tint: hearth.ember)
                    .accessibilityLabel("Critic rating \(String(format: "%.1f", criticRating))")
            }
        }
        .foregroundStyle(hearth.text)
    }
}

private struct DetailArtwork_tvOS: View {
    let url: URL?
    let width: CGFloat
    let height: CGFloat
    var systemImage = "film"
    var progress: Double? = nil
    @Environment(\.hearth) private var hearth

    var body: some View {
        ZStack(alignment: .bottom) {
            RemoteImage_tvOS(url: url) {
                ZStack {
                    hearth.bgElevated
                    Image(systemName: systemImage)
                        .font(.system(size: 54))
                        .foregroundStyle(hearth.textTertiary)
                }
            }
            .frame(width: width, height: height)
            .clipped()

            if let progress, progress > 0.01, progress < 0.99 {
                TVProgressBar_tvOS(fraction: progress)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: HearthTokens.radiusCover, style: .continuous))
        .dvdCase(cornerRadius: HearthTokens.radiusCover)
        .shadow(color: .black.opacity(0.6), radius: 24, y: 14)
        .accessibilityHidden(true)
    }
}

private struct DetailTitle_tvOS: View {
    let text: String
    var size: CGFloat = 68
    @Environment(\.hearth) private var hearth

    var body: some View {
        Text(text)
            .font(.hearthDisplay(size))
            .foregroundStyle(hearth.text)
            .lineLimit(2)
            .minimumScaleFactor(0.75)
            .fixedSize(horizontal: false, vertical: true)
            .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("detail.title")
    }
}

private struct DetailSynopsis_tvOS: View {
    let title: String
    let text: String
    var lineLimit = 3
    @State private var isPresented = false
    @Environment(\.hearth) private var hearth

    var body: some View {
        Button { isPresented = true } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text(text)
                    .font(.hearthUI(22))
                    .foregroundStyle(hearth.text.opacity(0.92))
                    .lineLimit(lineLimit)
                    .multilineTextAlignment(.leading)
                Text("Read More")
                    .font(.hearthUI(17, weight: .semibold))
                    .foregroundStyle(hearth.ember)
            }
            .frame(maxWidth: 1100, alignment: .leading)
        }
        .buttonStyle(SynopsisButtonStyle())
        .accessibilityLabel("Synopsis")
        .accessibilityValue(text)
        .accessibilityHint("Shows the full synopsis")
        .accessibilityIdentifier("detail.synopsis")
        .sheet(isPresented: $isPresented) {
            SynopsisSheet_tvOS(title: title, text: text)
        }
    }
}

private struct SynopsisButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Content(configuration: configuration)
    }

    private struct Content: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var isFocused
        @Environment(\.hearth) private var hearth

        var body: some View {
            configuration.label
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: HearthTokens.radiusInner, style: .continuous)
                        .fill(hearth.bgElevated.opacity(isFocused ? 0.9 : 0))
                        .overlay {
                            RoundedRectangle(cornerRadius: HearthTokens.radiusInner, style: .continuous)
                                .stroke(hearth.ember.opacity(isFocused ? 0.85 : 0), lineWidth: 2)
                        }
                )
                .padding(.horizontal, -22)
                .padding(.vertical, -16)
                .scaleEffect(isFocused ? 1.02 : (configuration.isPressed ? 0.99 : 1))
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }
    }
}

private struct SynopsisSheet_tvOS: View {
    let title: String
    let text: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.hearth) private var hearth

    private var paragraphs: [String] {
        text.components(separatedBy: .newlines).flatMap { paragraph -> [String] in
            var chunks: [String] = []
            var chunk = ""
            for word in paragraph.split(whereSeparator: \.isWhitespace) {
                if !chunk.isEmpty, chunk.count + word.count + 1 > 500 {
                    chunks.append(chunk)
                    chunk = ""
                }
                if !chunk.isEmpty { chunk += " " }
                chunk += word
            }
            if !chunk.isEmpty { chunks.append(chunk) }
            return chunks
        }
    }

    var body: some View {
        ZStack {
            hearth.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Overline_tvOS("Synopsis", color: hearth.ember)
                    Text(title)
                        .font(.hearthDisplay(52))
                        .foregroundStyle(hearth.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                        SynopsisParagraph_tvOS(text: paragraph)
                    }
                }
                .padding(.horizontal, 120)
                .padding(.vertical, 80)
                .frame(maxWidth: 1400, alignment: .leading)
            }
        }
        .accessibilityIdentifier("detail.synopsis.sheet")
        .onExitCommand { dismiss() }
    }
}

private struct SynopsisParagraph_tvOS: View {
    let text: String
    @FocusState private var isFocused: Bool
    @Environment(\.hearth) private var hearth

    var body: some View {
        Text(text)
            .font(.hearthUI(28))
            .lineSpacing(6)
            .foregroundStyle(hearth.text)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: HearthTokens.radiusInner, style: .continuous)
                    .fill(hearth.bgElevated.opacity(isFocused ? 0.8 : 0))
            )
            .padding(.horizontal, -22)
            .focusable()
            .focused($isFocused)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

struct CastRail_tvOS: View {
    let cast: [PlexCastMember]
    let imageURL: (String) -> URL?
    @Environment(\.hearth) private var hearth

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Overline_tvOS("Cast & Crew", color: hearth.text)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 28) {
                    ForEach(cast) { member in
                        CastMemberCard_tvOS(member: member, imageURL: member.thumbPath.flatMap(imageURL))
                    }
                }
                .padding(.vertical, 20)
            }
            .scrollClipDisabled()
        }
        .focusSection()
        .accessibilityIdentifier("detail.cast")
    }
}

// Focusable only so the remote can scroll the rail; there is no person page to open.
private struct CastMemberCard_tvOS: View {
    let member: PlexCastMember
    let imageURL: URL?
    @FocusState private var isFocused: Bool
    @Environment(\.hearth) private var hearth

    var body: some View {
        VStack(spacing: 10) {
            RemoteImage_tvOS(url: imageURL) {
                ZStack {
                    hearth.bgElevated
                    Image(systemName: "person.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(hearth.textTertiary)
                }
            }
            .frame(width: 150, height: 150)
            .clipShape(Circle())
            .overlay {
                Circle().stroke(isFocused ? hearth.text : hearth.hairline, lineWidth: isFocused ? 4 : 1)
            }
            .scaleEffect(isFocused ? 1.1 : 1)
            .shadow(color: .black.opacity(isFocused ? 0.5 : 0), radius: 14, y: 8)

            VStack(spacing: 2) {
                Text(member.name)
                    .font(.hearthUI(18, weight: .medium))
                    .foregroundStyle(hearth.text)
                    .lineLimit(1)
                if let role = member.role, !role.isEmpty {
                    Text(role)
                        .font(.hearthUI(15))
                        .foregroundStyle(hearth.textSecondary)
                        .lineLimit(1)
                }
            }
            .frame(width: 170)
        }
        .focusable()
        .focused($isFocused)
        .animation(.easeOut(duration: 0.15), value: isFocused)
        .accessibilityElement(children: .combine)
    }
}

private func metaLine(_ parts: [String?]) -> String {
    parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "  ·  ")
}

private func durationLabel(_ millis: Int?) -> String? {
    guard let millis, millis > 0 else { return nil }
    let minutes = millis / 60000
    if minutes >= 60 { return "\(minutes / 60)h \(minutes % 60)m" }
    return "\(minutes)m"
}

private func remainingLabel(offset: Int?, duration: Int?) -> String? {
    guard let offset, let duration, offset > 0, duration > offset else { return nil }
    return durationLabel(duration - offset).map { "\($0) left" }
}

struct MovieDetailView_tvOS: View {
    let movie: PlexMovie
    let provider: MediaProvider
    var onOpenDetail: (DetailRoute_tvOS) -> Void = { _ in }
    @Environment(\.hearth) private var hearth

    @State private var metadata: PlexFullMetadata?
    @State private var isLoadingContext = true
    @State private var selectedMediaIndex = 0
    @State private var selectedAudioTrackID: Int?
    @State private var selectedSubtitleTrackID = PlexVideoTrack.subtitlesOffID
    @State private var showPlaybackOptions = false
    @State private var watchedOverride: Bool?
    @State private var related: [PlexHubItem] = []
    @FocusState private var playFocused: Bool

    private var directors: [String] { movie.directors.isEmpty ? (metadata?.directors ?? []) : movie.directors }

    private var isWatched: Bool { watchedOverride ?? movie.isWatched }

    private var selectedVersion: PlexMediaVersion? {
        let versions = metadata?.versions ?? movie.versions
        return versions.first(where: { $0.mediaIndex == selectedMediaIndex }) ?? versions.first
    }

    private var selectedAudioTitle: String? {
        metadata?.audioTracks.first(where: { $0.id == selectedAudioTrackID })?.displayTitle
    }

    private var selectedSubtitleTitle: String? {
        metadata?.subtitleTracks.first(where: { $0.id == selectedSubtitleTrackID })?.displayTitle
    }

    private var selectedVersionTitle: String? {
        metadata?.versions.first(where: { $0.mediaIndex == selectedMediaIndex })?.displayLabel
    }

    private var playbackSummary: String? {
        guard metadata != nil else { return nil }
        return metaLine([
            selectedVersionTitle,
            selectedAudioTitle,
            selectedSubtitleTrackID == PlexVideoTrack.subtitlesOffID ? "Subtitles Off" : selectedSubtitleTitle
        ])
    }

    private var cast: [PlexCastMember] {
        movie.cast.isEmpty ? (metadata?.cast ?? []) : movie.cast
    }

    var body: some View {
        DetailBackdrop_tvOS(imageURL: provider.imageURL(path: movie.artPath ?? movie.thumbPath ?? "", width: 1920, height: 1080)) {
            ScrollView {
                VStack(alignment: .leading, spacing: 48) {
                    HStack(alignment: .top, spacing: 56) {
                        DetailArtwork_tvOS(
                            url: provider.imageURL(path: movie.thumbPath ?? "", width: 400, height: 600),
                            width: 320,
                            height: 480
                        )

                        VStack(alignment: .leading, spacing: 22) {
                            DetailTitle_tvOS(text: movie.title)

                            DetailMetaRow_tvOS(
                                meta: metaLine([
                                    movie.year.map(String.init),
                                    durationLabel(selectedVersion?.durationMillis ?? movie.durationMillis),
                                    movie.contentRating,
                                    movie.genres.prefix(3).joined(separator: ", "),
                                    movie.hasResume ? remainingLabel(offset: movie.viewOffsetMillis, duration: movie.durationMillis) : nil
                                ]),
                                audienceRating: movie.audienceRating,
                                criticRating: movie.criticRating
                            )

                            movieActionRow
                                .focusSection()

                            if let playbackSummary {
                                Text(playbackSummary)
                                    .font(.hearthUI(18, weight: .medium))
                                    .foregroundStyle(hearth.textSecondary)
                                    .lineLimit(2)
                                    .frame(maxWidth: 900, alignment: .leading)
                            }

                            if let summary = movie.summary, !summary.isEmpty {
                                DetailSynopsis_tvOS(title: movie.title, text: summary)
                            }

                            if !directors.isEmpty {
                                Text(metaLine([directors.count == 1 ? "Director" : "Directors", directors.prefix(3).joined(separator: ", ")]))
                                    .font(.hearthUI(18))
                                    .foregroundStyle(hearth.textSecondary)
                            }

                            if let version = selectedVersion {
                                MediaInfoStrip_tvOS(version: version, audioLabel: selectedAudioTitle)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if !cast.isEmpty {
                        CastRail_tvOS(cast: cast) { provider.imageURL(path: $0, width: 300, height: 300) }
                    }

                    if !related.isEmpty {
                        RelatedRail_tvOS(title: "More Like This", items: related, provider: provider) { item in
                            onOpenDetail(DetailRoute_tvOS(item: item, provider: provider))
                        }
                    }
                }
                .padding(.horizontal, 80)
                .padding(.top, 120)
                .padding(.bottom, 90)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultFocus($playFocused, true)
        }
        .task(id: movie.id) { await loadContext() }
        .onReceive(NotificationCenter.default.publisher(for: .playbackSessionEnded)) { _ in
            Task { await loadContext() }
        }
        .sheet(isPresented: $showPlaybackOptions) {
            PlaybackOptionsSheet_tvOS(
                title: movie.title,
                metadata: metadata,
                selectedMediaIndex: $selectedMediaIndex,
                selectedAudioTrackID: $selectedAudioTrackID,
                selectedSubtitleTrackID: $selectedSubtitleTrackID
            )
        }
    }

    private var movieActionRow: some View {
        HStack(spacing: 18) {
            Button {
                presentPlayer(
                    .movie(movie),
                    provider: provider,
                    mediaIndex: selectedMediaIndex,
                    audioTrackID: selectedAudioTrackID,
                    subtitleTrackID: selectedSubtitleTrackID
                )
            } label: {
                Label(movie.hasResume ? "Resume" : "Play", systemImage: "play.fill")
            }
            .buttonStyle(.envePrimary)
            .focused($playFocused)
            .accessibilityIdentifier("detail.play")

            if movie.hasResume {
                Button {
                    presentPlayer(
                        .movie(movie),
                        provider: provider,
                        mediaIndex: selectedMediaIndex,
                        audioTrackID: selectedAudioTrackID,
                        subtitleTrackID: selectedSubtitleTrackID,
                        startFromBeginning: true
                    )
                } label: {
                    Label("Start Over", systemImage: "gobackward")
                }
                .buttonStyle(.enveSecondary)
                .accessibilityIdentifier("detail.startOver")
            }

            Button {
                let target = !isWatched
                watchedOverride = target
                Task {
                    if target { await provider.setWatched(ratingKey: movie.ratingKey) }
                    else { await provider.setUnwatched(ratingKey: movie.ratingKey) }
                }
            } label: {
                Label(isWatched ? "Watched" : "Mark Watched", systemImage: isWatched ? "checkmark.circle.fill" : "circle")
            }
            .buttonStyle(.enveSecondary)
            .accessibilityIdentifier("detail.watched")

            Button {
                showPlaybackOptions = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.headline.weight(.bold))
                    .frame(width: 72, height: 52)
            }
            .buttonStyle(.enveSecondary)
            .disabled(isLoadingContext)
            .accessibilityLabel("Playback Options")
            .accessibilityIdentifier("detail.options")
        }
    }

    private func loadContext() async {
        isLoadingContext = true
        defer { isLoadingContext = false }

        metadata = try? await provider.fetchFullMetadata(ratingKey: movie.ratingKey, includeNextEpisode: false)
        if let metadata {
            selectedMediaIndex = metadata.versions.first?.mediaIndex ?? movie.versions.first?.mediaIndex ?? 0
            selectedAudioTrackID = PlaybackPreferences.audioSelection(from: metadata.audioTracks)
            selectedSubtitleTrackID = PlaybackPreferences.subtitleSelection(from: metadata.subtitleTracks)
        } else {
            selectedMediaIndex = movie.versions.first?.mediaIndex ?? 0
        }
        related = (try? await provider.fetchRelated(ratingKey: movie.ratingKey, limit: 20)) ?? []
    }
}

struct EpisodeDetailView_tvOS: View {
    let episode: PlexEpisode
    let provider: MediaProvider
    var onOpenDetail: (DetailRoute_tvOS) -> Void = { _ in }

    @State private var metadata: PlexFullMetadata?
    @State private var relatedShow: PlexShow?
    @State private var isLoadingContext = true
    @State private var selectedMediaIndex = 0
    @State private var selectedAudioTrackID: Int?
    @State private var selectedSubtitleTrackID = PlexVideoTrack.subtitlesOffID
    @State private var showPlaybackOptions = false
    @State private var watchedOverride: Bool?

    @FocusState private var playFocused: Bool
    @Environment(\.hearth) private var hearth

    private var isWatched: Bool { watchedOverride ?? episode.isWatched }

    private var selectedVersion: PlexMediaVersion? {
        let versions = metadata?.versions ?? episode.versions
        return versions.first(where: { $0.mediaIndex == selectedMediaIndex }) ?? versions.first
    }

    private var selectedAudioTitle: String? {
        metadata?.audioTracks.first(where: { $0.id == selectedAudioTrackID })?.displayTitle
    }

    private var selectedSubtitleTitle: String? {
        metadata?.subtitleTracks.first(where: { $0.id == selectedSubtitleTrackID })?.displayTitle
    }

    private var selectedVersionTitle: String? {
        metadata?.versions.first(where: { $0.mediaIndex == selectedMediaIndex })?.displayLabel
    }

    private var playbackSummary: String? {
        guard metadata != nil else { return nil }
        return metaLine([
            selectedVersionTitle,
            selectedAudioTitle,
            selectedSubtitleTrackID == PlexVideoTrack.subtitlesOffID ? "Subtitles Off" : selectedSubtitleTitle
        ])
    }

    var body: some View {
        DetailBackdrop_tvOS(imageURL: provider.imageURL(path: episode.artPath ?? episode.thumbPath ?? episode.grandparentThumbPath ?? "", width: 1920, height: 1080)) {
            ScrollView {
                VStack(alignment: .leading, spacing: 48) {
                    HStack(alignment: .top, spacing: 56) {
                        DetailArtwork_tvOS(
                            url: provider.imageURL(path: episode.thumbPath ?? episode.artPath ?? "", width: 960, height: 540),
                            width: 480,
                            height: 270,
                            systemImage: "tv",
                            progress: episode.progressFraction
                        )

                        VStack(alignment: .leading, spacing: 22) {
                            if let show = episode.grandparentTitle {
                                Overline_tvOS(show, color: hearth.ember)
                            }
                            DetailTitle_tvOS(text: episode.title, size: 60)

                            DetailMetaRow_tvOS(
                                meta: metaLine([
                                    episode.seasonEpisodeLabel,
                                    durationLabel(selectedVersion?.durationMillis ?? episode.durationMillis),
                                    metadata?.contentRating,
                                    episode.hasResume ? remainingLabel(offset: episode.viewOffsetMillis, duration: episode.durationMillis) : nil
                                ]),
                                audienceRating: metadata?.audienceRating,
                                criticRating: metadata?.criticRating
                            )

                            actionRow
                                .focusSection()

                            if let playbackSummary {
                                Text(playbackSummary)
                                    .font(.hearthUI(18, weight: .medium))
                                    .foregroundStyle(hearth.textSecondary)
                                    .lineLimit(2)
                                    .frame(maxWidth: 900, alignment: .leading)
                            }

                            if let summary = episode.summary, !summary.isEmpty {
                                DetailSynopsis_tvOS(title: episode.title, text: summary)
                            }

                            if let version = selectedVersion {
                                MediaInfoStrip_tvOS(version: version, audioLabel: selectedAudioTitle)
                            }

                            navigationRow
                                .focusSection()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let cast = metadata?.cast, !cast.isEmpty {
                        CastRail_tvOS(cast: cast) { provider.imageURL(path: $0, width: 300, height: 300) }
                    }
                }
                .padding(.horizontal, 80)
                .padding(.top, 120)
                .padding(.bottom, 90)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultFocus($playFocused, true)
        }
        .task(id: episode.id) { await loadContext() }
        .sheet(isPresented: $showPlaybackOptions) {
            PlaybackOptionsSheet_tvOS(
                title: episode.title,
                metadata: metadata,
                selectedMediaIndex: $selectedMediaIndex,
                selectedAudioTrackID: $selectedAudioTrackID,
                selectedSubtitleTrackID: $selectedSubtitleTrackID
            )
        }
    }

    private var actionRow: some View {
        HStack(spacing: 18) {
            Button {
                presentPlayer(
                    .episode(episode),
                    provider: provider,
                    mediaIndex: selectedMediaIndex,
                    audioTrackID: selectedAudioTrackID,
                    subtitleTrackID: selectedSubtitleTrackID
                )
            } label: {
                Label(episode.hasResume ? "Resume" : "Play", systemImage: "play.fill")
            }
            .buttonStyle(.envePrimary)
            .focused($playFocused)
            .accessibilityIdentifier("detail.play")

            if episode.hasResume {
                Button {
                    presentPlayer(
                        .episode(episode),
                        provider: provider,
                        mediaIndex: selectedMediaIndex,
                        audioTrackID: selectedAudioTrackID,
                        subtitleTrackID: selectedSubtitleTrackID,
                        startFromBeginning: true
                    )
                } label: {
                    Label("Start Over", systemImage: "gobackward")
                }
                .buttonStyle(.enveSecondary)
                .accessibilityIdentifier("detail.startOver")
            }

            Button {
                let target = !isWatched
                watchedOverride = target
                Task {
                    if target { await provider.setWatched(ratingKey: episode.ratingKey) }
                    else { await provider.setUnwatched(ratingKey: episode.ratingKey) }
                }
            } label: {
                Label(isWatched ? "Watched" : "Mark Watched", systemImage: isWatched ? "checkmark.circle.fill" : "circle")
            }
            .buttonStyle(.enveSecondary)
            .accessibilityIdentifier("detail.watched")

            Button {
                showPlaybackOptions = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.headline.weight(.bold))
                    .frame(width: 72, height: 52)
            }
            .buttonStyle(.enveSecondary)
            .disabled(isLoadingContext)
            .accessibilityLabel("Playback Options")
            .accessibilityIdentifier("detail.options")
        }
    }

    private var navigationRow: some View {
        HStack(spacing: 18) {
            Button {
                guard let relatedShow else { return }
                onOpenDetail(DetailRoute_tvOS(item: .show(relatedShow), provider: provider))
            } label: {
                Label("Go to Show", systemImage: "tv")
            }
            .buttonStyle(.enveSecondary)
            .disabled(relatedShow == nil)
            .accessibilityIdentifier("detail.goToShow")

            Button {
                guard let relatedShow, let seasonKey = episode.parentRatingKey else { return }
                onOpenDetail(
                    DetailRoute_tvOS(
                        item: .show(relatedShow),
                        provider: provider,
                        preferredSeasonRatingKey: seasonKey
                    )
                )
            } label: {
                Label("Go to Season", systemImage: "square.stack")
            }
            .buttonStyle(.enveSecondary)
            .disabled(relatedShow == nil || episode.parentRatingKey == nil)
            .accessibilityIdentifier("detail.goToSeason")
        }
    }

    private func loadContext() async {
        isLoadingContext = true
        defer { isLoadingContext = false }

        async let metadataTask = try? provider.fetchFullMetadata(ratingKey: episode.ratingKey, includeNextEpisode: false)
        async let showTask = fetchShow()

        let loadedMetadata = await metadataTask
        metadata = loadedMetadata
        if let loadedMetadata {
            selectedMediaIndex = loadedMetadata.versions.first?.mediaIndex ?? 0
            selectedAudioTrackID = PlaybackPreferences.audioSelection(from: loadedMetadata.audioTracks)
            selectedSubtitleTrackID = PlaybackPreferences.subtitleSelection(from: loadedMetadata.subtitleTracks)
        }
        relatedShow = await showTask
    }

    private func fetchShow() async -> PlexShow? {
        guard let grandparentRatingKey = episode.grandparentRatingKey,
              let item = try? await provider.fetchItem(ratingKey: grandparentRatingKey) else {
            return nil
        }
        guard case .show(let show) = item else { return nil }
        return show
    }
}

private struct PlaybackOptionsSheet_tvOS: View {
    let title: String
    let metadata: PlexFullMetadata?
    @Binding var selectedMediaIndex: Int
    @Binding var selectedAudioTrackID: Int?
    @Binding var selectedSubtitleTrackID: Int

    @Environment(\.dismiss) private var dismiss
    @Environment(\.hearth) private var hearth

    var body: some View {
        ZStack {
            hearth.bg.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    header

                    if let metadata {
                        if !metadata.versions.isEmpty {
                            optionSection("Version") {
                                ForEach(metadata.versions) { version in
                                    optionButton(
                                        version.displayLabel,
                                        systemImage: selectedMediaIndex == version.mediaIndex ? "checkmark.circle.fill" : "film"
                                    ) {
                                        selectedMediaIndex = version.mediaIndex
                                        dismiss()
                                    }
                                }
                            }
                        }

                        if !metadata.audioTracks.isEmpty {
                            optionSection("Audio") {
                                ForEach(metadata.audioTracks) { track in
                                    optionButton(
                                        track.displayTitle,
                                        systemImage: selectedAudioTrackID == track.id ? "checkmark.circle.fill" : "waveform"
                                    ) {
                                        selectedAudioTrackID = track.id
                                        dismiss()
                                    }
                                }
                            }
                        }

                        optionSection("Subtitles") {
                            optionButton(
                                "Off",
                                systemImage: selectedSubtitleTrackID == PlexVideoTrack.subtitlesOffID ? "checkmark.circle.fill" : "captions.bubble"
                            ) {
                                selectedSubtitleTrackID = PlexVideoTrack.subtitlesOffID
                                dismiss()
                            }

                            ForEach(metadata.subtitleTracks.filter { $0.id != PlexVideoTrack.subtitlesOffID }) { track in
                                optionButton(
                                    track.displayTitle,
                                    systemImage: selectedSubtitleTrackID == track.id ? "checkmark.circle.fill" : "captions.bubble"
                                ) {
                                    selectedSubtitleTrackID = track.id
                                    dismiss()
                                }
                            }
                        }
                    } else {
                        Text("Playback options are unavailable for this item.")
                            .font(.hearthUI(24))
                            .foregroundStyle(hearth.textSecondary)
                    }
                }
                .padding(.horizontal, 90)
                .padding(.vertical, 70)
                .frame(maxWidth: 1180, alignment: .leading)
            }
        }
        .onExitCommand { dismiss() }
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Options")
                    .font(.hearthDisplay(56))
                    .foregroundStyle(hearth.text)
                Text(title)
                    .font(.hearthUI(22, weight: .medium))
                    .foregroundStyle(hearth.textSecondary)
                    .lineLimit(2)
            }

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline.weight(.bold))
                    .frame(width: 58, height: 48)
            }
            .buttonStyle(.enveSecondary)
        }
    }

    private func optionSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Overline_tvOS(title, color: hearth.ember)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 18)], alignment: .leading, spacing: 18) {
                content()
            }
        }
    }

    private func optionButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.enveSecondary)
    }
}

struct ShowDetailView_tvOS: View {
    let show: PlexShow
    let provider: MediaProvider
    var preferredSeasonRatingKey: String? = nil
    var onOpenDetail: (DetailRoute_tvOS) -> Void = { _ in }

    @Environment(\.hearth) private var hearth
    @State private var seasons: [PlexSeason] = []
    @State private var selectedSeasonID: String?
    @State private var episodes: [PlexEpisode] = []
    @State private var isLoadingSeasons = true
    @State private var isLoadingEpisodes = false
    @State private var seasonErrorText: String?
    @State private var episodeErrorText: String?
    @State private var isPickingRandom = false
    @State private var watchedOverride: Bool?
    @State private var related: [PlexHubItem] = []
    @State private var primaryEpisode: PlexEpisode?
    @State private var episodeRequest = 0
    @State private var seasonsRequest = 0
    @State private var columnFocusRequest: ColumnFocusRequest_tvOS?
    @State private var columnFocusGeneration = 0
    @FocusState private var focusedSeasonID: String?
    @FocusState private var focusedEpisodeID: String?
    @FocusState private var primaryFocused: Bool

    private var isShowWatched: Bool { watchedOverride ?? show.isWatched }

    var body: some View {
        DetailBackdrop_tvOS(imageURL: provider.imageURL(path: show.artPath ?? show.thumbPath ?? "", width: 1920, height: 1080)) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 48) {
                        header

                        if isLoadingSeasons {
                            ProgressView()
                                .scaleEffect(1.4)
                                .padding(.top, 18)
                        } else if let seasonErrorText {
                            retryMessage(seasonErrorText, identifier: "show.seasons.retry") {
                                Task { await loadSeasons() }
                            }
                        } else if seasons.isEmpty {
                            Text("No seasons found.")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                        } else {
                            HStack(alignment: .top, spacing: 44) {
                                seasonSelector
                                    .frame(width: 380, alignment: .topLeading)
                                    .frame(maxHeight: .infinity, alignment: .top)
                                    .focusSection()
                                    .defaultFocus($focusedSeasonID, selectedSeasonID, priority: .userInitiated)
                                    .accessibilityElement(children: .contain)
                                    .accessibilityIdentifier("show.seasons")
                                episodesSection
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                    .focusSection()
                                    .defaultFocus($focusedEpisodeID, episodeFocusTarget, priority: .userInitiated)
                                    .accessibilityElement(children: .contain)
                                    .accessibilityIdentifier("show.episodes")
                            }
                        }

                        if !related.isEmpty {
                            RelatedRail_tvOS(title: "More Like This", items: related, provider: provider) { item in
                                onOpenDetail(DetailRoute_tvOS(item: item, provider: provider))
                            }
                        }
                    }
                    .padding(.horizontal, 86)
                    .padding(.top, 110)
                    .padding(.bottom, 96)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: columnFocusRequest) { _, request in
                    guard let request else { return }
                    proxy.scrollTo(request.target.anchorID, anchor: .center)
                    applyColumnFocus(request)
                }
            }
        }
        .onChange(of: focusedSeasonID) { _, id in
            guard let id, let target = columnFocusRequest?.target else { return }
            if target != .season(id) {
                columnFocusRequest = nil
            }
        }
        .onChange(of: focusedEpisodeID) { _, id in
            guard let id, let target = columnFocusRequest?.target else { return }
            if target != .episode(id) {
                columnFocusRequest = nil
            }
        }
        .onChange(of: primaryFocused) { _, focused in
            if focused { columnFocusRequest = nil }
        }
        .onDisappear { columnFocusRequest = nil }
        .task(id: show.id) { await loadSeasons() }
        .onReceive(NotificationCenter.default.publisher(for: .playbackSessionEnded)) { _ in
            Task { await loadSeasons() }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 22) {
            DetailTitle_tvOS(text: show.title)

            DetailMetaRow_tvOS(
                meta: metaLine([
                    show.year.map(String.init),
                    show.childCount.map { "\($0) Season\($0 == 1 ? "" : "s")" },
                    show.leafCount.map { "\($0) Episode\($0 == 1 ? "" : "s")" },
                    show.contentRating,
                    show.genres.prefix(3).joined(separator: ", ")
                ]),
                audienceRating: show.audienceRating,
                criticRating: show.criticRating
            )

            if let summary = show.summary, !summary.isEmpty {
                DetailSynopsis_tvOS(title: show.title, text: summary)
            }

            if let primaryEpisode {
                upNextCard(primaryEpisode)
                    .padding(.top, 8)
            } else if !seasons.isEmpty {
                showActions
                    .focusSection()
            }
        }
        .frame(maxWidth: 1500, alignment: .leading)
    }

    private var showActions: some View {
        HStack(spacing: 18) {
            Button {
                Task { await playRandomEpisode() }
            } label: {
                if isPickingRandom {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Random", systemImage: "shuffle")
                }
            }
            .buttonStyle(.enveSecondary)
            .disabled(isPickingRandom)
            .accessibilityLabel("Play Random Episode")
            .accessibilityIdentifier("show.random")

            Button {
                let target = !isShowWatched
                watchedOverride = target
                Task {
                    if target { await provider.setWatched(ratingKey: show.ratingKey) }
                    else { await provider.setUnwatched(ratingKey: show.ratingKey) }
                }
            } label: {
                Label(isShowWatched ? "Watched" : "Mark Watched", systemImage: isShowWatched ? "checkmark.circle.fill" : "circle")
            }
            .buttonStyle(.enveSecondary)
            .accessibilityIdentifier("show.watched")
        }
    }

    private func upNextCard(_ ep: PlexEpisode) -> some View {
        HStack(alignment: .center, spacing: 34) {
            DetailArtwork_tvOS(
                url: provider.imageURL(path: ep.thumbPath ?? "", width: 640, height: 360),
                width: 352,
                height: 198,
                systemImage: "tv",
                progress: ep.progressFraction
            )

            VStack(alignment: .leading, spacing: 14) {
                Overline_tvOS(primaryOverline(ep), color: hearth.ember)
                Text(metaLine([ep.seasonEpisodeLabel, ep.title]))
                    .font(.hearthUI(28, weight: .semibold))
                    .foregroundStyle(hearth.text)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let meta = upNextMeta(ep) {
                    Text(meta)
                        .font(.hearthUI(20))
                        .foregroundStyle(hearth.textSecondary)
                }

                HStack(spacing: 18) {
                    Button {
                        presentPlayer(.episode(ep), provider: provider)
                    } label: {
                        Label(ep.hasResume ? "Resume" : "Play", systemImage: "play.fill")
                    }
                    .buttonStyle(.envePrimary)
                    .focused($primaryFocused)
                    .accessibilityLabel("\(ep.hasResume ? "Resume" : "Play") \(metaLine([ep.seasonEpisodeLabel, ep.title]))")
                    .accessibilityIdentifier("show.primaryEpisode.play")

                    if ep.hasResume {
                        Button {
                            presentPlayer(.episode(ep), provider: provider, startFromBeginning: true)
                        } label: {
                            Label("Start Over", systemImage: "gobackward")
                        }
                        .buttonStyle(.enveSecondary)
                        .accessibilityIdentifier("show.primaryEpisode.startOver")
                    }

                    showActions
                }
                .focusSection()
                .padding(.top, 6)
            }
        }
        .accessibilityIdentifier("show.primaryEpisode")
    }

    private func primaryOverline(_ ep: PlexEpisode) -> String {
        if ep.hasResume { return "Continue Watching" }
        if ep.isWatched { return "Watch Again" }
        return "Up Next"
    }

    private func upNextMeta(_ ep: PlexEpisode) -> String? {
        let line = metaLine([
            durationLabel(ep.durationMillis),
            ep.hasResume ? remainingLabel(offset: ep.viewOffsetMillis, duration: ep.durationMillis) : nil
        ])
        return line.isEmpty ? nil : line
    }

    private func retryMessage(_ message: String, identifier: String, retry: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(message)
                .font(.title3)
                .foregroundStyle(.secondary)
            Button(action: retry) {
                Label("Retry", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.enveSecondary)
            .accessibilityIdentifier(identifier)
        }
        .focusSection()
    }

    private func playRandomEpisode() async {
        guard !seasons.isEmpty else { return }
        isPickingRandom = true
        defer { isPickingRandom = false }
        if let season = seasons.randomElement(),
           let episode = (try? await provider.fetchEpisodes(season: season))?.randomElement() {
            presentPlayer(.episode(episode), provider: provider)
        }
    }

    private var seasonSelector: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Seasons")
                .font(.headline.weight(.semibold))

            VStack(spacing: 10) {
                ForEach(seasons) { season in
                    Button {
                        Task { await selectSeason(season) }
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(season.title)
                                    .font(.callout.weight(.semibold))
                                    .lineLimit(1)
                                Text(seasonMeta(season))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if let unwatched = season.unwatchedCount, unwatched > 0 {
                                Text("\(unwatched)")
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(ThemeManager.shared.themeColor.opacity(0.85), in: Capsule())
                                    .foregroundStyle(.black)
                            }
                            if season.id == selectedSeasonID {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(ThemeManager.shared.themeColor)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(SeasonChipButtonStyle(isSelected: season.id == selectedSeasonID))
                    .focused($focusedSeasonID, equals: season.id)
                    .accessibilityAddTraits(season.id == selectedSeasonID ? .isSelected : [])
                    .accessibilityIdentifier(season.index.map { "show.season.\($0)" } ?? "show.season.\(season.ratingKey)")
                    .id(ColumnFocusRequest_tvOS.Target.season(season.id).anchorID)
                    .onMoveCommand { direction in
                        if direction == .right, let target = episodeFocusTarget {
                            requestColumnFocus(.episode(target))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var episodesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let selectedSeason {
                VStack(alignment: .leading, spacing: 6) {
                    Text(selectedSeason.title)
                        .font(.title3.weight(.semibold))
                    Text(episodeCountLabel)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            if isLoadingEpisodes {
                ProgressView()
                    .padding(.top, 18)
            } else if let episodeErrorText {
                retryMessage(episodeErrorText, identifier: "show.episodes.retry") {
                    guard let selectedSeason else { return }
                    Task { await selectSeason(selectedSeason) }
                }
            } else if episodes.isEmpty {
                Text("No episodes in this season.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            } else {
                LazyVStack(spacing: 14) {
                    ForEach(episodes) { episode in
                        EpisodeRow_tvOS(
                            episode: episode,
                            provider: provider,
                            focusedEpisodeID: $focusedEpisodeID,
                            onPlay: { startOver in
                                presentPlayer(.episode(episode), provider: provider, startFromBeginning: startOver)
                            },
                            onDetails: {
                                onOpenDetail(DetailRoute_tvOS(item: .episode(episode), provider: provider))
                            },
                            onMoveLeft: {
                                if let selectedSeasonID, seasons.contains(where: { $0.id == selectedSeasonID }) {
                                    requestColumnFocus(.season(selectedSeasonID))
                                }
                            }
                        )
                        .id(ColumnFocusRequest_tvOS.Target.episode(episode.id).anchorID)
                        .onAppear {
                            if let columnFocusRequest, columnFocusRequest.target == .episode(episode.id) {
                                applyColumnFocus(columnFocusRequest)
                            }
                        }
                    }
                }
                .frame(maxWidth: 1060)
            }
        }
    }

    private var selectedSeason: PlexSeason? {
        seasons.first { $0.id == selectedSeasonID }
    }

    private var episodeFocusTarget: String? {
        guard !isLoadingEpisodes, episodeErrorText == nil, let first = episodes.first else { return nil }
        return first.id
    }

    private func requestColumnFocus(_ target: ColumnFocusRequest_tvOS.Target) {
        columnFocusGeneration &+= 1
        columnFocusRequest = ColumnFocusRequest_tvOS(target: target, generation: columnFocusGeneration)
    }

    private func applyColumnFocus(_ request: ColumnFocusRequest_tvOS) {
        assignFocus(request.target)
        Task {
            await Task.yield()
            guard columnFocusRequest == request else { return }
            assignFocus(request.target)
        }
    }

    private func assignFocus(_ target: ColumnFocusRequest_tvOS.Target) {
        switch target {
        case .season(let id): focusedSeasonID = id
        case .episode(let id): focusedEpisodeID = id
        }
    }

    private var episodeCountLabel: String {
        "\(episodes.count) Episode\(episodes.count == 1 ? "" : "s")"
    }

    private func loadSeasons() async {
        seasonsRequest &+= 1
        episodeRequest &+= 1
        let request = seasonsRequest
        isLoadingSeasons = true
        seasonErrorText = nil
        episodeErrorText = nil
        episodes = []
        primaryEpisode = nil
        selectedSeasonID = nil
        columnFocusRequest = nil

        async let onDeck = try? provider.fetchOnDeck(limit: 50)
        do {
            let loadedSeasons = try await provider.fetchSeasons(show: show).sorted(by: seasonSort)
            let resume = await onDeck?.compactMap { item -> PlexEpisode? in
                guard case .episode(let episode) = item,
                      episode.grandparentRatingKey == show.ratingKey, episode.hasResume else { return nil }
                return episode
            }.first
            guard !Task.isCancelled, request == seasonsRequest else { return }
            seasons = loadedSeasons
            primaryEpisode = resume
            isLoadingSeasons = false
            if let preferredSeason = seasons.first(where: { $0.ratingKey == preferredSeasonRatingKey }) {
                await selectSeason(preferredSeason)
            } else if let initial = seasons.first(where: { $0.ratingKey == resume?.parentRatingKey })
                ?? seasons.first(where: { ($0.unwatchedCount ?? 0) > 0 }) ?? seasons.first {
                if await selectSeason(initial, focusSeason: false) {
                    if primaryEpisode != nil {
                        primaryFocused = true
                    } else {
                        focusedSeasonID = initial.id
                    }
                }
            }
        } catch {
            guard !Task.isCancelled, request == seasonsRequest else { return }
            seasons = []
            seasonErrorText = error.localizedDescription
            isLoadingSeasons = false
        }
        let loadedRelated = (try? await provider.fetchRelated(ratingKey: show.ratingKey, limit: 20)) ?? []
        guard !Task.isCancelled, request == seasonsRequest else { return }
        related = loadedRelated
    }

    // Generation-guarded so a slow response for an earlier season can't replace the latest pick.
    @discardableResult
    private func selectSeason(_ season: PlexSeason, focusSeason: Bool = true) async -> Bool {
        episodeRequest &+= 1
        let request = episodeRequest
        columnFocusRequest = nil
        selectedSeasonID = season.id
        if focusSeason { focusedSeasonID = season.id }
        isLoadingEpisodes = true
        episodeErrorText = nil

        let result: Result<[PlexEpisode], Error>
        do {
            result = .success(try await provider.fetchEpisodes(season: season))
        } catch {
            result = .failure(error)
        }
        guard request == episodeRequest else { return false }

        isLoadingEpisodes = false
        focusedEpisodeID = nil
        switch result {
        case .success(let loaded):
            episodes = loaded.sorted(by: episodeSort)
            if primaryEpisode == nil {
                primaryEpisode = episodes.first(where: \.hasResume)
                    ?? episodes.first(where: { !$0.isWatched })
                    ?? episodes.first
            }
        case .failure(let error):
            episodes = []
            episodeErrorText = error.localizedDescription
        }
        return true
    }

    private func seasonMeta(_ season: PlexSeason) -> String {
        metaLine([
            season.leafCount.map { "\($0) episode\($0 == 1 ? "" : "s")" }
        ])
    }

    private func seasonSort(_ lhs: PlexSeason, _ rhs: PlexSeason) -> Bool {
        let left = lhs.index ?? Int.max
        let right = rhs.index ?? Int.max
        return left == right ? lhs.title < rhs.title : left < right
    }

    private func episodeSort(_ lhs: PlexEpisode, _ rhs: PlexEpisode) -> Bool {
        let leftSeason = lhs.parentIndex ?? Int.max
        let rightSeason = rhs.parentIndex ?? Int.max
        if leftSeason != rightSeason { return leftSeason < rightSeason }
        let leftEpisode = lhs.index ?? Int.max
        let rightEpisode = rhs.index ?? Int.max
        return leftEpisode == rightEpisode ? lhs.title < rhs.title : leftEpisode < rightEpisode
    }
}

private struct ColumnFocusRequest_tvOS: Equatable {
    enum Target: Equatable {
        case season(String)
        case episode(String)

        var anchorID: String {
            switch self {
            case .season(let id), .episode(let id): id
            }
        }
    }

    let target: Target
    let generation: Int
}

private struct EpisodeRow_tvOS: View {
    let episode: PlexEpisode
    let provider: MediaProvider
    var focusedEpisodeID: FocusState<String?>.Binding
    let onPlay: (_ startOver: Bool) -> Void
    let onDetails: () -> Void
    let onMoveLeft: () -> Void

    @State private var watchedOverride: Bool?
    @Environment(\.hearth) private var hearth
    private var isWatched: Bool { watchedOverride ?? episode.isWatched }

    var body: some View {
        Button { onPlay(false) } label: {
            HStack(spacing: 26) {
                ZStack(alignment: .bottom) {
                    RemoteImage_tvOS(url: provider.imageURL(path: episode.thumbPath ?? "", width: 480, height: 270)) {
                        ZStack {
                            hearth.bgElevated
                            Image(systemName: "tv")
                                .font(.system(size: 46, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 188, height: 106)

                    if let p = episode.progressFraction, p > 0.01, p < 0.99 {
                        TVProgressBar_tvOS(fraction: p)
                    }
                }
                .frame(width: 188, height: 106)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 7) {
                    Text(metaLine([episode.index.map { "Episode \($0)" }, durationLabel(episode.durationMillis)]))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text(episode.title)
                        .font(.headline.weight(.semibold))
                        .lineLimit(1)
                    if let summary = episode.summary, !summary.isEmpty {
                        Text(summary)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer()

                Image(systemName: isWatched ? "checkmark.circle.fill" : "play.circle")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(isWatched ? hearth.ember : hearth.textSecondary)
                    .frame(width: 42, alignment: .trailing)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.tvRow(cornerRadius: 14))
        .focused(focusedEpisodeID, equals: episode.id)
        .accessibilityIdentifier("show.episode.\(episode.ratingKey)")
        .onMoveCommand { direction in
            if direction == .left {
                onMoveLeft()
            }
        }
        .contextMenu {
            Button(action: onDetails) {
                Label("Details", systemImage: "info.circle")
            }
            if episode.hasResume {
                Button { onPlay(true) } label: {
                    Label("Start Over", systemImage: "gobackward")
                }
            }
            Button(action: toggleWatched) {
                Label(
                    isWatched ? "Mark Unwatched" : "Mark Watched",
                    systemImage: isWatched ? "eye.slash" : "eye"
                )
            }
        }
    }

    private func toggleWatched() {
        let target = !isWatched
        watchedOverride = target
        Task {
            if target { await provider.setWatched(ratingKey: episode.ratingKey) }
            else { await provider.setUnwatched(ratingKey: episode.ratingKey) }
        }
    }
}

private struct SeasonChipButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        SeasonChipButtonBody(
            label: configuration.label,
            isSelected: isSelected,
            isPressed: configuration.isPressed
        )
    }
}

private struct SeasonChipButtonBody: View {
    let label: ButtonStyleConfiguration.Label
    let isSelected: Bool
    let isPressed: Bool
    @Environment(\.isFocused) private var isFocused
    @Environment(\.hearth) private var hearth

    var body: some View {
        label
            .foregroundStyle(isFocused ? hearth.readableOnEmber : hearth.text)
            .frame(minHeight: 76, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(fill)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(isFocused || isSelected ? hearth.ember : hearth.hairline, lineWidth: 2)
                    }
            )
            .scaleEffect(isFocused ? 1.025 : (isPressed ? 0.985 : 1))
            .animation(.easeOut(duration: 0.15), value: isFocused)
            .animation(.easeOut(duration: 0.1), value: isPressed)
    }

    private var fill: Color {
        if isFocused { return hearth.ember }
        if isSelected { return hearth.emberSoft }
        return hearth.bgElevated
    }
}

private extension PlexEpisode {
    var progressFraction: Double? {
        guard let off = viewOffsetMillis, let dur = durationMillis, dur > 0, off > 0 else { return nil }
        return min(1, Double(off) / Double(dur))
    }
}
