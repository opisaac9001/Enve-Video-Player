import Foundation
import UIKit

// Handles all per-server media API calls: browsing, metadata, playback URLs,
// session reporting, and watch state.
@MainActor
final class PlexVideoService {
    static let shared = PlexVideoService()

    private let session: URLSession
    private let clientIdentifier: String
    private let product: String
    private let appVersion: String
    private let deviceName: String
    private let deviceModel: String
    private let platformVersion: String
    private let decoder: JSONDecoder
    private let resolveServer: (PlexServer, String) async -> String?
    private var resolvedURLs: [String: String] = [:]
    private var resolutionTasks: [String: Task<String?, Never>] = [:]
    private var playbackParts: [String: (ratingKey: String, parts: [PlexPartDTO?])] = [:]
    private var transcodeSessions: [String: String] = [:]
    private var playbackPreparations: [String: Task<URL?, Error>] = [:]

    init(session: URLSession? = nil,
         resolveServer: @escaping (PlexServer, String) async -> String? = {
             await PlexService.shared.findBestConnection(server: $0, token: $1)
         }) {
        self.session = session ?? URLSession.makeMediaSession(timeoutRequest: 20, timeoutResource: 20)
        self.resolveServer = resolveServer
        clientIdentifier = PlexAuthStore.shared.loadClientIdentifier()
        product = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Enve Video Player"
        appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        deviceName = UIDevice.current.name
        deviceModel = UIDevice.current.model
        platformVersion = UIDevice.current.systemVersion
        decoder = JSONDecoder()
    }

    // MARK: - Active connection

    struct ActiveConnection: Equatable {
        let serverUrl: String
        let token: String
        let server: PlexServer?
        let connectionId: UUID?
        var sourceKey: String { connectionId?.uuidString ?? "legacy" }

        init(serverUrl: String, token: String, server: PlexServer? = nil, connectionId: UUID? = nil) {
            self.serverUrl = serverUrl
            self.token = token
            self.server = server
            self.connectionId = connectionId
        }
    }

    func currentConnection() -> ActiveConnection? {
        let auth = PlexAuthStore.shared
        // Prefer the live resolver's URL — that's the one that survived the last race
        // against the active network path. Fall back to the persisted hint so artwork
        // URLs work synchronously before the resolver warms.
        let resolved = PlexConnectionResolver.shared.currentURL
        let url = (resolved?.isEmpty == false ? resolved : nil) ?? auth.loadServerUrl()
        guard let url, !url.isEmpty,
              let token = auth.tokenForServerRequests(), !token.isEmpty
        else { return nil }
        return preferredConnection(ActiveConnection(
            serverUrl: url,
            token: token,
            server: auth.loadServer(),
            connectionId: ConnectionStore.plexConnectionID
        ))
    }

    func preferredConnection(_ connection: ActiveConnection) -> ActiveConnection {
        guard let resolvedURL = resolvedURLs[connection.sourceKey] else { return connection }
        return ActiveConnection(
            serverUrl: resolvedURL,
            token: connection.token,
            server: connection.server,
            connectionId: connection.connectionId
        )
    }

    // MARK: - Request builder

    private func makeRequest(
        serverUrl: String,
        path: String,
        query: [URLQueryItem] = [],
        token: String,
        method: String = "GET"
    ) throws -> URLRequest {
        guard let base = URL(string: serverUrl) else { throw PlexError.invalidURL }
        var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
        comps?.path = path
        var items = query
        items.append(URLQueryItem(name: "X-Plex-Token", value: token))
        comps?.queryItems = items
        guard let url = comps?.url else { throw PlexError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        applyHeaders(&req, token: token)
        req.timeoutInterval = 20
        return req
    }

    private func applyHeaders(_ req: inout URLRequest, token: String) {
        req.setValue(product, forHTTPHeaderField: "X-Plex-Product")
        req.setValue(appVersion, forHTTPHeaderField: "X-Plex-Version")
        req.setValue(deviceModel, forHTTPHeaderField: "X-Plex-Device")
        req.setValue(deviceName, forHTTPHeaderField: "X-Plex-Device-Name")
        req.setValue("iOS", forHTTPHeaderField: "X-Plex-Platform")
        req.setValue(platformVersion, forHTTPHeaderField: "X-Plex-Platform-Version")
        req.setValue(clientIdentifier, forHTTPHeaderField: "X-Plex-Client-Identifier")
        req.setValue("player,controller", forHTTPHeaderField: "X-Plex-Provides")
    }

    private func fetchJSON<Item: Decodable>(_ req: URLRequest, _ type: Item.Type, connection: ActiveConnection) async throws -> [Item] {
        let (data, response) = try await performData(req, connection: connection)
        guard let http = response as? HTTPURLResponse else { throw PlexError.serverUnreachable }
        guard (200...299).contains(http.statusCode) else {
            throw PlexError.unknownStatusCode(http.statusCode)
        }
        let envelope = try decoder.decode(PlexMediaContainerEnvelope<Item>.self, from: data)
        return envelope.MediaContainer.Metadata ?? []
    }

    // Resolve once per source before its first metadata request, then retry the two-pass
    // race if that selected endpoint later fails with a connection-class error.
    private func performData(_ req: URLRequest, connection: ActiveConnection) async throws -> (Data, URLResponse) {
        guard let prepared = try await rebase(req, connection: connection) else {
            throw PlexError.invalidURL
        }
        do {
            return try await session.data(for: prepared)
        } catch let err as URLError where Self.isConnectionFailure(err) {
            resolvedURLs[connection.sourceKey] = nil
            guard let retry = try await rebase(req, connection: connection) else { throw err }
            return try await session.data(for: retry)
        }
    }

    // Swap the scheme/host/port of a previously-built request for whatever the
    // resolver now considers current. Path and query (including X-Plex-Token) are
    // preserved unchanged.
    private func rebase(_ req: URLRequest, connection: ActiveConnection) async throws -> URLRequest? {
        let newBase = try await resolveBaseURL(for: connection)
        guard let url = req.url,
              let baseComps = URLComponents(string: newBase),
              var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        comps.scheme = baseComps.scheme
        comps.host = baseComps.host
        comps.port = baseComps.port
        guard let rebuilt = comps.url else { return nil }
        var newReq = req
        newReq.url = rebuilt
        return newReq
    }

    private func resolveBaseURL(for connection: ActiveConnection) async throws -> String {
        if let resolved = resolvedURLs[connection.sourceKey] { return resolved }
        if let task = resolutionTasks[connection.sourceKey] {
            guard let resolved = await task.value else { throw PlexError.serverUnreachable }
            return resolved
        }

        let task: Task<String?, Never>
        if let server = connection.server {
            task = Task {
                await resolveServer(server, connection.token)
            }
        } else {
            PlexConnectionResolver.shared.markCurrentStale()
            task = Task { try? await PlexConnectionResolver.shared.currentServerURL() }
        }
        resolutionTasks[connection.sourceKey] = task
        let resolved = await task.value
        resolutionTasks[connection.sourceKey] = nil
        guard let resolved else { throw PlexError.serverUnreachable }

        resolvedURLs[connection.sourceKey] = resolved
        if let id = connection.connectionId, id != ConnectionStore.plexConnectionID {
            if resolved != connection.serverUrl {
                ConnectionStore.shared.updatePlexConnectionURL(id: id, url: resolved)
            }
        } else {
            PlexConnectionResolver.shared.recordResolvedURL(resolved)
        }
        return resolved
    }

    private static func isConnectionFailure(_ err: URLError) -> Bool {
        switch err.code {
        case .cannotConnectToHost, .cannotFindHost, .timedOut,
             .networkConnectionLost, .notConnectedToInternet,
             .dnsLookupFailed, .secureConnectionFailed,
             .internationalRoamingOff, .dataNotAllowed:
            return true
        default:
            return false
        }
    }

    // MARK: - Libraries

    func fetchLibraries(connection: ActiveConnection) async throws -> [PlexLibrary] {
        let req = try makeRequest(serverUrl: connection.serverUrl, path: "/library/sections", token: connection.token)
        let (data, response) = try await performData(req, connection: connection)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw PlexError.serverUnreachable
        }
        let env = try decoder.decode(PlexDirectoryEnvelope.self, from: data)
        return (env.MediaContainer.Directory ?? []).compactMap { dir -> PlexLibrary? in
            guard let key = dir.key, let title = dir.title, let type = dir.type else { return nil }
            let kind: PlexLibraryKind
            switch type {
            case "movie": kind = .movie
            case "show":  kind = .show
            case "artist": kind = .music
            case "photo": kind = .photo
            default:      return nil
            }
            return PlexLibrary(
                id: key,
                title: title,
                kind: kind,
                updatedAt: dir.updatedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) },
                artPath: dir.art,
                thumbPath: dir.thumb,
                itemCount: dir.count
            )
        }
    }

    // MARK: - Server-side scan

    func refreshLibrary(connection: ActiveConnection, sectionID: String) async throws {
        try await fireRefresh(path: "/library/sections/\(sectionID)/refresh", connection: connection)
    }

    func refreshAllLibraries(connection: ActiveConnection) async throws {
        try await fireRefresh(path: "/library/sections/all/refresh", connection: connection)
    }

    private func fireRefresh(path: String, connection: ActiveConnection) async throws {
        let req = try makeRequest(serverUrl: connection.serverUrl, path: path, token: connection.token)
        let (_, response) = try await performData(req, connection: connection)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw PlexError.serverUnreachable
        }
    }

    // MARK: - Hub feeds

    func fetchOnDeck(connection: ActiveConnection, limit: Int = 20) async throws -> [PlexHubItem] {
        let req = try makeRequest(
            serverUrl: connection.serverUrl,
            path: "/library/onDeck",
            query: [URLQueryItem(name: "X-Plex-Container-Size", value: String(limit))],
            token: connection.token
        )
        return try await fetchJSON(req, PlexMetadataDTO.self, connection: connection).compactMap { hubItem(from: $0) }
    }

    func fetchOnDeck(connection: ActiveConnection, sectionID: String, limit: Int = 20) async throws -> [PlexHubItem] {
        let req = try makeRequest(
            serverUrl: connection.serverUrl,
            path: "/library/sections/\(sectionID)/onDeck",
            query: [URLQueryItem(name: "X-Plex-Container-Size", value: String(limit))],
            token: connection.token
        )
        return try await fetchJSON(req, PlexMetadataDTO.self, connection: connection).compactMap { hubItem(from: $0) }
    }

    func fetchRecentlyAdded(connection: ActiveConnection, limit: Int = 30) async throws -> [PlexHubItem] {
        let req = try makeRequest(
            serverUrl: connection.serverUrl,
            path: "/library/recentlyAdded",
            query: [URLQueryItem(name: "X-Plex-Container-Size", value: String(limit))],
            token: connection.token
        )
        return try await fetchJSON(req, PlexMetadataDTO.self, connection: connection).compactMap { hubItem(from: $0) }
    }

    func fetchRecentlyAdded(connection: ActiveConnection, sectionID: String, limit: Int = 30) async throws -> [PlexHubItem] {
        let req = try makeRequest(
            serverUrl: connection.serverUrl,
            path: "/library/sections/\(sectionID)/recentlyAdded",
            query: [URLQueryItem(name: "X-Plex-Container-Size", value: String(limit))],
            token: connection.token
        )
        return try await fetchJSON(req, PlexMetadataDTO.self, connection: connection).compactMap { hubItem(from: $0) }
    }

    func fetchRecentlyWatched(connection: ActiveConnection, limit: Int = 20) async throws -> [PlexHubItem] {
        let req = try makeRequest(
            serverUrl: connection.serverUrl,
            path: "/status/sessions/history/all",
            query: [
                URLQueryItem(name: "sort", value: "viewedAt:desc"),
                URLQueryItem(name: "X-Plex-Container-Start", value: "0"),
                URLQueryItem(name: "X-Plex-Container-Size", value: String(limit))
            ],
            token: connection.token
        )
        // History records carry ratingKey + type; map via hubItem(). De-dup by
        // ratingKey so the same item appearing multiple times only shows once.
        var seen = Set<String>()
        return try await fetchJSON(req, PlexMetadataDTO.self, connection: connection).compactMap { dto -> PlexHubItem? in
            guard let key = dto.ratingKey, !seen.contains(key) else { return nil }
            seen.insert(key)
            return hubItem(from: dto)
        }
    }

    func fetchAllItems(
        connection: ActiveConnection,
        library: PlexLibrary,
        sort: PlexLibrarySort = .title,
        direction: PlexSortDirection = .ascending,
        genreKey: String? = nil,
        offset: Int = 0,
        limit: Int = 100
    ) async throws -> [PlexHubItem] {
        var query: [URLQueryItem] = [
            URLQueryItem(name: "type", value: library.kind.plexTypeCode),
            URLQueryItem(name: "sort", value: "\(sort.plexFieldKey):\(direction.plexSuffix)"),
            URLQueryItem(name: "X-Plex-Container-Start", value: String(offset)),
            URLQueryItem(name: "X-Plex-Container-Size", value: String(limit))
        ]
        if let genreKey { query.append(URLQueryItem(name: "genre", value: genreKey)) }
        let req = try makeRequest(
            serverUrl: connection.serverUrl,
            path: "/library/sections/\(library.id)/all",
            query: query,
            token: connection.token
        )
        return try await fetchJSON(req, PlexMetadataDTO.self, connection: connection).compactMap { hubItem(from: $0) }
    }

    func fetchHubItem(connection: ActiveConnection, ratingKey: String) async throws -> PlexHubItem? {
        let req = try makeRequest(
            serverUrl: connection.serverUrl,
            path: "/library/metadata/\(ratingKey)",
            token: connection.token
        )
        return try await fetchJSON(req, PlexMetadataDTO.self, connection: connection).compactMap { hubItem(from: $0) }.first
    }

    func fetchGenres(connection: ActiveConnection, library: PlexLibrary) async throws -> [PlexGenre] {
        let req = try makeRequest(
            serverUrl: connection.serverUrl,
            path: "/library/sections/\(library.id)/genre",
            token: connection.token
        )
        let (data, response) = try await performData(req, connection: connection)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw PlexError.serverUnreachable
        }
        let env = try decoder.decode(PlexDirectoryEnvelope.self, from: data)
        return (env.MediaContainer.Directory ?? []).compactMap { dir -> PlexGenre? in
            guard let key = dir.key, let title = dir.title else { return nil }
            return PlexGenre(key: key, title: title)
        }
    }

    // MARK: - Collections

    // Merge each video library's collections; the server has no global endpoint.
    // Dedup by id, sort by title, cap at `limit`.
    func fetchCollections(connection: ActiveConnection, limit: Int = 100) async throws -> [MediaCollection] {
        let videoLibraries = try await fetchLibraries(connection: connection).filter { $0.kind.isVideo }
        var merged: [MediaCollection] = []
        for library in videoLibraries {
            let req = try makeRequest(
                serverUrl: connection.serverUrl,
                path: "/library/sections/\(library.id)/collections",
                query: [
                    URLQueryItem(name: "X-Plex-Container-Start", value: "0"),
                    URLQueryItem(name: "X-Plex-Container-Size", value: String(limit))
                ],
                token: connection.token
            )
            let dtos = (try? await fetchJSON(req, PlexMetadataDTO.self, connection: connection)) ?? []
            merged.append(contentsOf: dtos.compactMap { collection(from: $0, sourceTitle: library.title) })
        }
        var seen = Set<String>()
        return merged
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.title.lowercased() < $1.title.lowercased() }
            .prefix(limit)
            .map { $0 }
    }

    func fetchCollectionItems(
        connection: ActiveConnection,
        collectionId: String,
        offset: Int,
        limit: Int
    ) async throws -> [PlexHubItem] {
        let query = [
            URLQueryItem(name: "X-Plex-Container-Start", value: String(offset)),
            URLQueryItem(name: "X-Plex-Container-Size", value: String(limit))
        ]
        let primary = try makeRequest(
            serverUrl: connection.serverUrl,
            path: "/library/collections/\(collectionId)/children",
            query: query,
            token: connection.token
        )
        if let dtos = try? await fetchJSON(primary, PlexMetadataDTO.self, connection: connection), !dtos.isEmpty {
            return dtos.compactMap { hubItem(from: $0) }
        }
        // Some servers key collection children under /library/metadata instead.
        let fallback = try makeRequest(
            serverUrl: connection.serverUrl,
            path: "/library/metadata/\(collectionId)/children",
            query: query,
            token: connection.token
        )
        return try await fetchJSON(fallback, PlexMetadataDTO.self, connection: connection).compactMap { hubItem(from: $0) }
    }

    // MARK: - Show hierarchy

    func fetchSeasons(connection: ActiveConnection, show: PlexShow) async throws -> [PlexSeason] {
        let req = try makeRequest(
            serverUrl: connection.serverUrl,
            path: "/library/metadata/\(show.ratingKey)/children",
            token: connection.token
        )
        return try await fetchJSON(req, PlexMetadataDTO.self, connection: connection).compactMap { season(from: $0) }
    }

    func fetchEpisodes(connection: ActiveConnection, season: PlexSeason) async throws -> [PlexEpisode] {
        let req = try makeRequest(
            serverUrl: connection.serverUrl,
            path: "/library/metadata/\(season.ratingKey)/children",
            token: connection.token
        )
        return try await fetchJSON(req, PlexMetadataDTO.self, connection: connection).compactMap { episode(from: $0) }
    }

    // MARK: - Full metadata (tracks, markers, cast)

    func fetchFullMetadata(
        connection: ActiveConnection,
        ratingKey: String,
        includeNextEpisode: Bool = false
    ) async throws -> PlexFullMetadata {
        let req = try makeRequest(
            serverUrl: connection.serverUrl,
            path: "/library/metadata/\(ratingKey)",
            query: [
                URLQueryItem(name: "includeMarkers", value: "1"),
                URLQueryItem(name: "includeChapters", value: "1"),
                URLQueryItem(name: "includeChildren", value: "1")
            ],
            token: connection.token
        )
        let dtos = try await fetchJSON(req, PlexMetadataDTO.self, connection: connection)
        guard let dto = dtos.first else { throw PlexError.unknownStatusCode(404) }

        playbackParts[connection.sourceKey] = (ratingKey, (dto.Media ?? []).map { $0.Part?.first })
        let mediaTracks = Dictionary(uniqueKeysWithValues: (dto.Media ?? []).enumerated().map { index, media in
            let part = media.Part?.first
            let tracks = (part?.Stream ?? []).compactMap { stream -> PlexVideoTrack? in
                guard let id = stream.id, let kind = PlexVideoTrack.Kind(rawValue: stream.streamType ?? 0) else { return nil }
                return PlexVideoTrack(
                    id: id, kind: kind,
                    isDefault: stream.default ?? false,
                    isSelected: stream.selected ?? false,
                    language: stream.language,
                    languageCode: stream.languageCode,
                    displayTitle: stream.extendedDisplayTitle ?? stream.displayTitle ?? stream.language
                        ?? (kind == .audio ? "Audio" : "Subtitle"),
                    codec: stream.codec,
                    isForced: kind == .subtitle && (stream.forced ?? false)
                )
            }
            return (index, PlexMediaTracks(
                partID: part?.id,
                audioTracks: tracks.filter { $0.kind == .audio },
                subtitleTracks: tracks.filter { $0.kind == .subtitle },
                bifPartID: part?.indexes == "sd" ? part?.id : nil
            ))
        })

        let markers: [PlexMarker] = (dto.Marker ?? []).compactMap { m -> PlexMarker? in
            guard let start = m.startTimeOffset, let end = m.endTimeOffset,
                  let kind = PlexMarker.Kind(rawValue: m.type ?? "") else { return nil }
            return PlexMarker(kind: kind, startMillis: start, endMillis: end)
        }

        let chapters: [PlexChapter] = (dto.Chapter ?? []).enumerated().compactMap { idx, c -> PlexChapter? in
            guard let start = c.startTimeOffset, let end = c.endTimeOffset else { return nil }
            let title = c.tag?.isEmpty == false ? c.tag! : "Chapter \((c.index ?? idx) + 1)"
            return PlexChapter(
                id: c.id ?? idx,
                index: c.index ?? idx,
                title: title,
                startMillis: start,
                endMillis: end,
                thumbPath: c.thumb
            )
        }

        let versions: [PlexMediaVersion] = (dto.Media ?? []).enumerated().compactMap { idx, media -> PlexMediaVersion? in
            guard let id = media.id else { return nil }
            return PlexMediaVersion(
                mediaIndex: idx,
                id: id,
                videoResolution: media.videoResolution,
                bitrateKbps: media.bitrate,
                container: media.container,
                videoCodec: media.videoCodec,
                audioCodec: media.audioCodec,
                partSizeBytes: media.Part?.first?.size,
                durationMillis: media.duration
            )
        }

        var nextEpisode: PlexEpisode?
        var previousEpisode: PlexEpisode?
        if includeNextEpisode, dto.type == "episode",
           let showKey = dto.grandparentRatingKey, let currentKey = dto.ratingKey {
            (previousEpisode, nextEpisode) = await fetchAdjacentEpisodes(connection: connection, showRatingKey: showKey, around: currentKey)
        }

        return PlexFullMetadata(
            ratingKey: dto.ratingKey ?? ratingKey,
            mediaPartID: mediaTracks[0]?.partID,
            audioTracks: mediaTracks[0]?.audioTracks ?? [],
            subtitleTracks: mediaTracks[0]?.subtitleTracks ?? [],
            markers: markers,
            chapters: chapters,
            viewCount: dto.viewCount ?? 0,
            viewOffsetMillis: dto.viewOffset ?? 0,
            durationMillis: dto.duration ?? 0,
            nextEpisode: nextEpisode,
            genres: dto.Genre?.compactMap { $0.tag } ?? [],
            directors: dto.Director?.compactMap { $0.tag } ?? [],
            writers: dto.Writer?.compactMap { $0.tag } ?? [],
            cast: dto.Role?.compactMap { r -> PlexCastMember? in
                guard let id = r.id, let name = r.tag else { return nil }
                return PlexCastMember(id: id, name: name, role: r.role, thumbPath: r.thumb)
            } ?? [],
            studio: dto.studio,
            contentRating: dto.contentRating,
            audienceRating: dto.audienceRating,
            criticRating: dto.rating,
            versions: versions,
            bifPartID: mediaTracks[0]?.bifPartID,
            previousEpisode: previousEpisode,
            mediaTracksByIndex: mediaTracks
        )
    }

    // MARK: - External subtitles (offline sidecars)

    /// Sidecar subtitle files to download next to the video. Embedded subtitle
    /// streams carry no `key` and are skipped — they travel inside the media file.
    func externalSubtitles(connection: ActiveConnection, ratingKey: String, mediaIndex: Int = 0) async -> [SidecarSubtitle] {
        guard let req = try? makeRequest(
                serverUrl: connection.serverUrl,
                path: "/library/metadata/\(ratingKey)",
                token: connection.token
              ),
              let dtos = try? await fetchJSON(req, PlexMetadataDTO.self, connection: connection),
              let dto = dtos.first else { return [] }
        let media = dto.Media ?? []
        let part = (mediaIndex < media.count ? media[mediaIndex] : media.first)?.Part?.first
        let streams = part?.Stream ?? []
        return streams.compactMap { s -> SidecarSubtitle? in
            guard s.streamType == 3, let key = s.key, !key.isEmpty,
                  let base = URL(string: connection.serverUrl),
                  var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
            comps.path = key.hasPrefix("/") ? key : "/" + key
            comps.queryItems = [
                URLQueryItem(name: "download", value: "1"),
                URLQueryItem(name: "X-Plex-Token", value: connection.token)
            ]
            guard let url = comps.url else { return nil }
            return SidecarSubtitle(
                url: url,
                ext: Self.subtitleExtension(format: s.format, codec: s.codec),
                language: s.language,
                displayTitle: s.extendedDisplayTitle ?? s.displayTitle ?? s.language ?? "Subtitle",
                isForced: s.forced ?? false
            )
        }
    }

    static func subtitleExtension(format: String?, codec: String?) -> String {
        let raw = (format ?? codec ?? "srt").lowercased()
        switch raw {
        case "subrip", "srt": return "srt"
        case "ass", "ssa":    return "ass"
        case "webvtt", "vtt": return "vtt"
        case "":              return "srt"
        default:              return raw
        }
    }

    // allLeaves returns the show's episodes in season/episode order; "up next"
    // is simply the entry after the current one. Failures degrade to no prompt.
    private func fetchAdjacentEpisodes(connection: ActiveConnection, showRatingKey: String, around ratingKey: String) async -> (previous: PlexEpisode?, next: PlexEpisode?) {
        guard let req = try? makeRequest(
            serverUrl: connection.serverUrl,
            path: "/library/metadata/\(showRatingKey)/allLeaves",
            token: connection.token
        ),
        let episodes = try? await fetchJSON(req, PlexMetadataDTO.self, connection: connection).compactMap({ episode(from: $0) }),
        let idx = episodes.firstIndex(where: { $0.ratingKey == ratingKey })
        else { return (nil, nil) }
        return (
            idx > 0 ? episodes[idx - 1] : nil,
            idx + 1 < episodes.count ? episodes[idx + 1] : nil
        )
    }

    // MARK: - Search

    func search(connection: ActiveConnection, query: String, limit: Int = 30) async throws -> [PlexHubItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let req = try makeRequest(
            serverUrl: connection.serverUrl,
            path: "/hubs/search",
            query: [
                URLQueryItem(name: "query", value: trimmed),
                URLQueryItem(name: "limit", value: String(limit))
            ],
            token: connection.token
        )
        let (data, response) = try await performData(req, connection: connection)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw PlexError.serverUnreachable
        }
        let decoded = try decoder.decode(PlexHubsSearchEnvelope.self, from: data)
        let kept: Set<String> = ["movie", "show", "episode"]
        var items: [PlexHubItem] = []
        for hub in decoded.MediaContainer.Hub ?? [] {
            guard let type = hub.type, kept.contains(type) else { continue }
            items += (hub.Metadata ?? []).compactMap { hubItem(from: $0) }
        }
        return items
    }

    // Related / "More Like This" — the metadata's related hubs, flattened and
    // de-duplicated. Reuses the hub envelope from search.
    func fetchRelated(connection: ActiveConnection, ratingKey: String, limit: Int = 20) async throws -> [PlexHubItem] {
        let req = try makeRequest(
            serverUrl: connection.serverUrl,
            path: "/library/metadata/\(ratingKey)/related",
            query: [URLQueryItem(name: "X-Plex-Container-Size", value: String(limit))],
            token: connection.token
        )
        let (data, response) = try await performData(req, connection: connection)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw PlexError.serverUnreachable
        }
        let decoded = try decoder.decode(PlexHubsSearchEnvelope.self, from: data)
        let kept: Set<String> = ["movie", "show"]
        var seen = Set<String>()
        var items: [PlexHubItem] = []
        for hub in decoded.MediaContainer.Hub ?? [] {
            guard let type = hub.type, kept.contains(type) else { continue }
            for dto in hub.Metadata ?? [] {
                guard let item = hubItem(from: dto), !seen.contains(item.ratingKey) else { continue }
                seen.insert(item.ratingKey)
                items.append(item)
            }
        }
        return Array(items.prefix(limit))
    }

    // MARK: - Image URLs

    func transcodedImageURL(connection: ActiveConnection, path: String, width: Int, height: Int) -> URL? {
        var comps = URLComponents(string: "\(connection.serverUrl)/photo/:/transcode")
        comps?.queryItems = [
            URLQueryItem(name: "url", value: path),
            URLQueryItem(name: "width", value: String(width)),
            URLQueryItem(name: "height", value: String(height)),
            URLQueryItem(name: "minSize", value: "1"),
            URLQueryItem(name: "upscale", value: "1"),
            URLQueryItem(name: "X-Plex-Token", value: connection.token)
        ]
        return comps?.url
    }

    func directImageURL(connection: ActiveConnection, path: String) -> URL? {
        guard let base = URL(string: connection.serverUrl) else { return nil }
        var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
        comps?.path = path
        comps?.queryItems = [URLQueryItem(name: "X-Plex-Token", value: connection.token)]
        return comps?.url
    }

    // MARK: - Playback URL (universal transcode / direct stream)

    func preparePlaybackURL(
        connection: ActiveConnection,
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int,
        audioStreamID: Int?,
        subtitleStreamID: Int?,
        offsetMillis: Int?
    ) async throws -> URL? {
        let previous = playbackPreparations[connection.sourceKey]
        let preparation = Task<URL?, Error> { [self] in
            // Part selection and session replacement must finish in the order requested.
            _ = await previous?.result
            if audioStreamID != nil || subtitleStreamID != nil {
                if playbackParts[connection.sourceKey]?.ratingKey != item.ratingKey {
                    _ = try await fetchFullMetadata(connection: connection, ratingKey: item.ratingKey)
                }
                guard let parts = playbackParts[connection.sourceKey]?.parts,
                      parts.indices.contains(mediaIndex), let part = parts[mediaIndex], let partID = part.id else {
                    throw PlexError.httpError(code: 404, body: "The selected video version is unavailable.")
                }
                let streams = part.Stream ?? []
                guard audioStreamID == nil || streams.contains(where: { $0.id == audioStreamID && $0.streamType == 2 }),
                      subtitleStreamID == nil || subtitleStreamID == PlexVideoTrack.subtitlesOffID
                        || streams.contains(where: { $0.id == subtitleStreamID && $0.streamType == 3 }) else {
                    throw PlexError.httpError(code: 400, body: "The selected track is unavailable in this video version.")
                }
                try await selectStreams(connection: preferredConnection(connection), partID: partID,
                                        audioStreamID: audioStreamID, subtitleStreamID: subtitleStreamID)
            }
            if let sessionID = transcodeSessions[connection.sourceKey] {
                let request = try makeRequest(
                    serverUrl: preferredConnection(connection).serverUrl,
                    path: "/video/:/transcode/universal/stop",
                    query: [URLQueryItem(name: "session", value: sessionID)], token: connection.token
                )
                try? await requireSuccess(request, connection: connection)
            }
            guard let url = playbackURL(connection: preferredConnection(connection), item: item, quality: quality,
                                        mediaIndex: mediaIndex, audioStreamID: audioStreamID,
                                        subtitleStreamID: subtitleStreamID, offsetMillis: offsetMillis),
                  var decision = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
            // PMS replays its cached stream choice on start unless a decision for the new selection lands first.
            decision.path = "/video/:/transcode/universal/decision"
            guard let decisionURL = decision.url else { return nil }
            try await requireSuccess(URLRequest(url: decisionURL, timeoutInterval: 20), connection: connection)
            return try await rebase(URLRequest(url: url), connection: connection)?.url
        }
        playbackPreparations[connection.sourceKey] = preparation
        return try await preparation.value
    }

    func selectStreams(connection: ActiveConnection, partID: Int,
                       audioStreamID: Int?, subtitleStreamID: Int?) async throws {
        var query: [URLQueryItem] = []
        if let audioStreamID { query.append(URLQueryItem(name: "audioStreamID", value: String(audioStreamID))) }
        if let subtitleStreamID { query.append(URLQueryItem(name: "subtitleStreamID", value: String(subtitleStreamID))) }
        guard !query.isEmpty else { return }
        // PMS decides from the part's stored selection, not subtitleStreamID in the transcode URL.
        try await requireSuccess(makeRequest(serverUrl: connection.serverUrl, path: "/library/parts/\(partID)",
                                             query: query, token: connection.token, method: "PUT"), connection: connection)
    }

    private func requireSuccess(_ request: URLRequest, connection: ActiveConnection) async throws {
        let (_, response) = try await performData(request, connection: connection)
        guard let response = response as? HTTPURLResponse else { throw PlexError.serverUnreachable }
        guard (200...299).contains(response.statusCode) else {
            throw PlexError.unknownStatusCode(response.statusCode)
        }
    }

    func playbackURL(
        connection: ActiveConnection,
        item: PlexPlayable,
        quality: PlexVideoQuality = .auto,
        mediaIndex: Int = 0,
        audioStreamID: Int? = nil,
        subtitleStreamID: Int? = nil,
        offsetMillis: Int? = nil
    ) -> URL? {
        guard let base = URL(string: connection.serverUrl) else { return nil }
        var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
        comps?.path = "/video/:/transcode/universal/start.m3u8"
        let session = UUID().uuidString.lowercased()
        transcodeSessions[connection.sourceKey] = session
        var items: [URLQueryItem] = [
            URLQueryItem(name: "path", value: "/library/metadata/\(item.ratingKey)"),
            URLQueryItem(name: "mediaIndex", value: String(mediaIndex)),
            URLQueryItem(name: "partIndex", value: "0"),
            URLQueryItem(name: "protocol", value: "hls"),
            URLQueryItem(name: "fastSeek", value: "1"),
            URLQueryItem(name: "directPlay", value: "0"),
            URLQueryItem(name: "directStream", value: "1"),
            URLQueryItem(name: "directStreamAudio", value: "1"),
            URLQueryItem(name: "subtitles", value: subtitleStreamID == PlexVideoTrack.subtitlesOffID ? "none" : "burn"),
            URLQueryItem(name: "advancedSubtitles", value: "burn"),
            URLQueryItem(name: "subtitleSize", value: "100"),
            URLQueryItem(name: "audioBoost", value: "100"),
            URLQueryItem(name: "location", value: "lan"),
            // AVPlayer seeks on the full timeline; a server offset would apply resume twice.
            URLQueryItem(name: "offset", value: "0"),
            URLQueryItem(name: "maxVideoBitrate", value: String(quality.maxBitrateKbps)),
            URLQueryItem(name: "videoQuality", value: "100"),
            URLQueryItem(name: "videoResolution", value: quality.videoResolution),
            URLQueryItem(name: "session", value: session),
            // PMS answers 400 when an item it is already serving restarts under a new session identifier.
            URLQueryItem(name: "X-Plex-Session-Identifier", value: clientIdentifier),
            URLQueryItem(name: "X-Plex-Client-Identifier", value: clientIdentifier),
            URLQueryItem(name: "X-Plex-Product", value: product),
            URLQueryItem(name: "X-Plex-Version", value: appVersion),
            URLQueryItem(name: "X-Plex-Platform", value: "iOS"),
            URLQueryItem(name: "X-Plex-Platform-Version", value: platformVersion),
            URLQueryItem(name: "X-Plex-Device", value: deviceModel),
            URLQueryItem(name: "X-Plex-Device-Name", value: deviceName),
            URLQueryItem(name: "X-Plex-Token", value: connection.token)
        ]
        if let audioID = audioStreamID {
            items.append(URLQueryItem(name: "audioStreamID", value: String(audioID)))
        }
        comps?.queryItems = items
        return comps?.url
    }

    func prepareDownloadSource(connection: ActiveConnection, item: PlexPlayable,
                               quality: PlexVideoQuality, mediaIndex: Int) async throws -> DownloadSource? {
        resolvedURLs[connection.sourceKey] = nil
        let base = try await resolveBaseURL(for: connection)
        let current = ActiveConnection(serverUrl: base, token: connection.token,
                                       server: connection.server, connectionId: connection.connectionId)
        guard let source = downloadURL(connection: current, item: item, quality: quality, mediaIndex: mediaIndex) else { return nil }
        return DownloadSource(url: source.url, ext: source.ext)
    }

    /// Returns a URL the URLSession.downloadTask can fetch as a single file, plus the
    /// file extension to save it under. Prefers the original Part file (no transcoding,
    /// instant byte stream); falls back to transcoded MP4 if no part key is available.
    func downloadURL(
        connection: ActiveConnection,
        item: PlexPlayable,
        quality: PlexVideoQuality = .high,
        mediaIndex: Int = 0
    ) -> (url: URL, ext: String)? {
        guard let base = URL(string: connection.serverUrl) else { return nil }

        if let partKey = item.partKey, !partKey.isEmpty {
            let path = partKey.hasPrefix("/") ? partKey : "/" + partKey
            var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
            comps?.path = path
            comps?.queryItems = [
                URLQueryItem(name: "download", value: "1"),
                URLQueryItem(name: "X-Plex-Token", value: connection.token),
                URLQueryItem(name: "X-Plex-Client-Identifier", value: clientIdentifier)
            ]
            let ext = URL(string: partKey)?.pathExtension.lowercased() ?? "mp4"
            guard let url = comps?.url else { return nil }
            return (url, ext.isEmpty ? "mp4" : ext)
        }

        // Fallback: transcoded MP4
        var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
        comps?.path = "/video/:/transcode/universal/start.mp4"
        let session = "enveplex-dl-" + UUID().uuidString.lowercased()
        comps?.queryItems = [
            URLQueryItem(name: "path", value: "/library/metadata/\(item.ratingKey)"),
            URLQueryItem(name: "mediaIndex", value: String(mediaIndex)),
            URLQueryItem(name: "partIndex", value: "0"),
            URLQueryItem(name: "protocol", value: "http"),
            URLQueryItem(name: "fastSeek", value: "1"),
            URLQueryItem(name: "directPlay", value: "0"),
            URLQueryItem(name: "directStream", value: "0"),
            URLQueryItem(name: "directStreamAudio", value: "1"),
            URLQueryItem(name: "audioBoost", value: "100"),
            URLQueryItem(name: "location", value: "lan"),
            URLQueryItem(name: "offset", value: "0"),
            URLQueryItem(name: "maxVideoBitrate", value: String(quality.maxBitrateKbps)),
            URLQueryItem(name: "videoQuality", value: "100"),
            URLQueryItem(name: "videoResolution", value: quality.videoResolution),
            URLQueryItem(name: "session", value: session),
            URLQueryItem(name: "X-Plex-Session-Identifier", value: session),
            URLQueryItem(name: "X-Plex-Client-Identifier", value: clientIdentifier),
            URLQueryItem(name: "X-Plex-Product", value: product),
            URLQueryItem(name: "X-Plex-Version", value: appVersion),
            URLQueryItem(name: "X-Plex-Platform", value: "iOS"),
            URLQueryItem(name: "X-Plex-Platform-Version", value: platformVersion),
            URLQueryItem(name: "X-Plex-Device", value: deviceModel),
            URLQueryItem(name: "X-Plex-Device-Name", value: deviceName),
            URLQueryItem(name: "X-Plex-Token", value: connection.token)
        ]
        guard let url = comps?.url else { return nil }
        return (url, "mp4")
    }

    // MARK: - Transcode session keepalive

    func pingTranscodeSession(connection: ActiveConnection) async {
        guard let sessionID = transcodeSessions[connection.sourceKey],
              var comps = URLComponents(string: "\(connection.serverUrl)/video/:/transcode/universal/ping") else { return }
        comps.queryItems = [
            URLQueryItem(name: "session", value: sessionID),
            URLQueryItem(name: "X-Plex-Token", value: connection.token)
        ]
        guard let url = comps.url else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        applyHeaders(&req, token: connection.token)
        _ = try? await performData(req, connection: connection)
    }

    // MARK: - Session reporting (progress sync)

    func reportPlaybackStart(connection: ActiveConnection, ratingKey: String, offset: Int) async {
        await reportTimeline(connection: connection, ratingKey: ratingKey, state: "playing", offset: offset)
    }

    func reportPlaybackProgress(connection: ActiveConnection, ratingKey: String, offset: Int, duration: Int, paused: Bool = false) async {
        await reportTimeline(connection: connection, ratingKey: ratingKey, state: paused ? "paused" : "playing", offset: offset, duration: duration)
    }

    func reportPlaybackStop(connection: ActiveConnection, ratingKey: String, offset: Int, duration: Int) async {
        await reportTimeline(connection: connection, ratingKey: ratingKey, state: "stopped", offset: offset, duration: duration)
    }

    private func reportTimeline(
        connection: ActiveConnection,
        ratingKey: String,
        state: String,
        offset: Int,
        duration: Int? = nil
    ) async {
        guard var comps = URLComponents(string: "\(connection.serverUrl)/:/timeline") else { return }
        var items: [URLQueryItem] = [
            URLQueryItem(name: "ratingKey", value: ratingKey),
            URLQueryItem(name: "key", value: "/library/metadata/\(ratingKey)"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "time", value: String(offset)),
            URLQueryItem(name: "X-Plex-Token", value: connection.token)
        ]
        if let dur = duration {
            items.append(URLQueryItem(name: "duration", value: String(dur)))
        }
        comps.queryItems = items
        guard let url = comps.url else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        applyHeaders(&req, token: connection.token)
        _ = try? await performData(req, connection: connection)
    }

    // MARK: - Watch state

    func setWatched(connection: ActiveConnection, ratingKey: String) async {
        guard var comps = URLComponents(string: "\(connection.serverUrl)/:/scrobble") else { return }
        comps.queryItems = [
            URLQueryItem(name: "key", value: ratingKey),
            URLQueryItem(name: "identifier", value: "com.plexapp.plugins.library"),
            URLQueryItem(name: "X-Plex-Token", value: connection.token)
        ]
        guard let url = comps.url else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        applyHeaders(&req, token: connection.token)
        _ = try? await performData(req, connection: connection)
    }

    func setUnwatched(connection: ActiveConnection, ratingKey: String) async {
        guard var comps = URLComponents(string: "\(connection.serverUrl)/:/unscrobble") else { return }
        comps.queryItems = [
            URLQueryItem(name: "key", value: ratingKey),
            URLQueryItem(name: "identifier", value: "com.plexapp.plugins.library"),
            URLQueryItem(name: "X-Plex-Token", value: connection.token)
        ]
        guard let url = comps.url else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        applyHeaders(&req, token: connection.token)
        _ = try? await performData(req, connection: connection)
    }

    // MARK: - DTO → model conversions

    func hubItem(from dto: PlexMetadataDTO) -> PlexHubItem? {
        switch dto.type {
        case "movie":
            guard let item = movie(from: dto) else { return nil }
            return .movie(item)
        case "episode":
            guard let item = episode(from: dto) else { return nil }
            return .episode(item)
        case "show":
            guard let item = show(from: dto) else { return nil }
            return .show(item)
        case "season":
            // /library/recentlyAdded returns seasons for TV libraries. Promote to the
            // parent show so the hub renders a show card the user can drill into.
            guard let parentKey = dto.parentRatingKey,
                  let parentTitle = dto.parentTitle else { return nil }
            let show = PlexShow(
                id: parentKey,
                ratingKey: parentKey,
                title: parentTitle,
                year: dto.year,
                summary: nil,
                contentRating: dto.contentRating,
                audienceRating: nil,
                criticRating: nil,
                thumbPath: dto.parentThumb ?? dto.thumb,
                artPath: dto.art,
                childCount: nil,
                leafCount: dto.leafCount,
                viewedLeafCount: dto.viewedLeafCount,
                addedAt: dto.addedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) },
                genres: [],
                studio: dto.studio,
                librarySectionID: dto.librarySectionID.map(String.init)
            )
            return .show(show)
        default:
            return nil
        }
    }

    func collection(from dto: PlexMetadataDTO, sourceTitle: String?) -> MediaCollection? {
        guard let key = dto.ratingKey ?? dto.key, let title = dto.title else { return nil }
        return MediaCollection(
            id: key,
            title: title,
            summary: dto.summary,
            thumbPath: dto.thumb ?? dto.art,
            artPath: dto.art,
            childCount: dto.childCount ?? dto.leafCount,
            sourceTitle: sourceTitle
        )
    }

    func movie(from dto: PlexMetadataDTO) -> PlexMovie? {
        guard let key = dto.ratingKey, let title = dto.title else { return nil }
        return PlexMovie(
            id: key, ratingKey: key, title: title,
            year: dto.year, summary: dto.summary,
            contentRating: dto.contentRating, studio: dto.studio,
            audienceRating: dto.audienceRating, criticRating: dto.rating,
            durationMillis: dto.duration, viewOffsetMillis: dto.viewOffset,
            viewCount: dto.viewCount,
            thumbPath: dto.thumb, artPath: dto.art,
            partKey: dto.Media?.first?.Part?.first?.key,
            addedAt: dto.addedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            genres: dto.Genre?.compactMap { $0.tag } ?? [],
            directors: dto.Director?.compactMap { $0.tag } ?? [],
            writers: dto.Writer?.compactMap { $0.tag } ?? [],
            cast: [],
            originallyAvailableAt: dto.originallyAvailableAt,
            versions: [],
            librarySectionID: dto.librarySectionID.map(String.init),
            lastViewedAt: dto.lastViewedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        )
    }

    func show(from dto: PlexMetadataDTO) -> PlexShow? {
        guard let key = dto.ratingKey, let title = dto.title else { return nil }
        return PlexShow(
            id: key, ratingKey: key, title: title,
            year: dto.year, summary: dto.summary,
            contentRating: dto.contentRating,
            audienceRating: dto.audienceRating, criticRating: dto.rating,
            thumbPath: dto.thumb, artPath: dto.art,
            childCount: dto.childCount, leafCount: dto.leafCount,
            viewedLeafCount: dto.viewedLeafCount,
            addedAt: dto.addedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            genres: dto.Genre?.compactMap { $0.tag } ?? [],
            studio: dto.studio,
            librarySectionID: dto.librarySectionID.map(String.init),
            lastViewedAt: dto.lastViewedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        )
    }

    func season(from dto: PlexMetadataDTO) -> PlexSeason? {
        guard let key = dto.ratingKey, let title = dto.title else { return nil }
        return PlexSeason(
            id: key, ratingKey: key, title: title,
            index: dto.index, leafCount: dto.leafCount,
            viewedLeafCount: dto.viewedLeafCount,
            thumbPath: dto.thumb, artPath: dto.art,
            parentRatingKey: dto.parentRatingKey, parentTitle: dto.parentTitle
        )
    }

    func episode(from dto: PlexMetadataDTO) -> PlexEpisode? {
        guard let key = dto.ratingKey, let title = dto.title else { return nil }
        return PlexEpisode(
            id: key, ratingKey: key, title: title,
            summary: dto.summary, index: dto.index, parentIndex: dto.parentIndex,
            durationMillis: dto.duration, viewOffsetMillis: dto.viewOffset,
            viewCount: dto.viewCount,
            thumbPath: dto.thumb, artPath: dto.art,
            grandparentTitle: dto.grandparentTitle,
            grandparentRatingKey: dto.grandparentRatingKey,
            grandparentThumbPath: dto.grandparentThumb,
            parentTitle: dto.parentTitle,
            parentRatingKey: dto.parentRatingKey,
            librarySectionID: dto.librarySectionID.map(String.init),
            partKey: dto.Media?.first?.Part?.first?.key,
            addedAt: dto.addedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            versions: [],
            lastViewedAt: dto.lastViewedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        )
    }
}
