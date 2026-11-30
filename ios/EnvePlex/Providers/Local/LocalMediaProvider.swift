import Foundation

// Surfaces imported on-device video files as a single library that merges into
// Home. No network: progress/watch state persist locally via LocalLibraryStore,
// and playback is a direct file:// URL.
@MainActor
final class LocalMediaProvider: MediaProvider {
    let connectionId: UUID
    private let store = LocalLibraryStore.shared

    // Synthetic library id, namespaced by connection so it never collides.
    private var libraryID: String { "local-lib-\(connectionId.uuidString)" }

    init(connection: ServerConnection) {
        self.connectionId = connection.id
    }

    func validate() async throws {
        // Always reachable — it's the local filesystem.
    }

    func fetchLibraries() async throws -> [PlexLibrary] {
        [PlexLibrary(
            id: libraryID,
            title: "On This Device",
            kind: .movie,
            updatedAt: nil,
            artPath: nil,
            thumbPath: nil,
            itemCount: store.videos().count
        )]
    }

    func fetchRecentlyAdded(limit: Int) async throws -> [PlexHubItem] {
        Array(store.videos().reversed().prefix(limit)).map { .movie(movie(from: $0)) }
    }

    func fetchItems(
        library: PlexLibrary,
        sort: PlexLibrarySort,
        direction: PlexSortDirection,
        genreKey: String?,
        offset: Int,
        limit: Int
    ) async throws -> [PlexHubItem] {
        var videos = store.videos()
        switch sort {
        case .title: videos.sort { $0.fileName.localizedCaseInsensitiveCompare($1.fileName) == .orderedAscending }
        default: break
        }
        if direction == .descending { videos.reverse() }
        let slice = videos.dropFirst(offset).prefix(limit)
        return slice.map { .movie(movie(from: $0)) }
    }

    func fetchSeasons(show: PlexShow) async throws -> [PlexSeason] { [] }
    func fetchEpisodes(season: PlexSeason) async throws -> [PlexEpisode] { [] }

    func fetchFullMetadata(ratingKey: String, includeNextEpisode: Bool) async throws -> PlexFullMetadata {
        let v = store.videos().first { $0.id == ratingKey }
        return PlexFullMetadata(
            ratingKey: ratingKey,
            mediaPartID: nil,
            audioTracks: [], subtitleTracks: [], markers: [], chapters: [],
            viewCount: v?.viewCount ?? 0,
            viewOffsetMillis: v?.viewOffsetMillis ?? 0,
            durationMillis: 0,
            nextEpisode: nil,
            genres: [], directors: [], writers: [], cast: [],
            studio: nil, contentRating: nil, audienceRating: nil, criticRating: nil,
            versions: [], bifPartID: nil
        )
    }

    func search(query: String, limit: Int) async throws -> [PlexHubItem] {
        store.videos()
            .filter { $0.fileName.localizedCaseInsensitiveContains(query) }
            .prefix(limit)
            .map { .movie(movie(from: $0)) }
    }

    func imageURL(path: String, width: Int, height: Int) -> URL? { nil }

    func playbackSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int,
        audioStreamID: Int?,
        subtitleStreamID: Int?,
        offsetMillis: Int?
    ) -> PlaybackSource? {
        guard let v = store.videos().first(where: { $0.id == item.ratingKey }) else { return nil }
        let url = store.fileURL(for: v)
        let ext = (v.fileName as NSString).pathExtension.lowercased()
        return PlaybackSource(url: url, container: ext.isEmpty ? nil : ext, isHLS: false)
    }

    func downloadURL(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int) -> (url: URL, ext: String)? {
        nil // Already on device.
    }

    // Local progress/watch state, persisted to UserDefaults via the store.
    func reportPlaybackProgress(ratingKey: String, offset: Int, duration: Int, paused: Bool) async {
        guard var v = store.videos().first(where: { $0.id == ratingKey }) else { return }
        v.viewOffsetMillis = offset
        store.update(v)
    }

    func reportPlaybackStop(ratingKey: String, offset: Int, duration: Int) async {
        await reportPlaybackProgress(ratingKey: ratingKey, offset: offset, duration: duration, paused: false)
    }

    func setWatched(ratingKey: String) async {
        guard var v = store.videos().first(where: { $0.id == ratingKey }) else { return }
        v.viewCount = max(1, v.viewCount + 1)
        v.viewOffsetMillis = 0
        store.update(v)
    }

    func setUnwatched(ratingKey: String) async {
        guard var v = store.videos().first(where: { $0.id == ratingKey }) else { return }
        v.viewCount = 0
        v.viewOffsetMillis = 0
        store.update(v)
    }

    private func movie(from v: LocalLibraryStore.LocalVideo) -> PlexMovie {
        let title = (v.fileName as NSString).deletingPathExtension
        return PlexMovie(
            id: v.id, ratingKey: v.id, title: title,
            year: nil, summary: nil, contentRating: nil, studio: nil,
            audienceRating: nil, criticRating: nil,
            durationMillis: nil,
            viewOffsetMillis: v.viewOffsetMillis > 0 ? v.viewOffsetMillis : nil,
            viewCount: v.viewCount,
            thumbPath: nil, artPath: nil, partKey: nil, addedAt: nil,
            genres: [], directors: [], writers: [], cast: [],
            originallyAvailableAt: nil, versions: [], librarySectionID: nil
        )
    }
}
