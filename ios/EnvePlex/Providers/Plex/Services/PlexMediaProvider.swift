import Foundation

enum PlexConnectionMetadata {
    static let serverKey = "plexServer"

    static func encode(server: PlexServer) -> [String: String] {
        let tokenless = PlexServer(
            id: server.id,
            name: server.name,
            uri: server.uri,
            owned: server.owned,
            accessToken: "",
            connections: server.connections
        )
        guard let data = try? JSONEncoder().encode(tokenless),
              let json = String(data: data, encoding: .utf8) else {
            return [:]
        }
        return [serverKey: json]
    }

    static func decode(from connection: ServerConnection) -> PlexServer? {
        guard let json = connection.providerData?[serverKey],
              let data = json.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(PlexServer.self, from: data)
    }
}

// Adapts PlexVideoService to MediaProvider. New Plex connections carry their
// own server URL/token; the legacy fixed connection still reads PlexAuthStore.
@MainActor
final class PlexMediaProvider: MediaProvider {
    let connectionId: UUID
    private let connection: ServerConnection
    private let server: PlexServer?
    private let service = PlexVideoService.shared
    private(set) var playbackFailureMessage: String?

    init(connection: ServerConnection) {
        self.connectionId = connection.id
        self.connection = connection
        self.server = PlexConnectionMetadata.decode(from: connection)
    }

    var acceptsLegacyDownloads: Bool {
        ConnectionStore.shared.connections.first(where: { $0.type == .plex })?.id == connectionId
    }

    private func conn() throws -> PlexVideoService.ActiveConnection {
        if connection.id == ConnectionStore.plexConnectionID {
            guard let c = service.currentConnection() else { throw PlexError.invalidToken }
            return c
        }
        let token = ConnectionStore.shared.token(for: connection) ?? PlexAuthStore.shared.loadToken()
        guard let token, !token.isEmpty, !connection.url.isEmpty else { throw PlexError.invalidToken }
        return service.preferredConnection(PlexVideoService.ActiveConnection(
            serverUrl: connection.url,
            token: token,
            server: server,
            connectionId: connection.id
        ))
    }

    func activeConnection() -> PlexVideoService.ActiveConnection? {
        try? conn()
    }

    private var idPrefix: String { "\(connectionId.uuidString):" }

    private func scopedID(_ id: String) -> String {
        id.hasPrefix(idPrefix) ? id : idPrefix + id
    }

    private func rawID(_ id: String) -> String {
        id.hasPrefix(idPrefix) ? String(id.dropFirst(idPrefix.count)) : id
    }

    private func scoped(_ library: PlexLibrary) -> PlexLibrary {
        PlexLibrary(
            id: scopedID(library.id),
            title: library.title,
            kind: library.kind,
            updatedAt: library.updatedAt,
            artPath: library.artPath,
            thumbPath: library.thumbPath,
            itemCount: library.itemCount
        )
    }

    private func scoped(_ collection: MediaCollection) -> MediaCollection {
        MediaCollection(
            id: scopedID(collection.id),
            title: collection.title,
            summary: collection.summary,
            thumbPath: collection.thumbPath,
            artPath: collection.artPath,
            childCount: collection.childCount,
            sourceTitle: collection.sourceTitle
        )
    }

    private func raw(_ library: PlexLibrary) -> PlexLibrary {
        PlexLibrary(
            id: rawID(library.id),
            title: library.title,
            kind: library.kind,
            updatedAt: library.updatedAt,
            artPath: library.artPath,
            thumbPath: library.thumbPath,
            itemCount: library.itemCount
        )
    }

    private func scoped(_ item: PlexHubItem) -> PlexHubItem {
        switch item {
        case .movie(let movie):
            return .movie(scoped(movie))
        case .episode(let episode):
            return .episode(scoped(episode))
        case .show(let show):
            return .show(scoped(show))
        case .album(let album):
            return .album(PlexAlbum(
                id: scopedID(album.id),
                ratingKey: album.ratingKey,
                title: album.title,
                parentTitle: album.parentTitle,
                year: album.year,
                thumbPath: album.thumbPath,
                leafCount: album.leafCount,
                addedAt: album.addedAt
            ))
        }
    }

    private func scoped(_ movie: PlexMovie) -> PlexMovie {
        PlexMovie(
            id: scopedID(movie.id),
            ratingKey: movie.ratingKey,
            title: movie.title,
            year: movie.year,
            summary: movie.summary,
            contentRating: movie.contentRating,
            studio: movie.studio,
            audienceRating: movie.audienceRating,
            criticRating: movie.criticRating,
            durationMillis: movie.durationMillis,
            viewOffsetMillis: movie.viewOffsetMillis,
            viewCount: movie.viewCount,
            thumbPath: movie.thumbPath,
            artPath: movie.artPath,
            partKey: movie.partKey,
            addedAt: movie.addedAt,
            genres: movie.genres,
            directors: movie.directors,
            writers: movie.writers,
            cast: movie.cast,
            originallyAvailableAt: movie.originallyAvailableAt,
            versions: movie.versions,
            librarySectionID: movie.librarySectionID
        )
    }

    private func scoped(_ show: PlexShow) -> PlexShow {
        PlexShow(
            id: scopedID(show.id),
            ratingKey: show.ratingKey,
            title: show.title,
            year: show.year,
            summary: show.summary,
            contentRating: show.contentRating,
            audienceRating: show.audienceRating,
            criticRating: show.criticRating,
            thumbPath: show.thumbPath,
            artPath: show.artPath,
            childCount: show.childCount,
            leafCount: show.leafCount,
            viewedLeafCount: show.viewedLeafCount,
            addedAt: show.addedAt,
            genres: show.genres,
            studio: show.studio,
            librarySectionID: show.librarySectionID
        )
    }

    private func scoped(_ season: PlexSeason) -> PlexSeason {
        PlexSeason(
            id: scopedID(season.id),
            ratingKey: season.ratingKey,
            title: season.title,
            index: season.index,
            leafCount: season.leafCount,
            viewedLeafCount: season.viewedLeafCount,
            thumbPath: season.thumbPath,
            artPath: season.artPath,
            parentRatingKey: season.parentRatingKey,
            parentTitle: season.parentTitle
        )
    }

    private func scoped(_ episode: PlexEpisode) -> PlexEpisode {
        PlexEpisode(
            id: scopedID(episode.id),
            ratingKey: episode.ratingKey,
            title: episode.title,
            summary: episode.summary,
            index: episode.index,
            parentIndex: episode.parentIndex,
            durationMillis: episode.durationMillis,
            viewOffsetMillis: episode.viewOffsetMillis,
            viewCount: episode.viewCount,
            thumbPath: episode.thumbPath,
            artPath: episode.artPath,
            grandparentTitle: episode.grandparentTitle,
            grandparentRatingKey: episode.grandparentRatingKey,
            grandparentThumbPath: episode.grandparentThumbPath,
            parentTitle: episode.parentTitle,
            parentRatingKey: episode.parentRatingKey,
            librarySectionID: episode.librarySectionID,
            partKey: episode.partKey,
            addedAt: episode.addedAt,
            versions: episode.versions
        )
    }

    func validate() async throws {
        _ = try await service.fetchLibraries(connection: try conn())
    }

    // MARK: - Browsing

    func fetchLibraries() async throws -> [PlexLibrary] {
        try await service.fetchLibraries(connection: try conn()).map(scoped)
    }

    func fetchOnDeck(limit: Int) async throws -> [PlexHubItem] {
        try await service.fetchOnDeck(connection: try conn(), limit: limit).map(scoped)
    }

    func fetchOnDeck(library: PlexLibrary, limit: Int) async throws -> [PlexHubItem] {
        try await service.fetchOnDeck(
            connection: try conn(),
            sectionID: rawID(library.id),
            limit: limit
        ).map(scoped)
    }

    // Merge per-video-library feeds; the global endpoint drowns in albums on
    // servers that also host music/audiobooks.
    func fetchRecentlyAdded(limit: Int) async throws -> [PlexHubItem] {
        let c = try conn()
        let videoLibraries = try await service.fetchLibraries(connection: c).filter { $0.kind.isVideo }
        let merged = try await withThrowingTaskGroup(of: [PlexHubItem].self) { group in
            for library in videoLibraries {
                group.addTask {
                    (try? await self.service.fetchRecentlyAdded(connection: c, sectionID: library.id, limit: limit)) ?? []
                }
            }
            var all: [PlexHubItem] = []
            for try await items in group { all.append(contentsOf: items) }
            return all
        }
        return merged
            .sorted { ($0.addedAt ?? .distantPast) > ($1.addedAt ?? .distantPast) }
            .prefix(limit)
            .map(scoped)
    }

    func fetchRecentlyWatched(limit: Int) async throws -> [PlexHubItem] {
        try await service.fetchRecentlyWatched(connection: try conn(), limit: limit).map(scoped)
    }

    func fetchItems(
        library: PlexLibrary,
        sort: PlexLibrarySort,
        direction: PlexSortDirection,
        genreKey: String?,
        offset: Int,
        limit: Int
    ) async throws -> [PlexHubItem] {
        try await service.fetchAllItems(
            connection: try conn(),
            library: raw(library),
            sort: sort,
            direction: direction,
            genreKey: genreKey,
            offset: offset,
            limit: limit
        ).map(scoped)
    }

    func fetchGenres(library: PlexLibrary) async throws -> [PlexGenre] {
        try await service.fetchGenres(connection: try conn(), library: raw(library))
    }

    // MARK: - Collections

    func fetchCollections(limit: Int) async throws -> [MediaCollection] {
        try await service.fetchCollections(connection: try conn(), limit: limit).map(scoped)
    }

    func fetchCollectionItems(collectionId: String, offset: Int, limit: Int) async throws -> [PlexHubItem] {
        try await service.fetchCollectionItems(
            connection: try conn(),
            collectionId: rawID(collectionId),
            offset: offset,
            limit: limit
        ).map(scoped)
    }

    // MARK: - Server-side scan

    var supportsServerScan: Bool { true }

    func refreshLibrary(libraryID: String) async throws {
        try await service.refreshLibrary(connection: try conn(), sectionID: rawID(libraryID))
    }

    func refreshAllLibraries() async throws {
        try await service.refreshAllLibraries(connection: try conn())
    }

    // MARK: - Show hierarchy

    func fetchSeasons(show: PlexShow) async throws -> [PlexSeason] {
        try await service.fetchSeasons(connection: try conn(), show: show).map(scoped)
    }

    func fetchEpisodes(season: PlexSeason) async throws -> [PlexEpisode] {
        try await service.fetchEpisodes(connection: try conn(), season: season).map(scoped)
    }

    // MARK: - Detail / search

    func fetchFullMetadata(ratingKey: String, includeNextEpisode: Bool) async throws -> PlexFullMetadata {
        try await service.fetchFullMetadata(
            connection: try conn(),
            ratingKey: ratingKey,
            includeNextEpisode: includeNextEpisode
        )
    }

    func search(query: String, limit: Int) async throws -> [PlexHubItem] {
        try await service.search(connection: try conn(), query: query, limit: limit).map(scoped)
    }

    func fetchRelated(ratingKey: String, limit: Int) async throws -> [PlexHubItem] {
        try await service.fetchRelated(connection: try conn(), ratingKey: ratingKey, limit: limit).map(scoped)
    }

    // MARK: - Images

    func imageURL(path: String, width: Int, height: Int) -> URL? {
        guard let c = try? conn() else { return nil }
        return service.transcodedImageURL(connection: c, path: path, width: width, height: height)
    }

    // MARK: - Playback

    func preparePlaybackSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int,
        audioStreamID: Int?,
        subtitleStreamID: Int?,
        offsetMillis: Int?
    ) async -> PlaybackSource? {
        playbackFailureMessage = nil
        do {
            guard let url = try await service.preparePlaybackURL(
                connection: try conn(), item: item, quality: quality, mediaIndex: mediaIndex,
                audioStreamID: audioStreamID, subtitleStreamID: subtitleStreamID, offsetMillis: offsetMillis
            ) else { return nil }
            return PlaybackSource(url: url, container: "m3u8", isHLS: true)
        } catch {
            playbackFailureMessage = "Plex couldn't prepare the selected audio or subtitles. \(error.localizedDescription)"
            return nil
        }
    }

    func playbackSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int,
        audioStreamID: Int?,
        subtitleStreamID: Int?,
        offsetMillis: Int?
    ) -> PlaybackSource? {
        guard let c = try? conn(),
              let url = service.playbackURL(
                connection: c,
                item: item,
                quality: quality,
                mediaIndex: mediaIndex,
                audioStreamID: audioStreamID,
                subtitleStreamID: subtitleStreamID,
                offsetMillis: offsetMillis
              )
        else { return nil }
        // Plex always serves the universal HLS transcode → always AVKit-safe.
        return PlaybackSource(url: url, container: "m3u8", isHLS: true)
    }

    func pingPlaybackSession() async {
        guard let c = try? conn() else { return }
        await service.pingTranscodeSession(connection: c)
    }

    func downloadURL(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int) -> (url: URL, ext: String)? {
        guard let c = try? conn() else { return nil }
        return service.downloadURL(connection: c, item: item, quality: quality, mediaIndex: mediaIndex)
    }

    func prepareDownloadSource(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int) async -> DownloadSource? {
        guard let connection = try? conn() else { return nil }
        return try? await service.prepareDownloadSource(connection: connection, item: item, quality: quality, mediaIndex: mediaIndex)
    }

    var supportsDownload: Bool { true }

    func subtitleSidecars(for item: PlexPlayable, mediaIndex: Int) async -> [SidecarSubtitle] {
        guard let c = try? conn() else { return [] }
        return await service.externalSubtitles(connection: c, ratingKey: item.ratingKey, mediaIndex: mediaIndex)
    }

    func thumbnailBIFURL(partID: Int) -> URL? {
        guard let c = try? conn() else { return nil }
        return service.directImageURL(connection: c, path: "/library/parts/\(partID)/indexes/sd")
    }

    // MARK: - Session reporting / watch state

    func reportPlaybackStart(ratingKey: String, offset: Int) async {
        guard let c = try? conn() else { return }
        await service.reportPlaybackStart(connection: c, ratingKey: ratingKey, offset: offset)
    }

    func reportPlaybackProgress(ratingKey: String, offset: Int, duration: Int, paused: Bool) async {
        guard let c = try? conn() else { return }
        await service.reportPlaybackProgress(connection: c, ratingKey: ratingKey, offset: offset, duration: duration, paused: paused)
    }

    func reportPlaybackStop(ratingKey: String, offset: Int, duration: Int) async {
        guard let c = try? conn() else { return }
        await service.reportPlaybackStop(connection: c, ratingKey: ratingKey, offset: offset, duration: duration)
    }

    func fetchItem(ratingKey: String) async throws -> PlexHubItem? {
        guard let c = try? conn() else { return nil }
        return try await service.fetchHubItem(connection: c, ratingKey: ratingKey).map(scoped)
    }

    func setWatched(ratingKey: String) async {
        guard let c = try? conn() else { return }
        await service.setWatched(connection: c, ratingKey: ratingKey)
    }

    func setUnwatched(ratingKey: String) async {
        guard let c = try? conn() else { return }
        await service.setUnwatched(connection: c, ratingKey: ratingKey)
    }
}
