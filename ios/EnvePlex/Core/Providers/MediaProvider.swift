import Foundation

// A resolved playable stream plus whatever the player needs to fetch it.
// `isHLS` / `container` drive the AVKit-vs-VLC decision in VideoPlayerSheet.
struct PlaybackSource: Sendable {
    let url: URL
    let headers: [String: String]
    let container: String?
    let isHLS: Bool
    let startPositionMillis: Int?
    let timelineOffsetMillis: Int
    let sourceDurationMillis: Int?
    let requiresServerSeek: Bool

    init(url: URL, headers: [String: String] = [:], container: String? = nil, isHLS: Bool = false,
         startPositionMillis: Int? = nil, timelineOffsetMillis: Int = 0, sourceDurationMillis: Int? = nil, requiresServerSeek: Bool = false) {
        self.url = url
        self.headers = headers
        self.container = container
        self.isHLS = isHLS
        self.startPositionMillis = startPositionMillis
        self.timelineOffsetMillis = timelineOffsetMillis
        self.sourceDurationMillis = sourceDurationMillis
        self.requiresServerSeek = requiresServerSeek
    }
}

enum PlaybackPreparationReason {
    case start, recovery, seek, selectionChange
}

struct DownloadSource: Sendable {
    let url: URL
    let ext: String
    let headers: [String: String]
    let offlineProgressIdentity: OfflineProgressIdentity?

    init(url: URL, ext: String, headers: [String: String] = [:], offlineProgressIdentity: OfflineProgressIdentity? = nil) {
        self.url = url
        self.ext = ext
        self.headers = headers
        self.offlineProgressIdentity = offlineProgressIdentity
    }
}

enum MediaMetadataKind: String, Codable, Sendable {
    case movie
    case series
}

struct MediaMetadataMatch: Identifiable, Codable, Sendable {
    let id: String
    let kind: MediaMetadataKind
    let title: String
    let year: Int?
    let summary: String?
    let posterURL: String?
    let backdropURL: String?
    let genres: [String]
    let studio: String?
    let audienceRating: Double?
    let source: String
}

struct MediaCatalogProgress: Sendable, Equatable {
    let scannedFolders: Int
    let discoveredItems: Int
    let isScanning: Bool
}

struct MediaMetadataBatchProgress: Sendable, Equatable {
    let completed: Int
    let total: Int
    let matched: Int
    let failed: Int
}

// A curated set of items grouped on the server (Plex collection / Jellyfin BoxSet).
// `id` is connection-scoped by the Plex adapter (see PlexMediaProvider); Jellyfin
// leaves ids raw.
struct MediaCollection: Identifiable, Sendable {
    let id: String
    let title: String
    let summary: String?
    let thumbPath: String?
    let artPath: String?
    let childCount: Int?
    let sourceTitle: String?
}

// An external (sidecar) subtitle stream that lives as its own file on the server.
// Downloaded alongside the video so offline playback keeps the subtitle choices —
// embedded subtitle tracks travel inside the media file and need no sidecar.
struct SidecarSubtitle: Sendable {
    let url: URL
    let ext: String
    let language: String?
    let displayTitle: String
    let isForced: Bool
}

// Providers adapt their native APIs to the shared Plex-named media value types.
@MainActor
protocol MediaProvider: AnyObject, Sendable {
    var connectionId: UUID { get }
    var playbackFailureMessage: String? { get }
    func catalogProgressUpdates() -> AsyncStream<MediaCatalogProgress?>

    /// Cheap reachability/auth check.
    func validate() async throws

    // Browsing
    func fetchLibraries() async throws -> [PlexLibrary]
    func fetchOnDeck(limit: Int) async throws -> [PlexHubItem]
    func fetchOnDeck(library: PlexLibrary, limit: Int) async throws -> [PlexHubItem]
    func fetchRecentlyAdded(limit: Int) async throws -> [PlexHubItem]
    func fetchRecentlyWatched(limit: Int) async throws -> [PlexHubItem]
    func fetchItems(
        library: PlexLibrary,
        sort: PlexLibrarySort,
        direction: PlexSortDirection,
        genreKey: String?,
        offset: Int,
        limit: Int
    ) async throws -> [PlexHubItem]
    func fetchGenres(library: PlexLibrary) async throws -> [PlexGenre]

    // Collections
    func fetchCollections(limit: Int) async throws -> [MediaCollection]
    func fetchCollectionItems(collectionId: String, offset: Int, limit: Int) async throws -> [PlexHubItem]

    // Show hierarchy
    func fetchSeasons(show: PlexShow) async throws -> [PlexSeason]
    func fetchEpisodes(season: PlexSeason) async throws -> [PlexEpisode]

    // Detail / playback prep
    func fetchFullMetadata(ratingKey: String, includeNextEpisode: Bool) async throws -> PlexFullMetadata
    func search(query: String, limit: Int) async throws -> [PlexHubItem]
    func fetchRelated(ratingKey: String, limit: Int) async throws -> [PlexHubItem]

    // User-selected metadata for filename-backed sources.
    var supportsMetadataMatching: Bool { get }
    func defaultMetadataMatchQuery(ratingKey: String) -> String
    func searchMetadataMatches(query: String) async throws -> [MediaMetadataMatch]
    func applyMetadataMatch(ratingKey: String, match: MediaMetadataMatch) async
    func clearMetadataMatch(ratingKey: String) async
    var supportsAutomaticMetadataMatching: Bool { get }
    func applyBestMetadataMatches(
        onProgress: @escaping (MediaMetadataBatchProgress) -> Void
    ) async -> MediaMetadataBatchProgress

    // Images
    func imageURL(path: String, width: Int, height: Int) -> URL?

    // Playback
    /// `offsetMillis` overrides the item's resume point — used to rebuild a fresh
    /// stream at the live position when recovering a dead transcode session.
    func playbackSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int,
        audioStreamID: Int?,
        subtitleStreamID: Int?,
        offsetMillis: Int?
    ) -> PlaybackSource?
    func preparePlaybackSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int,
        audioStreamID: Int?,
        subtitleStreamID: Int?,
        offsetMillis: Int?,
        reason: PlaybackPreparationReason
    ) async -> PlaybackSource?
    func preparePlaybackSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int,
        audioStreamID: Int?,
        subtitleStreamID: Int?,
        offsetMillis: Int?
    ) async -> PlaybackSource?

    /// Keeps a server-side transcode session alive while paused (Plex reaps idle
    /// sessions). No-op for providers that direct-stream a static file.
    func pingPlaybackSession() async
    func downloadURL(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int) -> (url: URL, ext: String)?
    func prepareDownloadSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int
    ) async -> DownloadSource?

    // Offline downloads
    /// Whether this provider can produce a single-file download for offline playback.
    var supportsDownload: Bool { get }
    /// Whether downloads written before provider scoping should be associated with this source.
    var acceptsLegacyDownloads: Bool { get }
    func uploadOfflineProgress(_ events: [OfflinePlaybackProgress]) async throws -> Set<UUID>
    /// External subtitle files to fetch next to the video so the download keeps its
    /// subtitle options offline. Embedded tracks aren't returned — they ride inside
    /// the downloaded media file.
    func subtitleSidecars(for item: PlexPlayable, mediaIndex: Int) async -> [SidecarSubtitle]
    /// URL of a BIF trickplay file (scrubber thumbnail previews), if available.
    func thumbnailBIFURL(partID: Int) -> URL?

    // Server-side library scan
    /// Whether the backend can trigger a real server-side library rescan.
    var supportsServerScan: Bool { get }
    /// Triggers a server-side rescan of one library section.
    func refreshLibrary(libraryID: String) async throws
    /// Triggers a server-side rescan of every library.
    func refreshAllLibraries() async throws

    // Single item refresh (used after toggling watched state)
    func fetchItem(ratingKey: String) async throws -> PlexHubItem?

    // Session reporting / watch state
    func reportPlaybackStart(ratingKey: String, offset: Int) async
    func reportPlaybackProgress(ratingKey: String, offset: Int, duration: Int, paused: Bool) async
    func reportPlaybackStop(ratingKey: String, offset: Int, duration: Int) async
    func setWatched(ratingKey: String) async
    func setUnwatched(ratingKey: String) async
}

// No-op defaults for providers that can't sync progress/watch state (Local) and
// genre-less providers, so they need not implement empty methods.
extension MediaProvider {
    var playbackFailureMessage: String? { nil }
    func catalogProgressUpdates() -> AsyncStream<MediaCatalogProgress?> {
        AsyncStream { $0.finish() }
    }
    func fetchOnDeck(library: PlexLibrary, limit: Int) async throws -> [PlexHubItem] {
        []
    }

    var supportsMetadataMatching: Bool { false }
    func defaultMetadataMatchQuery(ratingKey: String) -> String { "" }
    func searchMetadataMatches(query: String) async throws -> [MediaMetadataMatch] { [] }
    func applyMetadataMatch(ratingKey: String, match: MediaMetadataMatch) async {}
    func clearMetadataMatch(ratingKey: String) async {}
    var supportsAutomaticMetadataMatching: Bool { false }
    func applyBestMetadataMatches(
        onProgress: @escaping (MediaMetadataBatchProgress) -> Void
    ) async -> MediaMetadataBatchProgress {
        MediaMetadataBatchProgress(completed: 0, total: 0, matched: 0, failed: 0)
    }
    var supportsDownload: Bool { false }
    var acceptsLegacyDownloads: Bool { false }
    func uploadOfflineProgress(_ events: [OfflinePlaybackProgress]) async throws -> Set<UUID> { [] }
    func subtitleSidecars(for item: PlexPlayable, mediaIndex: Int) async -> [SidecarSubtitle] { [] }
    func thumbnailBIFURL(partID: Int) -> URL? { nil }
    func pingPlaybackSession() async {}
    func prepareDownloadSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int
    ) async -> DownloadSource? {
        guard let source = downloadURL(item: item, quality: quality, mediaIndex: mediaIndex) else { return nil }
        return DownloadSource(url: source.url, ext: source.ext)
    }
    func preparePlaybackSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int,
        audioStreamID: Int?,
        subtitleStreamID: Int?,
        offsetMillis: Int?,
        reason: PlaybackPreparationReason
    ) async -> PlaybackSource? {
        await preparePlaybackSource(item: item, quality: quality, mediaIndex: mediaIndex,
                                    audioStreamID: audioStreamID, subtitleStreamID: subtitleStreamID,
                                    offsetMillis: offsetMillis)
    }
    func preparePlaybackSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int,
        audioStreamID: Int?,
        subtitleStreamID: Int?,
        offsetMillis: Int?
    ) async -> PlaybackSource? {
        playbackSource(
            item: item,
            quality: quality,
            mediaIndex: mediaIndex,
            audioStreamID: audioStreamID,
            subtitleStreamID: subtitleStreamID,
            offsetMillis: offsetMillis
        )
    }
    var supportsServerScan: Bool { false }
    func refreshLibrary(libraryID: String) async throws {}
    func refreshAllLibraries() async throws {}
    func fetchOnDeck(limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchRecentlyWatched(limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchGenres(library: PlexLibrary) async throws -> [PlexGenre] { [] }
    func fetchCollections(limit: Int) async throws -> [MediaCollection] { [] }
    func fetchCollectionItems(collectionId: String, offset: Int, limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchRelated(ratingKey: String, limit: Int) async throws -> [PlexHubItem] { [] }
    func reportPlaybackStart(ratingKey: String, offset: Int) async {}
    func reportPlaybackProgress(ratingKey: String, offset: Int, duration: Int, paused: Bool) async {}
    func reportPlaybackStop(ratingKey: String, offset: Int, duration: Int) async {}
    func fetchItem(ratingKey: String) async throws -> PlexHubItem? { nil }
    func setWatched(ratingKey: String) async {}
    func setUnwatched(ratingKey: String) async {}
}
