import SwiftUI

/// Circular close affordance for detail sheets — the guaranteed way out next
/// to the system drag indicator.
private struct MarqueeDetailClose: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content.overlay(alignment: .topTrailing) {
            GlyphButton(systemImage: "xmark", size: 38, glyphSize: 14, label: "Close") {
                dismiss()
            }
            .padding(.top, 16)
            .padding(.trailing, 16)
        }
    }
}

extension View {
    func marqueeDetailClose() -> some View {
        modifier(MarqueeDetailClose())
    }
}

/// Watched toggle in the detail action row.
struct WatchedGlyph: View {
    let isWatched: Bool
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        GlyphButton(
            systemImage: isWatched ? "checkmark.circle.fill" : "checkmark.circle",
            size: 52,
            prominent: isWatched,
            label: isWatched ? "Mark as Unwatched" : "Mark as Watched",
            action: action
        )
        .opacity(isBusy ? 0.5 : 1)
        .disabled(isBusy)
    }
}

enum DownloadControlAction: Equatable {
    case enqueue
    case cancel(downloadID: String)
    // A finished download is a file the user may be relying on offline; removing
    // it is never a single accidental tap.
    case confirmRemoval(downloadID: String)

    init(existing: PlexDownload?) {
        guard let existing else { self = .enqueue; return }
        switch existing.status {
        case .completed: self = .confirmRemoval(downloadID: existing.id)
        case .downloading, .pending: self = .cancel(downloadID: existing.id)
        case .failed: self = .enqueue
        }
    }
}

/// Download control for the detail action row: enqueue, cancel in progress,
/// retry on failure, and confirmed removal of a completed download.
struct DetailDownloadButton: View {
    let provider: MediaProvider?
    let item: PlexPlayable

    @ObservedObject private var downloads = PlexDownloadService.shared
    @Environment(\.marquee) private var marquee
    @State private var pendingRemovalID: String?

    var body: some View {
        if let provider, provider.supportsDownload {
            let existing = downloads.download(forRatingKey: item.ratingKey, provider: provider)
            Button {
                switch DownloadControlAction(existing: existing) {
                case .enqueue: downloads.enqueue(item: item, provider: provider)
                case .cancel(let id): downloads.cancel(downloadID: id)
                case .confirmRemoval(let id): pendingRemovalID = id
                }
            } label: {
                DownloadButtonIcon(download: existing, accent: marquee.ember)
                    .frame(width: 52, height: 52)
                    .background {
                        MarqueeChrome(
                            shape: .circle,
                            fill: marquee.bgElevated,
                            stroke: marquee.hairline,
                            tint: marquee.bgElevated
                        )
                    }
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(accessibilityLabel(for: existing))
            .confirmationDialog(
                "Remove Download?",
                isPresented: Binding(
                    get: { pendingRemovalID != nil },
                    set: { if !$0 { pendingRemovalID = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Remove Download", role: .destructive) {
                    if let id = pendingRemovalID { downloads.delete(downloadID: id) }
                    pendingRemovalID = nil
                }
                Button("Cancel", role: .cancel) { pendingRemovalID = nil }
            } message: {
                Text("The downloaded file will be deleted from this device. You can download it again later.")
            }
        }
    }

    private func accessibilityLabel(for download: PlexDownload?) -> String {
        switch download?.status {
        case .completed: "Remove Download"
        case .downloading, .pending: "Cancel Download"
        case .failed: "Retry Download"
        case .none: "Download"
        }
    }
}

struct MetadataMatchButton: View {
    let provider: MediaProvider?
    let ratingKey: String

    @State private var isPresented = false

    var body: some View {
        if provider?.supportsMetadataMatching == true {
            Button {
                isPresented = true
            } label: {
                Label("Match Metadata", systemImage: "sparkles.rectangle.stack")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .sheet(isPresented: $isPresented) {
                MetadataMatchSheet(provider: provider, ratingKey: ratingKey)
                    .presentationDragIndicator(.visible)
            }
        }
    }
}

private struct MetadataMatchSheet: View {
    let provider: MediaProvider?
    let ratingKey: String

    @State private var query = ""
    @State private var results: [MediaMetadataMatch] = []
    @State private var isSearching = false
    @State private var errorText: String?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.marquee) private var marquee

    var body: some View {
        NavigationStack {
            ZStack {
                marquee.bg.ignoresSafeArea()
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(marquee.textSecondary)
                        TextField("Movie or series title", text: $query)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit { Task { await search() } }
                        Button("Search") { Task { await search() } }
                            .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSearching)
                    }
                    .padding(14)
                    .background {
                        MarqueeChrome(
                            shape: .rounded(Marquee.radiusInner),
                            fill: marquee.bgElevated,
                            stroke: marquee.hairline,
                            tint: marquee.bgElevated
                        )
                    }

                    if isSearching {
                        ProgressView().tint(marquee.ember)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let errorText {
                        MarqueeEmpty(glyph: "exclamationmark.triangle", title: "Metadata Search Failed", line: errorText)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if results.isEmpty {
                        MarqueeEmpty(
                            glyph: "sparkles.rectangle.stack",
                            title: "Match This Video",
                            line: "Search public Radarr and Sonarr metadata. No personal API key is needed."
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        List(results) { match in
                            Button {
                                Task { await apply(match) }
                            } label: {
                                HStack(spacing: 12) {
                                    RemoteImage(url: match.posterURL.flatMap(URL.init(string:))) {
                                        Image(systemName: match.kind == .series ? "tv" : "film")
                                            .foregroundStyle(marquee.textTertiary)
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                            .background(marquee.bgElevated)
                                    }
                                        .frame(width: 48, height: 72)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(match.title)
                                            .font(.marqueeUI(15, weight: .semibold))
                                            .foregroundStyle(marquee.text)
                                        Text([
                                            match.year.map(String.init),
                                            match.kind == .series ? "TV Series" : "Movie",
                                            match.source
                                        ].compactMap { $0 }.joined(separator: " · "))
                                        .font(.marqueeUI(12))
                                        .foregroundStyle(marquee.textSecondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .foregroundStyle(marquee.textTertiary)
                                }
                            }
                            .listRowBackground(Color.clear)
                        }
                        .scrollContentBackground(.hidden)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
            }
            .navigationTitle("Match Metadata")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Clear Match") { Task { await clear() } }
                }
            }
        }
        .task {
            query = provider?.defaultMetadataMatchQuery(ratingKey: ratingKey) ?? ""
        }
    }

    private func search() async {
        guard let provider else { return }
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        isSearching = true
        errorText = nil
        defer { isSearching = false }
        do {
            results = try await provider.searchMetadataMatches(query: value)
        } catch {
            results = []
            errorText = error.localizedDescription
        }
    }

    private func apply(_ match: MediaMetadataMatch) async {
        guard let provider else { return }
        await provider.applyMetadataMatch(ratingKey: ratingKey, match: match)
        NotificationCenter.default.post(name: .watchedStateChanged, object: nil)
        dismiss()
    }

    private func clear() async {
        guard let provider else { return }
        await provider.clearMetadataMatch(ratingKey: ratingKey)
        NotificationCenter.default.post(name: .watchedStateChanged, object: nil)
        dismiss()
    }
}

/// 16:9 thumb + episode-number overline + title + runtime + watched state +
/// Filmstrip progress, with a trailing per-episode download control.
struct EpisodeRow: View {
    let episode: PlexEpisode
    let imageURL: URL?
    let provider: MediaProvider?
    let onTap: () -> Void
    var onToggleWatched: (() -> Void)? = nil

    @Environment(\.marquee) private var marquee

    private var progress: Double? {
        guard episode.hasResume,
              let off = episode.viewOffsetMillis,
              let dur = episode.durationMillis, dur > 0 else { return nil }
        return min(1, Double(off) / Double(dur))
    }

    private var accessibilityLabel: String {
        var parts: [String] = []
        if !episode.seasonEpisodeLabel.isEmpty { parts.append(episode.seasonEpisodeLabel) }
        parts.append(episode.title)
        if let dur = episode.durationMillis {
            parts.append(MarqueeFormat.duration(Double(dur) / 1000))
        }
        if episode.isWatched {
            parts.append("watched")
        } else if let progress, progress > 0.001 {
            parts.append("\(Int((progress * 100).rounded())) percent watched")
        }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onTap) {
                HStack(spacing: 12) {
                    MarqueeArtwork(
                        imageURL: imageURL,
                        placeholderGlyph: "play.rectangle",
                        progress: progress,
                        isWatched: episode.isWatched
                    )
                    .frame(width: 112, height: 63)

                    VStack(alignment: .leading, spacing: 3) {
                        if !episode.seasonEpisodeLabel.isEmpty {
                            Overline(episode.seasonEpisodeLabel)
                        }
                        Text(episode.title)
                            .font(.marqueeUI(15, weight: .semibold))
                            .foregroundStyle(marquee.text)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if let dur = episode.durationMillis {
                            Text(MarqueeFormat.duration(Double(dur) / 1000))
                                .font(.marqueeUI(12))
                                .foregroundStyle(marquee.textTertiary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .contextMenu {
                if let onToggleWatched {
                    Button(action: onToggleWatched) {
                        Label(
                            episode.isWatched ? "Mark Unwatched" : "Mark Watched",
                            systemImage: episode.isWatched ? "minus.circle" : "checkmark.circle"
                        )
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityHint("Double tap to play")

            DetailDownloadButton(provider: provider, item: .episode(episode))
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 6)
    }
}

/// "Up Next" episode card shared by show + episode detail.
struct UpNextCard: View {
    let episode: PlexEpisode
    let imageURL: URL?
    var tint: Color?
    let onPlay: () -> Void

    @Environment(\.marquee) private var marquee

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline("Up Next")

            Button(action: onPlay) {
                HStack(spacing: 12) {
                    MarqueeArtwork(
                        imageURL: imageURL,
                        placeholderGlyph: "play.rectangle",
                        progress: nil,
                        isWatched: false
                    )
                    .frame(width: 120, height: 68)

                    VStack(alignment: .leading, spacing: 3) {
                        if !episode.seasonEpisodeLabel.isEmpty {
                            Overline(episode.seasonEpisodeLabel)
                        }
                        Text(episode.title)
                            .font(.marqueeUI(15, weight: .semibold))
                            .foregroundStyle(marquee.text)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if episode.hasResume,
                           let off = episode.viewOffsetMillis,
                           let dur = episode.durationMillis, dur > 0 {
                            Text(MarqueeFormat.remaining(Double(max(dur - off, 0)) / 1000))
                                .font(.marqueeUI(12, weight: .medium))
                                .foregroundStyle(tint ?? marquee.ember)
                        }
                    }
                    Spacer()
                    Image(systemName: "play.fill")
                        .font(.marqueeUI(15, weight: .semibold))
                        .foregroundStyle(tint ?? marquee.ember)
                }
                .padding(12)
                .background {
                    MarqueeChrome(
                        shape: .rounded(Marquee.radiusInner),
                        fill: marquee.bgElevated,
                        stroke: marquee.hairline,
                        tint: marquee.bgElevated
                    )
                }
            }
            .buttonStyle(PressableStyle())
        }
    }
}

/// Horizontal initial-circle cast strip (first 10).
struct CastStrip: View {
    let cast: [PlexCastMember]

    @Environment(\.marquee) private var marquee

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Overline("Cast")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(cast.prefix(10)) { member in
                        VStack(spacing: 5) {
                            Circle()
                                .fill(marquee.bgElevated)
                                .frame(width: 48, height: 48)
                                .overlay {
                                    Circle().strokeBorder(marquee.hairline, lineWidth: 1)
                                }
                                .overlay {
                                    Text(String(member.name.prefix(1)))
                                        .font(.marqueeDisplay(17, weight: .semibold))
                                        .foregroundStyle(marquee.textSecondary)
                                }
                            Text(member.name)
                                .font(.marqueeUI(11))
                                .foregroundStyle(marquee.text)
                                .lineLimit(2)
                                .frame(width: 60)
                                .multilineTextAlignment(.center)
                        }
                    }
                }
            }
        }
    }
}

/// Overline + horizontal chip row for genres and other tags.
struct DetailTagRow: View {
    let label: String
    let tags: [String]

    @Environment(\.marquee) private var marquee

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Overline(label)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(tags, id: \.self) { tag in
                        Text(tag)
                            .font(.marqueeUI(12, weight: .medium))
                            .foregroundStyle(marquee.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background {
                                MarqueeChrome(
                                    shape: .capsule,
                                    fill: marquee.bgElevated,
                                    stroke: marquee.hairline,
                                    tint: marquee.bgElevated,
                                    interactive: false
                                )
                            }
                    }
                }
            }
        }
    }
}

/// Overline label + value pair for the metadata grid.
struct DetailMetaRow: View {
    let label: String
    let value: String

    @Environment(\.marquee) private var marquee

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Overline(label)
                .frame(width: 84, alignment: .leading)
            Text(value)
                .font(.marqueeUI(14))
                .foregroundStyle(marquee.text)
            Spacer()
        }
    }
}

/// Breadcrumb navigation row ("Go to Show / Season / Library").
struct BreadcrumbButton: View {
    let icon: String
    let label: String
    let value: String
    var isEnabled = true
    let action: () -> Void

    @Environment(\.marquee) private var marquee

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.marqueeUI(14, weight: .medium))
                    .foregroundStyle(marquee.ember)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Overline(label)
                    Text(value)
                        .font(.marqueeUI(14, weight: .medium))
                        .foregroundStyle(marquee.text)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.marqueeUI(12, weight: .semibold))
                    .foregroundStyle(marquee.textTertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.5)
    }
}

/// Circular ⋯ menu wearing GlyphButton chrome, for detail header actions.
struct GlyphMenu<Content: View>: View {
    var systemImage = "ellipsis"
    @ViewBuilder var content: () -> Content

    @Environment(\.marquee) private var marquee

    var body: some View {
        Menu(content: content) {
            Image(systemName: systemImage)
                .font(.marqueeUI(17, weight: .semibold))
                .foregroundStyle(marquee.text)
                .frame(width: 38, height: 38)
                .background {
                    MarqueeChrome(
                        shape: .circle,
                        fill: marquee.bgElevated,
                        stroke: marquee.hairline,
                        tint: marquee.bgElevated
                    )
                }
        }
    }
}
