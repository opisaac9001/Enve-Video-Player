import Foundation
import UIKit

// Video MediaProvider for Jellyfin. Emby uses the same API and subclasses this
// only to vary the base-path normalization (see EmbyMediaProvider).
@MainActor
class JellyfinMediaProvider: MediaProvider {
    let connectionId: UUID
    private(set) var connection: ServerConnection
    private let session: URLSession
    private let decoder = JSONDecoder()

    private let clientName = "Enve Video Player"
    private let clientVersion = "1.0"
    private lazy var deviceId = PlexAuthStore.shared.loadClientIdentifier()
    private lazy var deviceName = UIDevice.current.name

    // Media info per item, captured by fetchFullMetadata so the playback
    // negotiation can decide direct-stream vs transcode and resolve the chosen
    // audio codec without another round trip.
    private struct MediaInfo {
        let source: JFMediaSource?
        let sources: [JFMediaSource]
        let audioTracks: [PlexVideoTrack]
    }
    private var mediaInfoCache: [String: MediaInfo] = [:]

    // The negotiated session per item — what session reporting attributes to.
    private struct PlaybackSession {
        let playSessionId: String?
        let playMethod: String
        let mediaSourceId: String?
        let audioStreamIndex: Int?
        let subtitleStreamIndex: Int?
    }
    private var playbackSessions: [String: PlaybackSession] = [:]
    private var playbackSourcesByItem: [String: PlaybackSource] = [:]

    // Codecs AVFoundation can't decode in a passthrough MKV — force a server-side
    // audio transcode rather than direct-stream a track that plays silent.
    private let undecodableAudio: Set<String> = ["truehd", "mlp", "dts", "dca"]

    init(connection: ServerConnection, session: URLSession? = nil) {
        self.connection = connection
        self.connectionId = connection.id
        self.session = session ?? URLSession.makeMediaSession(timeoutRequest: 20, timeoutResource: 20)
    }

    // Emby overrides this to insert the "/emby" prefix when absent.
    func normalizedBase() -> String {
        var s = connection.url.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasSuffix("/") { s.removeLast() }
        return s
    }

    private var token: String? {
        ConnectionStore.shared.token(for: connection)
    }

    private var authHeader: String {
        var fields = [("Client", clientName), ("Device", deviceName), ("DeviceId", deviceId), ("Version", clientVersion)]
        if let token { fields.append(("Token", token)) }
        return "MediaBrowser " + fields.map { key, value in
            let escaped = value.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\r", with: "")
                .replacingOccurrences(of: "\n", with: "")
            return "\(key)=\"\(escaped)\""
        }.joined(separator: ", ")
    }

    private var tokenQueryName: String { connection.type == .emby ? "api_key" : "ApiKey" }

    private func request(_ path: String, query: [URLQueryItem] = [], method: String = "GET") throws -> URLRequest {
        guard var comps = URLComponents(string: normalizedBase() + path) else { throw JellyfinError.invalidURL }
        if !query.isEmpty { comps.queryItems = query }
        guard let url = comps.url else { throw JellyfinError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(authHeader, forHTTPHeaderField: "Authorization")
        req.setValue(authHeader, forHTTPHeaderField: "X-Emby-Authorization")
        if let token { req.setValue(token, forHTTPHeaderField: "X-Emby-Token") }
        return req
    }

    private func send<T: Decodable>(_ req: URLRequest, _ type: T.Type) async throws -> T {
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw JellyfinError.httpError(-1) }
        guard (200...299).contains(http.statusCode) else {
            if http.statusCode == 401 { throw JellyfinError.unauthorized }
            throw JellyfinError.httpError(http.statusCode)
        }
        do { return try decoder.decode(T.self, from: data) }
        catch { throw JellyfinError.decodingError(error) }
    }

    @discardableResult
    private func fire(_ req: URLRequest) async -> Bool {
        guard let (_, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse else { return false }
        return (200...299).contains(http.statusCode)
    }

    private func userId() throws -> String {
        guard let id = connection.userId, !id.isEmpty else { throw JellyfinError.notAuthenticated }
        return id
    }

    // MARK: - Auth

    /// Authenticates and persists token (Keychain) + userId (connection).
    func authenticate(username: String, password: String) async throws {
        guard let url = URL(string: normalizedBase() + "/Users/AuthenticateByName") else {
            throw JellyfinError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(authHeader, forHTTPHeaderField: "Authorization")
        req.setValue(authHeader, forHTTPHeaderField: "X-Emby-Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "Username": username.trimmingCharacters(in: .whitespacesAndNewlines), "Pw": password
        ])

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw JellyfinError.httpError(-1) }
        guard http.statusCode == 200 else {
            if http.statusCode == 401 { throw JellyfinError.unauthorized }
            throw JellyfinError.httpError(http.statusCode)
        }
        let result: JFAuthResponse
        do { result = try decoder.decode(JFAuthResponse.self, from: data) }
        catch { throw JellyfinError.decodingError(error) }

        try Task.checkCancellation()
        KeychainHelper.shared.set(result.AccessToken, key: connection.tokenKey)
        connection.userId = result.User.Id
        connection.isConnected = true
        ConnectionStore.shared.update(connection)
    }

    /// Signs in with a personal access token (a user's own API key). Every
    /// browsing endpoint is user-scoped, so we resolve the owning user via
    /// `/Users/Me`. A server-wide API key (no user) is rejected with guidance.
    func authenticate(accessToken: String) async throws {
        let trimmed = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        KeychainHelper.shared.set(trimmed, key: connection.tokenKey)
        struct MeResponse: Decodable { let Id: String }
        let me: MeResponse
        do {
            me = try await send(try request("/Users/Me"), MeResponse.self)
            try Task.checkCancellation()
        } catch {
            _ = try? KeychainHelper.shared.remove(connection.tokenKey)
            if case JellyfinError.httpError(400) = error { throw JellyfinError.tokenNotUserScoped }
            throw error
        }
        connection.userId = me.Id
        connection.isConnected = true
        ConnectionStore.shared.update(connection)
    }

    /// Lists the server's users. An Emby admin API key is server-wide with no
    /// user context, so API-key connect uses this to pick a profile to play as;
    /// it doubles as a validity check for the URL + key. Send the key first via
    /// `stageAPIKey(_:)` so `X-Emby-Token` carries it on this request.
    func fetchUsers() async throws -> [JFUserSummary] {
        try await send(try request("/Users"), [JFUserSummary].self)
    }

    /// Writes the API key to the Keychain so subsequent requests authenticate.
    /// Call before `fetchUsers()`; finalize with `authenticate(apiKey:userId:)`.
    func stageAPIKey(_ apiKey: String) {
        KeychainHelper.shared.set(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), key: connection.tokenKey)
    }

    /// Finalizes an Emby API-key connection: the key is already staged, so this
    /// just binds the chosen user and marks the connection connected.
    func authenticate(apiKey: String, userId: String) {
        stageAPIKey(apiKey)
        connection.userId = userId
        connection.isConnected = true
        ConnectionStore.shared.update(connection)
    }

    func validate() async throws {
        // If we don't yet have a userId, the connect screen calls authenticate()
        // directly; validate() is the post-auth reachability probe.
        _ = try await fetchLibraries()
    }

    func isQuickConnectEnabled() async throws -> Bool {
        try await send(try request("/QuickConnect/Enabled"), Bool.self)
    }

    /// Returns (code, secret) for the user to enter on a signed-in device.
    func startQuickConnect() async throws -> (code: String, secret: String) {
        guard let url = URL(string: normalizedBase() + "/QuickConnect/Initiate") else {
            throw JellyfinError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(authHeader, forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw JellyfinError.httpError((response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        struct QCInitResponse: Decodable { let Code: String; let Secret: String }
        let result = try decoder.decode(QCInitResponse.self, from: data)
        return (result.Code, result.Secret)
    }

    /// Polls until the user approves Quick Connect, then authenticates the connection.
    func pollQuickConnect(secret: String) async throws {
        // Poll every 2 seconds for up to 5 minutes.
        for _ in 0..<150 {
            try Task.checkCancellation()
            struct QCConnectResponse: Decodable { let Authenticated: Bool }
            let result = try await send(
                try request("/QuickConnect/Connect", query: [.init(name: "Secret", value: secret)]),
                QCConnectResponse.self
            )
            if result.Authenticated {
                try Task.checkCancellation()
                try await authenticateWithQuickConnectSecret(secret)
                return
            }
            try await Task.sleep(nanoseconds: 2_000_000_000)
        }
        throw JellyfinError.httpError(408) // timeout
    }

    private func authenticateWithQuickConnectSecret(_ secret: String) async throws {
        guard let url = URL(string: normalizedBase() + "/Users/AuthenticateWithQuickConnect") else {
            throw JellyfinError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(authHeader, forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["Secret": secret])
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw JellyfinError.unauthorized
        }
        let result = try decoder.decode(JFAuthResponse.self, from: data)
        try Task.checkCancellation()
        KeychainHelper.shared.set(result.AccessToken, key: connection.tokenKey)
        connection.userId = result.User.Id
        connection.isConnected = true
        ConnectionStore.shared.update(connection)
    }

    // MARK: - Browsing

    func fetchLibraries() async throws -> [PlexLibrary] {
        let req = try request("/Users/\(try userId())/Views")
        let resp = try await send(req, JFItemsResponse.self)
        return (resp.Items ?? []).compactMap { item -> PlexLibrary? in
            let kind: PlexLibraryKind
            switch item.CollectionType {
            case "movies", "musicvideos", "homevideos": kind = .movie
            case "tvshows": kind = .show
            case "music": kind = .music
            case "photos": kind = .photo
            default: kind = .movie  // books, boxsets, etc. — show them; browse will be empty
            }
            return PlexLibrary(
                id: item.Id,
                title: item.Name ?? "Library",
                kind: kind,
                updatedAt: nil,
                artPath: nil,
                thumbPath: nil,
                itemCount: nil
            )
        }
    }

    func fetchOnDeck(limit: Int) async throws -> [PlexHubItem] {
        let q: [URLQueryItem] = [
            .init(name: "Limit", value: String(limit)),
            .init(name: "Recursive", value: "true"),
            .init(name: "MediaTypes", value: "Video"),
            .init(name: "Fields", value: "Overview,Genres,UserData,PrimaryImageAspectRatio")
        ]
        let req = try request("/Users/\(try userId())/Items/Resume", query: q)
        let resp = try await send(req, JFItemsResponse.self)
        return (resp.Items ?? []).compactMap(hubItem(from:))
    }

    func fetchRecentlyAdded(limit: Int) async throws -> [PlexHubItem] {
        let q: [URLQueryItem] = [
            .init(name: "Limit", value: String(limit)),
            .init(name: "Fields", value: "Overview,Genres,UserData")
        ]
        let req = try request("/Users/\(try userId())/Items/Latest", query: q)
        let items = try await send(req, [JFItem].self)
        return items.compactMap(hubItem(from:))
    }

    func fetchItems(
        library: PlexLibrary,
        sort: PlexLibrarySort,
        direction: PlexSortDirection,
        genreKey: String?,
        offset: Int,
        limit: Int
    ) async throws -> [PlexHubItem] {
        var q: [URLQueryItem] = [
            .init(name: "ParentId", value: library.id),
            .init(name: "IncludeItemTypes", value: library.kind == .show ? "Series" : "Movie"),
            .init(name: "Recursive", value: "true"),
            .init(name: "StartIndex", value: String(offset)),
            .init(name: "Limit", value: String(limit)),
            .init(name: "SortBy", value: jfSortKey(sort)),
            .init(name: "SortOrder", value: direction == .ascending ? "Ascending" : "Descending"),
            .init(name: "Fields", value: "Overview,Genres,UserData,DateCreated")
        ]
        if let genreKey { q.append(.init(name: "Genres", value: genreKey)) }
        let req = try request("/Users/\(try userId())/Items", query: q)
        let resp = try await send(req, JFItemsResponse.self)
        return (resp.Items ?? []).compactMap(hubItem(from:))
    }

    // MARK: - Server-side scan

    var supportsServerScan: Bool { true }

    func refreshLibrary(libraryID: String) async throws {
        let req = try request(
            "/Items/\(libraryID)/Refresh",
            query: [
                .init(name: "Recursive", value: "true"),
                .init(name: "MetadataRefreshMode", value: "Default"),
                .init(name: "ImageRefreshMode", value: "Default")
            ],
            method: "POST"
        )
        try await fireRefresh(req)
    }

    func refreshAllLibraries() async throws {
        try await fireRefresh(try request("/Library/Refresh", method: "POST"))
    }

    private func fireRefresh(_ req: URLRequest) async throws {
        let (_, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw JellyfinError.httpError(-1) }
        guard (200...299).contains(http.statusCode) else {
            // Library scan is admin-scoped; a normal user account gets 401/403.
            if http.statusCode == 401 || http.statusCode == 403 { throw JellyfinError.unauthorized }
            throw JellyfinError.httpError(http.statusCode)
        }
    }

    func fetchGenres(library: PlexLibrary) async throws -> [PlexGenre] {
        let q: [URLQueryItem] = [
            .init(name: "ParentId", value: library.id),
            .init(name: "SortBy", value: "SortName")
        ]
        let req = try request("/Genres", query: q)
        let resp = try await send(req, JFItemsResponse.self)
        return (resp.Items ?? []).compactMap { item in
            guard let name = item.Name else { return nil }
            return PlexGenre(key: name, title: name)
        }
    }

    // MARK: - Collections

    func fetchCollections(limit: Int) async throws -> [MediaCollection] {
        let q: [URLQueryItem] = [
            .init(name: "IncludeItemTypes", value: "BoxSet"),
            .init(name: "Recursive", value: "true"),
            .init(name: "StartIndex", value: "0"),
            .init(name: "Limit", value: String(limit)),
            .init(name: "SortBy", value: "SortName"),
            .init(name: "SortOrder", value: "Ascending"),
            .init(name: "Fields", value: "Overview,UserData,ChildCount")
        ]
        let req = try request("/Users/\(try userId())/Items", query: q)
        let resp = try await send(req, JFItemsResponse.self)
        return (resp.Items ?? []).map(collection(from:))
    }

    func fetchCollectionItems(collectionId: String, offset: Int, limit: Int) async throws -> [PlexHubItem] {
        let q: [URLQueryItem] = [
            .init(name: "ParentId", value: collectionId),
            .init(name: "IncludeItemTypes", value: "Movie,Series,Episode"),
            .init(name: "Recursive", value: "true"),
            .init(name: "StartIndex", value: String(offset)),
            .init(name: "Limit", value: String(limit)),
            .init(name: "SortBy", value: "SortName"),
            .init(name: "SortOrder", value: "Ascending"),
            .init(name: "Fields", value: "Overview,Genres,UserData,DateCreated,MediaSources")
        ]
        let req = try request("/Users/\(try userId())/Items", query: q)
        let resp = try await send(req, JFItemsResponse.self)
        return (resp.Items ?? []).compactMap(hubItem(from:))
    }

    func fetchSeasons(show: PlexShow) async throws -> [PlexSeason] {
        let q: [URLQueryItem] = [
            .init(name: "userId", value: try userId()),
            .init(name: "Fields", value: "UserData")
        ]
        let req = try request("/Shows/\(show.ratingKey)/Seasons", query: q)
        let resp = try await send(req, JFItemsResponse.self)
        return (resp.Items ?? []).map { item in
            let leaf = item.ChildCount ?? item.RecursiveItemCount
            return PlexSeason(
                id: item.Id,
                ratingKey: item.Id,
                title: item.Name ?? "Season \(item.IndexNumber ?? 0)",
                index: item.IndexNumber,
                leafCount: leaf,
                viewedLeafCount: viewedLeafCount(item, leafCount: leaf),
                thumbPath: imageTag(item, "Primary"),
                artPath: nil,
                parentRatingKey: show.ratingKey,
                parentTitle: show.title
            )
        }
    }

    func fetchEpisodes(season: PlexSeason) async throws -> [PlexEpisode] {
        let q: [URLQueryItem] = [
            .init(name: "userId", value: try userId()),
            .init(name: "SeasonId", value: season.ratingKey),
            .init(name: "Fields", value: "Overview,UserData")
        ]
        let seriesId = season.parentRatingKey ?? season.ratingKey
        let req = try request("/Shows/\(seriesId)/Episodes", query: q)
        let resp = try await send(req, JFItemsResponse.self)
        return (resp.Items ?? []).map { item in episode(from: item) }
    }

    func fetchFullMetadata(ratingKey: String, includeNextEpisode: Bool) async throws -> PlexFullMetadata {
        async let segmentMarkers = fetchMediaSegmentMarkers(ratingKey: ratingKey)
        let q: [URLQueryItem] = [
            .init(name: "Fields", value: "Overview,Genres,People,MediaSources,MediaStreams,Studios,Trickplay,Chapters")
        ]
        let req = try request("/Users/\(try userId())/Items/\(ratingKey)", query: q)
        let item = try await send(req, JFItem.self)

        let source = item.MediaSources?.first
        let streams = source?.MediaStreams ?? item.MediaStreams ?? []
        let defaultAudioIndex = source?.DefaultAudioStreamIndex
        let defaultSubtitleIndex = source?.DefaultSubtitleStreamIndex
        let audio = streams.enumerated().compactMap { idx, s -> PlexVideoTrack? in
            guard s.streamType == "Audio" else { return nil }
            let id = s.Index ?? idx
            let isSelected = defaultAudioIndex.map { $0 == id } ?? (s.IsDefault ?? false)
            return PlexVideoTrack(
                id: id, kind: .audio,
                isDefault: s.IsDefault ?? isSelected, isSelected: isSelected,
                language: s.Language, languageCode: s.Language,
                displayTitle: s.DisplayTitle ?? s.Language ?? "Audio",
                codec: s.Codec, isForced: false
            )
        }
        let subs = streams.enumerated().compactMap { idx, s -> PlexVideoTrack? in
            guard s.streamType == "Subtitle" else { return nil }
            let id = s.Index ?? idx
            let isSelected: Bool
            switch defaultSubtitleIndex {
            case -1: isSelected = false
            case .some(let d): isSelected = d == id
            case .none: isSelected = s.IsDefault ?? false
            }
            return PlexVideoTrack(
                id: id, kind: .subtitle,
                isDefault: s.IsDefault ?? isSelected, isSelected: isSelected,
                language: s.Language, languageCode: s.Language,
                displayTitle: s.DisplayTitle ?? s.Language ?? "Subtitle",
                codec: s.Codec, isForced: s.IsForced ?? false
            )
        }
        mediaInfoCache[ratingKey] = MediaInfo(source: source, sources: item.MediaSources ?? [], audioTracks: audio)
        let cast = (item.People ?? []).filter { $0.personType == "Actor" }.compactMap { p -> PlexCastMember? in
            guard let name = p.Name else { return nil }
            return PlexCastMember(id: abs((p.Id ?? name).hashValue), name: name, role: p.Role, thumbPath: nil)
        }
        let durMs = Int((item.RunTimeTicks ?? 0) / 10_000)

        var nextEpisode: PlexEpisode?
        var previousEpisode: PlexEpisode?
        if includeNextEpisode, let seriesId = item.SeriesId {
            (previousEpisode, nextEpisode) = await fetchAdjacentEpisodes(seriesId: seriesId, around: item.Id)
        }
        return PlexFullMetadata(
            ratingKey: item.Id,
            mediaPartID: nil,
            audioTracks: audio,
            subtitleTracks: subs,
            markers: await segmentMarkers,
            chapters: chapters(from: item.Chapters, durationMillis: durMs),
            viewCount: item.UserData?.PlayCount ?? 0,
            viewOffsetMillis: Int((item.UserData?.PlaybackPositionTicks ?? 0) / 10_000),
            durationMillis: durMs,
            nextEpisode: nextEpisode,
            genres: item.Genres ?? [],
            directors: (item.People ?? []).filter { $0.personType == "Director" }.compactMap { $0.Name },
            writers: (item.People ?? []).filter { $0.personType == "Writer" }.compactMap { $0.Name },
            cast: cast,
            studio: item.Studios?.first?.Name,
            contentRating: item.OfficialRating,
            audienceRating: item.CommunityRating,
            criticRating: nil,
            versions: mediaVersions(item.MediaSources ?? []),
            bifPartID: nil,
            trickplay: trickplayInfo(item: item, sourceID: source?.Id),
            previousEpisode: previousEpisode
        )
    }

    // MediaSegments (Jellyfin 10.9+) carry intro/outro ranges; Emby has no such
    // endpoint, so the request just fails and playback gets no skip buttons.
    private func fetchMediaSegmentMarkers(ratingKey: String) async -> [PlexMarker] {
        guard let req = try? request("/MediaSegments/\(ratingKey)"),
              let items = try? await send(req, JFMediaSegmentsResponse.self).Items else { return [] }
        return items.compactMap { segment in
            guard let startTicks = segment.StartTicks, let endTicks = segment.EndTicks else { return nil }
            let start = Int(startTicks / 10_000)
            let end = Int(endTicks / 10_000)
            switch segment.segmentType?.lowercased() {
            case "intro": return PlexMarker(kind: .intro, startMillis: start, endMillis: end)
            case "outro", "credits": return PlexMarker(kind: .credits, startMillis: start, endMillis: end)
            default: return nil
            }
        }
    }

    private func chapters(from raw: [JFChapter]?, durationMillis: Int) -> [PlexChapter] {
        let starts = (raw ?? []).enumerated().compactMap { index, chapter -> (index: Int, title: String, startMillis: Int)? in
            guard let ticks = chapter.StartPositionTicks else { return nil }
            let title = chapter.Name.flatMap { $0.isEmpty ? nil : $0 } ?? "Chapter \(index + 1)"
            return (index, title, Int(ticks / 10_000))
        }
        guard !starts.isEmpty else { return [] }
        return starts.enumerated().map { idx, entry in
            let end = idx + 1 < starts.count ? starts[idx + 1].startMillis : durationMillis
            return PlexChapter(
                id: entry.index,
                index: entry.index,
                title: entry.title,
                startMillis: entry.startMillis,
                endMillis: max(end, entry.startMillis),
                thumbPath: nil
            )
        }
    }

    private func mediaVersions(_ sources: [JFMediaSource]) -> [PlexMediaVersion] {
        sources.enumerated().compactMap { index, source in
            guard let id = source.Id else { return nil }
            let streams = source.MediaStreams ?? []
            let height = streams.first { $0.streamType == "Video" }?.Height
            return PlexMediaVersion(
                mediaIndex: index,
                id: abs(id.hashValue),
                videoResolution: height.map { $0 >= 2160 ? "4k" : String($0) },
                bitrateKbps: source.Bitrate.map { $0 / 1000 },
                container: source.Container,
                videoCodec: streams.first { $0.streamType == "Video" }?.Codec,
                audioCodec: streams.first { $0.streamType == "Audio" }?.Codec,
                partSizeBytes: nil,
                durationMillis: nil
            )
        }
    }

    private func viewedLeafCount(_ item: JFItem, leafCount: Int?) -> Int? {
        guard let leafCount else { return nil }
        if item.UserData?.Played == true { return leafCount }
        if let unplayed = item.UserData?.UnplayedItemCount { return max(0, leafCount - unplayed) }
        return nil
    }

    private func trickplayInfo(item: JFItem, sourceID: String?) -> PlexTrickplayInfo? {
        guard let bySource = item.Trickplay?.bySource, !bySource.isEmpty else { return nil }
        let resolutions = sourceID.flatMap { bySource[$0] } ?? bySource.values.first ?? [:]
        let entries = resolutions.compactMap { key, info -> PlexTrickplayInfo? in
            let width = Int(key) ?? info.Width ?? 0
            guard width > 0,
                  let height = info.Height, height > 0,
                  let tileWidth = info.TileWidth, tileWidth > 0,
                  let tileHeight = info.TileHeight, tileHeight > 0,
                  let count = info.ThumbnailCount, count > 0,
                  let interval = info.Interval, interval > 0 else { return nil }
            return PlexTrickplayInfo(
                sheetURLPattern: trickplaySheetPattern(itemID: item.Id, width: width, mediaSourceID: sourceID),
                width: width,
                height: height,
                tileWidth: tileWidth,
                tileHeight: tileHeight,
                thumbnailCount: count,
                intervalMillis: interval
            )
        }
        // Smallest resolution at or above 160px keeps sheets light; otherwise take
        // the largest the server generated.
        return entries.filter { $0.width >= 160 }.min { $0.width < $1.width }
            ?? entries.max { $0.width < $1.width }
    }

    private func trickplaySheetPattern(itemID: String, width: Int, mediaSourceID: String?) -> String {
        var query = [URLQueryItem(name: "DeviceId", value: deviceId)]
        if let token { query.insert(URLQueryItem(name: tokenQueryName, value: token), at: 0) }
        if let mediaSourceID { query.append(URLQueryItem(name: "MediaSourceId", value: mediaSourceID)) }
        var comps = URLComponents()
        comps.queryItems = query
        let encodedItem = itemID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? itemID
        return "\(normalizedBase())/Videos/\(encodedItem)/Trickplay/\(width)/{index}.jpg?\(comps.percentEncodedQuery ?? "")"
    }

    // /Shows/{id}/Episodes without a SeasonId returns every episode in series
    // order; the adjacent entries are "previous" and "up next".
    private func fetchAdjacentEpisodes(seriesId: String, around itemId: String) async -> (previous: PlexEpisode?, next: PlexEpisode?) {
        guard let uid = try? userId(),
              let req = try? request("/Shows/\(seriesId)/Episodes", query: [
                  .init(name: "userId", value: uid),
                  .init(name: "Fields", value: "Overview,UserData")
              ]),
              let items = try? await send(req, JFItemsResponse.self).Items,
              let idx = items.firstIndex(where: { $0.Id == itemId })
        else { return (nil, nil) }
        return (
            idx > 0 ? episode(from: items[idx - 1]) : nil,
            idx + 1 < items.count ? episode(from: items[idx + 1]) : nil
        )
    }

    func search(query: String, limit: Int) async throws -> [PlexHubItem] {
        let q: [URLQueryItem] = [
            .init(name: "searchTerm", value: query),
            .init(name: "IncludeItemTypes", value: "Movie,Series,Episode"),
            .init(name: "Recursive", value: "true"),
            .init(name: "Limit", value: String(limit)),
            .init(name: "Fields", value: "Overview,Genres,UserData")
        ]
        let req = try request("/Users/\(try userId())/Items", query: q)
        let resp = try await send(req, JFItemsResponse.self)
        return (resp.Items ?? []).compactMap(hubItem(from:))
    }

    // Jellyfin/Emby "More Like This" — the /Items/{id}/Similar endpoint.
    func fetchRelated(ratingKey: String, limit: Int) async throws -> [PlexHubItem] {
        let q: [URLQueryItem] = [
            .init(name: "userId", value: try userId()),
            .init(name: "Limit", value: String(limit)),
            .init(name: "Fields", value: "Overview,Genres,UserData")
        ]
        let req = try request("/Items/\(ratingKey)/Similar", query: q)
        let resp = try await send(req, JFItemsResponse.self)
        return (resp.Items ?? []).compactMap(hubItem(from:))
    }

    // MARK: - Images

    func imageURL(path: String, width: Int, height: Int) -> URL? {
        // For Jellyfin, `path` carries "<itemId>|<imageType>".
        let parts = path.split(separator: "|", maxSplits: 1).map(String.init)
        guard let itemId = parts.first else { return nil }
        let imageType = parts.count > 1 ? parts[1] : "Primary"
        var comps = URLComponents(string: normalizedBase() + "/Items/\(itemId)/Images/\(imageType)")
        var items: [URLQueryItem] = [
            .init(name: "fillWidth", value: String(width)),
            .init(name: "fillHeight", value: String(height)),
            .init(name: "quality", value: "90")
        ]
        if let token { items.append(.init(name: tokenQueryName, value: token)) }
        comps?.queryItems = items
        return comps?.url
    }

    // MARK: - Playback

    /// Synchronous accessor read by the player. The negotiated source is produced
    /// by `preparePlaybackSource` (called first by the VM); this returns that
    /// cached result, falling back to a plain static stream so the player is never
    /// left without a URL if negotiation was skipped.
    func playbackSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int,
        audioStreamID: Int?,
        subtitleStreamID: Int?,
        offsetMillis: Int?
    ) -> PlaybackSource? {
        if let cached = playbackSourcesByItem[item.ratingKey] { return cached }
        return staticStreamSource(ratingKey: item.ratingKey, source: mediaInfoCache[item.ratingKey]?.source)
    }

    /// Negotiates DirectStream vs HLS transcode via /Items/{id}/PlaybackInfo with a
    /// DeviceProfile, honoring the quality cap and the audio/subtitle selection, and
    /// records the resulting PlaySessionId/PlayMethod/MediaSourceId for reporting.
    func preparePlaybackSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int,
        audioStreamID: Int?,
        subtitleStreamID: Int?,
        offsetMillis: Int?
    ) async -> PlaybackSource? {
        let ratingKey = item.ratingKey
        let info = mediaInfoCache[ratingKey]
        let requestedMediaID = mediaVersionID(sources: info?.sources, mediaIndex: mediaIndex)
        let selectedSource = requestedMediaID
            .flatMap { id in info?.sources.first { $0.Id?.caseInsensitiveCompare(id) == .orderedSame } }
            ?? info?.source
        let chosenAudio = info?.audioTracks.first { $0.id == audioStreamID }
            ?? info?.audioTracks.first { $0.isSelected }
            ?? info?.audioTracks.first
        let subtitleIndex = subtitleStreamID.flatMap { $0 == PlexVideoTrack.subtitlesOffID ? nil : $0 }

        // `.auto` is uncapped (direct-stream); any explicit quality caps bitrate and
        // must transcode so the server enforces it. Undecodable audio forces a
        // transcode too, but only of the audio.
        let forceVideoTranscode = quality != .auto
        let forceAudioTranscode = chosenAudio?.codec.map { undecodableAudio.contains($0.lowercased()) } ?? false
        let maxStreamingBitrate = forceVideoTranscode ? quality.maxBitrateKbps * 1000 : nil

        let negotiated = await getPlaybackInfo(
            ratingKey: ratingKey,
            maxStreamingBitrate: maxStreamingBitrate,
            mediaSourceId: selectedSource?.Id,
            startTimeTicks: (offsetMillis.map { $0 > 0 } == true && (forceVideoTranscode || forceAudioTranscode))
                ? Int64(offsetMillis ?? 0) * 10_000 : nil,
            audioStreamIndex: chosenAudio?.id,
            subtitleStreamIndex: subtitleIndex,
            forceVideoTranscode: forceVideoTranscode,
            forceAudioTranscode: forceAudioTranscode,
            subtitleOffsetMillis: 0
        )

        let shouldTranscode = forceVideoTranscode || forceAudioTranscode
        if let negotiated,
           let picked = pickSource(negotiated.MediaSources, requestedId: selectedSource?.Id) {
            let transcodeUrl = picked.TranscodingUrl?.nonEmpty
            let directUrl = picked.DirectStreamUrl?.nonEmpty
            let choice: (path: String, method: String)? = {
                switch (shouldTranscode, transcodeUrl, directUrl) {
                case (true, let t?, _):  return (t, "Transcode")
                case (false, _, let d?): return (d, "DirectStream")
                case (_, let t?, _):     return (t, "Transcode")
                case (_, _, let d?):     return (d, "DirectStream")
                default:                 return nil
                }
            }()
            if let choice, let url = absoluteURL(choice.path).map(withApiKey) {
                let sessionId = url.queryValue("PlaySessionId") ?? negotiated.PlaySessionId
                playbackSessions[ratingKey] = PlaybackSession(
                    playSessionId: sessionId,
                    playMethod: choice.method,
                    mediaSourceId: picked.Id ?? selectedSource?.Id,
                    audioStreamIndex: chosenAudio?.id,
                    subtitleStreamIndex: subtitleIndex
                )
                let isHLS = choice.method == "Transcode" || url.pathExtension.lowercased() == "m3u8"
                let source = PlaybackSource(
                    url: url,
                    headers: picked.RequiredHttpHeaders ?? [:],
                    container: isHLS ? "m3u8" : picked.Container,
                    isHLS: isHLS
                )
                playbackSourcesByItem[ratingKey] = source
                return source
            }
        }

        // Negotiation unavailable (older server / non-2xx): fall back to a manual
        // stream — an explicit HLS transcode when a cap forces it, else static.
        if shouldTranscode,
           let source = manualTranscodeSource(
               ratingKey: ratingKey, quality: quality, source: selectedSource,
               audio: chosenAudio, subtitleIndex: subtitleIndex,
               offsetMillis: offsetMillis ?? 0,
               forceVideoTranscode: forceVideoTranscode, forceAudioTranscode: forceAudioTranscode
           ) {
            playbackSessions[ratingKey] = PlaybackSession(
                playSessionId: nil, playMethod: "Transcode",
                mediaSourceId: selectedSource?.Id, audioStreamIndex: chosenAudio?.id,
                subtitleStreamIndex: subtitleIndex
            )
            playbackSourcesByItem[ratingKey] = source
            return source
        }

        let fallback = staticStreamSource(ratingKey: ratingKey, source: selectedSource)
        if let fallback {
            playbackSessions[ratingKey] = PlaybackSession(
                playSessionId: nil, playMethod: "DirectPlay",
                mediaSourceId: selectedSource?.Id, audioStreamIndex: chosenAudio?.id,
                subtitleStreamIndex: subtitleIndex
            )
            playbackSourcesByItem[ratingKey] = fallback
        }
        return fallback
    }

    private func getPlaybackInfo(
        ratingKey: String,
        maxStreamingBitrate: Int?,
        mediaSourceId: String?,
        startTimeTicks: Int64?,
        audioStreamIndex: Int?,
        subtitleStreamIndex: Int?,
        forceVideoTranscode: Bool,
        forceAudioTranscode: Bool,
        subtitleOffsetMillis: Int
    ) async -> JFPlaybackInfoResponse? {
        guard let uid = try? userId() else { return nil }
        var body: [String: Any] = [
            "UserId": uid,
            "EnableDirectPlay": !forceVideoTranscode,
            "EnableDirectStream": !forceVideoTranscode,
            "EnableTranscoding": true,
            "AllowVideoStreamCopy": !forceVideoTranscode,
            "AllowAudioStreamCopy": !forceAudioTranscode,
            "DeviceProfile": deviceProfile(maxStreamingBitrate: maxStreamingBitrate)
        ]
        if let maxStreamingBitrate { body["MaxStreamingBitrate"] = maxStreamingBitrate }
        if let mediaSourceId { body["MediaSourceId"] = mediaSourceId }
        if let startTimeTicks { body["StartTimeTicks"] = startTimeTicks }
        if let audioStreamIndex { body["AudioStreamIndex"] = audioStreamIndex }
        if let subtitleStreamIndex { body["SubtitleStreamIndex"] = subtitleStreamIndex }
        if subtitleOffsetMillis != 0 { body["SubtitleOffset"] = subtitleOffsetMillis }

        var query: [URLQueryItem] = [
            .init(name: "UserId", value: uid),
            .init(name: "EnableDirectPlay", value: String(!forceVideoTranscode)),
            .init(name: "EnableDirectStream", value: String(!forceVideoTranscode)),
            .init(name: "EnableTranscoding", value: "true"),
            .init(name: "AllowVideoStreamCopy", value: String(!forceVideoTranscode)),
            .init(name: "AllowAudioStreamCopy", value: String(!forceAudioTranscode))
        ]
        if let maxStreamingBitrate { query.append(.init(name: "MaxStreamingBitrate", value: String(maxStreamingBitrate))) }
        if let mediaSourceId { query.append(.init(name: "MediaSourceId", value: mediaSourceId)) }
        if let startTimeTicks { query.append(.init(name: "StartTimeTicks", value: String(startTimeTicks))) }
        if let audioStreamIndex { query.append(.init(name: "AudioStreamIndex", value: String(audioStreamIndex))) }
        if let subtitleStreamIndex { query.append(.init(name: "SubtitleStreamIndex", value: String(subtitleStreamIndex))) }
        if subtitleOffsetMillis != 0 { query.append(.init(name: "SubtitleOffset", value: String(subtitleOffsetMillis))) }

        guard var req = try? request("/Items/\(ratingKey)/PlaybackInfo", query: query, method: "POST") else { return nil }
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return try? await send(req, JFPlaybackInfoResponse.self)
    }

    private func deviceProfile(maxStreamingBitrate: Int?) -> [String: Any] {
        var profile: [String: Any] = [
            "Name": clientName,
            "CodecProfiles": [],
            "TranscodingProfiles": [[
                "Type": "Video",
                "Container": "ts",
                "Protocol": "hls",
                "VideoCodec": "hevc,h264",
                "AudioCodec": "aac,ac3,eac3"
            ]],
            "DirectPlayProfiles": [[
                "Type": "Video",
                "Container": "mp4,mkv,m4v,webm,mov,ts",
                "VideoCodec": "hevc,h264,h265,vp8,vp9,av1,mpeg4,mpeg2video",
                "AudioCodec": "aac,mp3,ac3,eac3,flac,opus,vorbis"
            ]],
            "SubtitleProfiles": [
                ["Format": "srt", "Method": "External"],
                ["Format": "ass", "Method": "External"],
                ["Format": "ssa", "Method": "External"],
                ["Format": "vtt", "Method": "External"],
                ["Format": "pgssub", "Method": "Encode"],
                ["Format": "dvdsub", "Method": "Encode"]
            ]
        ]
        if let maxStreamingBitrate { profile["MaxStreamingBitrate"] = maxStreamingBitrate }
        return profile
    }

    private func pickSource(_ sources: [JFMediaSource]?, requestedId: String?) -> JFMediaSource? {
        guard let sources, !sources.isEmpty else { return nil }
        if let requestedId, !requestedId.isEmpty,
           let match = sources.first(where: { $0.Id?.caseInsensitiveCompare(requestedId) == .orderedSame }) {
            return match
        }
        return sources.first
    }

    // iOS surfaces media versions as an index; map it back to a Jellyfin source Id.
    private func mediaVersionID(sources: [JFMediaSource]?, mediaIndex: Int) -> String? {
        guard let sources, mediaIndex > 0, sources.indices.contains(mediaIndex) else { return nil }
        return sources[mediaIndex].Id
    }

    private func staticStreamSource(ratingKey: String, source: JFMediaSource?) -> PlaybackSource? {
        guard let token else { return nil }
        var comps = URLComponents(string: normalizedBase() + "/Videos/\(ratingKey)/stream")
        var items: [URLQueryItem] = [
            .init(name: "static", value: "true"),
            .init(name: tokenQueryName, value: token),
            .init(name: "DeviceId", value: deviceId)
        ]
        if let container = source?.Container { items.append(.init(name: "Container", value: container)) }
        if let sourceId = source?.Id { items.append(.init(name: "MediaSourceId", value: sourceId)) }
        comps?.queryItems = items
        guard let url = comps?.url else { return nil }
        return PlaybackSource(url: url, container: source?.Container, isHLS: false)
    }

    private func manualTranscodeSource(
        ratingKey: String,
        quality: PlexVideoQuality,
        source: JFMediaSource?,
        audio: PlexVideoTrack?,
        subtitleIndex: Int?,
        offsetMillis: Int,
        forceVideoTranscode: Bool,
        forceAudioTranscode: Bool
    ) -> PlaybackSource? {
        guard let token else { return nil }
        var comps = URLComponents(string: normalizedBase() + "/Videos/\(ratingKey)/main.m3u8")
        var items: [URLQueryItem] = [
            .init(name: tokenQueryName, value: token),
            .init(name: "DeviceId", value: deviceId),
            .init(name: "VideoCodec", value: "hevc,h264,av1,vp9"),
            .init(name: "AudioCodec", value: "aac"),
            .init(name: "AllowVideoStreamCopy", value: forceVideoTranscode ? "false" : "true"),
            .init(name: "AllowAudioStreamCopy", value: forceAudioTranscode ? "false" : "true"),
            .init(name: "TranscodingMaxAudioChannels", value: "6"),
            .init(name: "SegmentContainer", value: "ts"),
            .init(name: "MinSegments", value: "1"),
            .init(name: "BreakOnNonKeyFrames", value: "true"),
            .init(name: "StartTimeTicks", value: String(Int64(max(0, offsetMillis)) * 10_000))
        ]
        if let sourceId = source?.Id { items.append(.init(name: "MediaSourceId", value: sourceId)) }
        var reasons: [String] = []
        if forceVideoTranscode { reasons.append("ContainerBitrateExceedsLimit") }
        if forceAudioTranscode { reasons.append("AudioCodecNotSupported") }
        if !reasons.isEmpty { items.append(.init(name: "TranscodeReasons", value: reasons.joined(separator: ","))) }
        if forceVideoTranscode {
            let bitrate = String(quality.maxBitrateKbps * 1000)
            items.append(.init(name: "MaxStreamingBitrate", value: bitrate))
            items.append(.init(name: "VideoBitrate", value: bitrate))
            let res = quality.videoResolution.split(separator: "x")
            if let w = res.first { items.append(.init(name: "MaxWidth", value: String(w))) }
            if res.count > 1 { items.append(.init(name: "MaxHeight", value: String(res[1]))) }
        }
        if let audioID = audio?.id { items.append(.init(name: "AudioStreamIndex", value: String(audioID))) }
        if let subtitleIndex {
            items.append(.init(name: "SubtitleStreamIndex", value: String(subtitleIndex)))
            items.append(.init(name: "SubtitleMethod", value: "Encode"))
        }
        comps?.queryItems = items
        guard let url = comps?.url else { return nil }
        return PlaybackSource(url: url, container: "m3u8", isHLS: true)
    }

    private func absoluteURL(_ raw: String) -> URL? {
        if let url = URL(string: raw), url.scheme != nil { return url }
        let base = normalizedBase()
        let joined = raw.hasPrefix("/") ? base + raw : base + "/" + raw
        return URL(string: joined)
    }

    // AVPlayer and image requests authenticate through the URL query.
    private func withApiKey(_ url: URL) -> URL {
        guard let token,
              var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var query = comps.queryItems ?? []
        if query.contains(where: { $0.name.caseInsensitiveCompare(tokenQueryName) == .orderedSame }) { return url }
        query.removeAll { $0.name == "api_key" }
        query.append(.init(name: tokenQueryName, value: token))
        comps.queryItems = query
        return comps.url ?? url
    }

    func downloadURL(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int) -> (url: URL, ext: String)? {
        guard let token,
              let url = URL(string: normalizedBase() + "/Items/\(item.ratingKey)/Download?\(tokenQueryName)=\(token)")
        else { return nil }
        // /Items/<id>/Download streams the original container; the real extension is
        // recovered from the response's Content-Disposition. "mkv" is a safe fallback
        // that routes the download to VLC if the header is missing.
        return (url, "mkv")
    }

    var supportsDownload: Bool { true }

    func subtitleSidecars(for item: PlexPlayable, mediaIndex: Int) async -> [SidecarSubtitle] {
        guard let token,
              let uid = try? userId(),
              let req = try? request("/Users/\(uid)/Items/\(item.ratingKey)",
                                     query: [.init(name: "Fields", value: "MediaSources,MediaStreams")]),
              let jf = try? await send(req, JFItem.self),
              let source = jf.MediaSources?.first, let sourceId = source.Id else { return [] }
        return (source.MediaStreams ?? []).compactMap { s -> SidecarSubtitle? in
            // Only text subtitles convert to a Stream.srt sidecar; image-based subs
            // (PGS/VOBSUB) would 4xx and be silently dropped, so skip them.
            let textCodecs: Set<String> = ["subrip", "srt", "ass", "ssa", "webvtt", "vtt", "mov_text"]
            guard s.streamType == "Subtitle", s.IsExternal == true, let index = s.Index,
                  textCodecs.contains((s.Codec ?? "").lowercased()),
                  let url = URL(string: normalizedBase() + "/Videos/\(item.ratingKey)/\(sourceId)/Subtitles/\(index)/Stream.srt?\(tokenQueryName)=\(token)")
            else { return nil }
            return SidecarSubtitle(
                url: url, ext: "srt",
                language: s.Language,
                displayTitle: s.DisplayTitle ?? s.Language ?? "Subtitle",
                isForced: s.IsForced ?? false
            )
        }
    }

    // MARK: - Progress / watch state

    func reportPlaybackStart(ratingKey: String, offset: Int) async {
        guard let req = try? request("/Sessions/Playing", method: "POST") else { return }
        await postPlaying(req, ratingKey: ratingKey, positionMs: offset)
    }

    func reportPlaybackProgress(ratingKey: String, offset: Int, duration: Int, paused: Bool) async {
        guard let req = try? request("/Sessions/Playing/Progress", method: "POST") else { return }
        await postPlaying(req, ratingKey: ratingKey, positionMs: offset, paused: paused)
    }

    func reportPlaybackStop(ratingKey: String, offset: Int, duration: Int) async {
        guard let req = try? request("/Sessions/Playing/Stopped", method: "POST") else { return }
        await postPlaying(req, ratingKey: ratingKey, positionMs: offset, stopped: true)
        // Don't clear the session/source caches here: the stop runs in a detached
        // Task after a network await, and reopening the same item repopulates the
        // caches first — clearing afterward would wipe the fresh session. A replay's
        // preparePlaybackSource overwrites the entry anyway (matches Android).
    }

    private func postPlaying(_ base: URLRequest, ratingKey: String, positionMs: Int, paused: Bool = false, stopped: Bool = false) async {
        var req = base
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let session = playbackSessions[ratingKey]
        var body: [String: Any] = [
            "ItemId": ratingKey,
            "PositionTicks": Int64(positionMs) * 10_000
        ]
        if let id = session?.mediaSourceId { body["MediaSourceId"] = id }
        if let idx = session?.audioStreamIndex { body["AudioStreamIndex"] = idx }
        if let idx = session?.subtitleStreamIndex { body["SubtitleStreamIndex"] = idx }
        if let sid = session?.playSessionId { body["PlaySessionId"] = sid }
        if stopped {
            body["Failed"] = false
        } else {
            body["CanSeek"] = true
            body["IsPaused"] = paused
            body["IsMuted"] = false
            body["PlayMethod"] = session?.playMethod ?? "DirectPlay"
            body["RepeatMode"] = "RepeatNone"
            body["PlaybackOrder"] = "Default"
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        await fire(req)
    }

    func fetchItem(ratingKey: String) async throws -> PlexHubItem? {
        let req = try request("/Users/\(try userId())/Items/\(ratingKey)",
                              query: [.init(name: "Fields", value: "Overview,Genres,UserData")])
        return hubItem(from: try await send(req, JFItem.self))
    }

    func setWatched(ratingKey: String) async {
        guard let uid = try? userId(),
              let req = try? request("/Users/\(uid)/PlayedItems/\(ratingKey)", method: "POST") else { return }
        await fire(req)
    }

    func setUnwatched(ratingKey: String) async {
        guard let uid = try? userId(),
              let req = try? request("/Users/\(uid)/PlayedItems/\(ratingKey)", method: "DELETE") else { return }
        await fire(req)
    }

    // MARK: - Mapping JFItem → Plex* models

    private func imageTag(_ item: JFItem, _ type: String) -> String? {
        if type == "Primary", item.ImageTags?["Primary"] != nil { return "\(item.Id)|Primary" }
        if type == "Backdrop", (item.BackdropImageTags?.isEmpty == false) { return "\(item.Id)|Backdrop" }
        if item.ImageTags?[type] != nil { return "\(item.Id)|\(type)" }
        return nil
    }

    private func jfSortKey(_ sort: PlexLibrarySort) -> String {
        switch sort {
        case .title:                 return "SortName"
        case .year:                  return "ProductionYear"
        case .originallyAvailableAt: return "PremiereDate"
        case .lastEpisodeAired:      return "PremiereDate"
        case .addedAt:               return "DateCreated"
        case .lastViewedAt:          return "DatePlayed"
        case .rating:                return "CommunityRating"
        case .unviewedLeafCount:     return "SortName"
        case .duration:              return "Runtime"
        }
    }

    private func collection(from item: JFItem) -> MediaCollection {
        MediaCollection(
            id: item.Id,
            title: item.Name ?? "Collection",
            summary: item.Overview,
            thumbPath: imageTag(item, "Primary"),
            artPath: imageTag(item, "Backdrop"),
            childCount: item.ChildCount ?? item.RecursiveItemCount,
            sourceTitle: nil
        )
    }

    func hubItem(from item: JFItem) -> PlexHubItem? {
        switch item.itemType {
        case "Movie": return .movie(movie(from: item))
        case "Series": return .show(show(from: item))
        case "Episode": return .episode(episode(from: item))
        default: return nil
        }
    }

    // Epoch date the item was last played, for chronological Continue Watching.
    private static let lastPlayedFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private func lastPlayed(_ item: JFItem) -> Date? {
        guard let raw = item.UserData?.LastPlayedDate else { return nil }
        return Self.lastPlayedFormatter.date(from: raw)
            ?? ISO8601DateFormatter().date(from: raw)
    }

    private func movie(from item: JFItem) -> PlexMovie {
        PlexMovie(
            id: item.Id, ratingKey: item.Id, title: item.Name ?? "Untitled",
            year: item.ProductionYear, summary: item.Overview,
            contentRating: item.OfficialRating, studio: item.Studios?.first?.Name,
            audienceRating: item.CommunityRating, criticRating: nil,
            durationMillis: item.RunTimeTicks.map { Int($0 / 10_000) },
            viewOffsetMillis: item.UserData?.PlaybackPositionTicks.map { Int($0 / 10_000) },
            viewCount: item.UserData?.PlayCount,
            thumbPath: imageTag(item, "Primary"), artPath: imageTag(item, "Backdrop"),
            partKey: nil,
            addedAt: nil,
            genres: item.Genres ?? [], directors: [], writers: [], cast: [],
            originallyAvailableAt: nil, versions: [], librarySectionID: nil,
            lastViewedAt: lastPlayed(item)
        )
    }

    private func show(from item: JFItem) -> PlexShow {
        PlexShow(
            id: item.Id, ratingKey: item.Id, title: item.Name ?? "Untitled",
            year: item.ProductionYear, summary: item.Overview,
            contentRating: item.OfficialRating,
            audienceRating: item.CommunityRating, criticRating: nil,
            thumbPath: imageTag(item, "Primary"), artPath: imageTag(item, "Backdrop"),
            childCount: item.ChildCount, leafCount: item.RecursiveItemCount,
            viewedLeafCount: viewedLeafCount(item, leafCount: item.RecursiveItemCount), addedAt: nil,
            genres: item.Genres ?? [], studio: item.Studios?.first?.Name,
            librarySectionID: nil,
            lastViewedAt: lastPlayed(item)
        )
    }

    private func episode(from item: JFItem) -> PlexEpisode {
        PlexEpisode(
            id: item.Id, ratingKey: item.Id, title: item.Name ?? "Episode",
            summary: item.Overview, index: item.IndexNumber, parentIndex: item.ParentIndexNumber,
            durationMillis: item.RunTimeTicks.map { Int($0 / 10_000) },
            viewOffsetMillis: item.UserData?.PlaybackPositionTicks.map { Int($0 / 10_000) },
            viewCount: item.UserData?.PlayCount ?? (item.UserData?.Played == true ? 1 : nil),
            thumbPath: imageTag(item, "Primary"), artPath: imageTag(item, "Backdrop"),
            grandparentTitle: item.SeriesName, grandparentRatingKey: item.SeriesId,
            grandparentThumbPath: item.SeriesId.map { "\($0)|Primary" },
            parentTitle: item.SeasonName, parentRatingKey: item.SeasonId,
            librarySectionID: nil,
            partKey: nil, addedAt: nil, versions: [],
            lastViewedAt: lastPlayed(item)
        )
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

private extension URL {
    func queryValue(_ name: String) -> String? {
        URLComponents(url: self, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == name }?.value
    }
}
