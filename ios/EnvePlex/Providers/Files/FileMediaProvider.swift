import Foundation

@MainActor
final class FileMediaProvider: MediaProvider {
    let connectionId: UUID

    private struct CatalogItem {
        let ratingKey: String
        let node: RemoteNode
        let title: String
        let year: Int?
        let ext: String
    }

    private let connection: ServerConnection
    private let files: FileBrowserProvider
    private let playbackStore = FilePlaybackStore.shared
    private let metadataStore = FileMetadataStore.shared
    private let metadataService = ArrMetadataService.shared

    private var cachedCatalog: [CatalogItem] = []
    private var cachedAt: Date?
    private var catalogTask: Task<[CatalogItem], Error>?
    private var catalogProgress: MediaCatalogProgress?
    private var catalogProgressContinuations: [UUID: AsyncStream<MediaCatalogProgress?>.Continuation] = [:]
    private var resolvedSources: [String: PlaybackSource] = [:]

    private var libraryID: String { "\(connectionId.uuidString)-files" }

    init(connection: ServerConnection) {
        self.connectionId = connection.id
        self.connection = connection
        self.files = ProviderRegistry.shared.fileProvider(for: connection)!
    }

    func catalogProgressUpdates() -> AsyncStream<MediaCatalogProgress?> {
        let id = UUID()
        return AsyncStream { continuation in
            catalogProgressContinuations[id] = continuation
            continuation.yield(catalogProgress)
            continuation.onTermination = { @Sendable [weak self] _ in
                Task { @MainActor in
                    self?.catalogProgressContinuations.removeValue(forKey: id)
                }
            }
        }
    }

    func validate() async throws {
        try await files.validate()
    }

    func fetchLibraries() async throws -> [PlexLibrary] {
        let items = try await catalog()
        return [PlexLibrary(
            id: libraryID,
            title: connection.name,
            kind: .movie,
            updatedAt: nil,
            artPath: nil,
            thumbPath: nil,
            itemCount: items.count
        )]
    }

    func fetchOnDeck(limit: Int) async throws -> [PlexHubItem] {
        let progress = playbackStore.snapshot(connectionID: connectionId)
        let metadata = metadataStore.snapshot(connectionID: connectionId)
        return try await catalog()
            .compactMap { item -> PlexHubItem? in
                guard let record = progress[item.ratingKey],
                      !record.watched,
                      record.durationMillis > 0,
                      record.positionMillis >= 5_000,
                      Double(record.positionMillis) < Double(record.durationMillis) * 0.95
                else { return nil }
                return hub(item, progress: record, metadata: metadata[item.ratingKey])
            }
            .sorted { ($0.lastViewedAt ?? .distantPast) > ($1.lastViewedAt ?? .distantPast) }
            .prefix(limit)
            .map { $0 }
    }

    func fetchRecentlyAdded(limit: Int) async throws -> [PlexHubItem] {
        let progress = playbackStore.snapshot(connectionID: connectionId)
        let metadata = metadataStore.snapshot(connectionID: connectionId)
        return try await catalog().prefix(limit).map {
            hub($0, progress: progress[$0.ratingKey], metadata: metadata[$0.ratingKey])
        }
    }

    func fetchRecentlyWatched(limit: Int) async throws -> [PlexHubItem] {
        let progress = playbackStore.snapshot(connectionID: connectionId)
        let metadata = metadataStore.snapshot(connectionID: connectionId)
        return try await catalog()
            .compactMap { item -> PlexHubItem? in
                guard let record = progress[item.ratingKey], record.watched else { return nil }
                return hub(item, progress: record, metadata: metadata[item.ratingKey])
            }
            .sorted { ($0.lastViewedAt ?? .distantPast) > ($1.lastViewedAt ?? .distantPast) }
            .prefix(limit)
            .map { $0 }
    }

    func fetchItems(
        library: PlexLibrary,
        sort: PlexLibrarySort,
        direction: PlexSortDirection,
        genreKey: String?,
        offset: Int,
        limit: Int
    ) async throws -> [PlexHubItem] {
        let progress = playbackStore.snapshot(connectionID: connectionId)
        let metadata = metadataStore.snapshot(connectionID: connectionId)
        var items = try await catalog()
        switch sort {
        case .year:
            items.sort { (metadata[$0.ratingKey]?.match.year ?? $0.year ?? 0) < (metadata[$1.ratingKey]?.match.year ?? $1.year ?? 0) }
        default:
            items.sort {
                let left = metadata[$0.ratingKey]?.match.title ?? $0.title
                let right = metadata[$1.ratingKey]?.match.title ?? $1.title
                return left.localizedCaseInsensitiveCompare(right) == .orderedAscending
            }
        }
        if direction == .descending { items.reverse() }
        return items.dropFirst(offset).prefix(limit).map {
            hub($0, progress: progress[$0.ratingKey], metadata: metadata[$0.ratingKey])
        }
    }

    func fetchSeasons(show: PlexShow) async throws -> [PlexSeason] { [] }
    func fetchEpisodes(season: PlexSeason) async throws -> [PlexEpisode] { [] }

    func fetchFullMetadata(ratingKey: String, includeNextEpisode: Bool) async throws -> PlexFullMetadata {
        let item = try await catalogItem(ratingKey: ratingKey)
        let progress = playbackStore.snapshot(connectionID: connectionId)[ratingKey]
        let metadata = metadataStore.snapshot(connectionID: connectionId)[ratingKey]?.match
        let version = PlexMediaVersion(
            mediaIndex: 0,
            id: 0,
            videoResolution: nil,
            bitrateKbps: nil,
            container: item.ext,
            videoCodec: nil,
            audioCodec: nil,
            partSizeBytes: item.node.size,
            durationMillis: progress?.durationMillis
        )
        return PlexFullMetadata(
            ratingKey: ratingKey,
            mediaPartID: nil,
            audioTracks: [],
            subtitleTracks: [],
            markers: [],
            chapters: [],
            viewCount: progress?.watched == true ? 1 : 0,
            viewOffsetMillis: progress?.positionMillis ?? 0,
            durationMillis: progress?.durationMillis ?? 0,
            nextEpisode: nil,
            genres: metadata?.genres ?? [],
            directors: [],
            writers: [],
            cast: [],
            studio: metadata?.studio ?? connection.type.displayName,
            contentRating: nil,
            audienceRating: metadata?.audienceRating,
            criticRating: nil,
            versions: [version],
            bifPartID: nil
        )
    }

    func search(query: String, limit: Int) async throws -> [PlexHubItem] {
        let progress = playbackStore.snapshot(connectionID: connectionId)
        let metadata = metadataStore.snapshot(connectionID: connectionId)
        return try await catalog()
            .filter {
                (metadata[$0.ratingKey]?.match.title ?? $0.title)
                    .localizedCaseInsensitiveContains(query)
            }
            .prefix(limit)
            .map { hub($0, progress: progress[$0.ratingKey], metadata: metadata[$0.ratingKey]) }
    }

    func fetchItem(ratingKey: String) async throws -> PlexHubItem? {
        guard let item = try await catalog().first(where: { $0.ratingKey == ratingKey }) else { return nil }
        return hub(
            item,
            progress: playbackStore.snapshot(connectionID: connectionId)[ratingKey],
            metadata: metadataStore.snapshot(connectionID: connectionId)[ratingKey]
        )
    }

    var supportsMetadataMatching: Bool { true }

    func defaultMetadataMatchQuery(ratingKey: String) -> String {
        guard let item = cachedCatalog.first(where: { $0.ratingKey == ratingKey }) else { return "" }
        return metadataMatchQuery(item)
    }

    func searchMetadataMatches(query: String) async throws -> [MediaMetadataMatch] {
        let yearRange = query.range(of: #"\b(19|20)\d{2}\b"#, options: .regularExpression)
        let year = yearRange.flatMap { Int(query[$0]) }
        let clean = query.replacingOccurrences(
            of: #"\b(19|20)\d{2}\b"#,
            with: " ",
            options: .regularExpression
        ).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return await metadataService.search(query: clean.isEmpty ? query : clean, year: year)
    }

    func applyMetadataMatch(ratingKey: String, match: MediaMetadataMatch) async {
        metadataStore.save(connectionID: connectionId, ratingKey: ratingKey, match: match)
    }

    func clearMetadataMatch(ratingKey: String) async {
        metadataStore.remove(connectionID: connectionId, ratingKey: ratingKey)
    }

    var supportsAutomaticMetadataMatching: Bool { true }

    func applyBestMetadataMatches(
        onProgress: @escaping (MediaMetadataBatchProgress) -> Void
    ) async -> MediaMetadataBatchProgress {
        let existing = metadataStore.snapshot(connectionID: connectionId)
        let pending = ((try? await catalog()) ?? []).filter { existing[$0.ratingKey] == nil }
        var matched = 0
        var failed = 0
        onProgress(MediaMetadataBatchProgress(completed: 0, total: pending.count, matched: 0, failed: 0))

        for (index, item) in pending.enumerated() {
            guard !Task.isCancelled else { break }
            let matches = await metadataService.search(query: metadataMatchQuery(item), year: item.year)
            let preferredKind: MediaMetadataKind = episodeIdentity(item.title).season == nil ? .movie : .series
            let best = matches.first { $0.kind == preferredKind } ?? matches.first
            if let best {
                metadataStore.save(connectionID: connectionId, ratingKey: item.ratingKey, match: best)
                matched += 1
            } else {
                failed += 1
            }
            onProgress(MediaMetadataBatchProgress(
                completed: index + 1,
                total: pending.count,
                matched: matched,
                failed: failed
            ))
        }
        let completed = matched + failed
        return MediaMetadataBatchProgress(
            completed: completed,
            total: pending.count,
            matched: matched,
            failed: failed
        )
    }

    func imageURL(path: String, width: Int, height: Int) -> URL? {
        guard path.hasPrefix("https://") || path.hasPrefix("http://") else { return nil }
        return URL(string: path)
    }

    func playbackSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int,
        audioStreamID: Int?,
        subtitleStreamID: Int?,
        offsetMillis: Int?
    ) -> PlaybackSource? {
        resolvedSources[item.ratingKey]
    }

    func preparePlaybackSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int,
        audioStreamID: Int?,
        subtitleStreamID: Int?,
        offsetMillis: Int?
    ) async -> PlaybackSource? {
        guard let catalogItem = try? await catalogItem(ratingKey: item.ratingKey),
              let source = try? await files.resolvePlayable(catalogItem.node) else { return nil }
        resolvedSources[item.ratingKey] = source
        return source
    }

    var supportsDownload: Bool { true }

    func downloadURL(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int) -> (url: URL, ext: String)? {
        guard let source = resolvedSources[item.ratingKey] else { return nil }
        return (source.url, source.container ?? "mp4")
    }

    func prepareDownloadSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int
    ) async -> DownloadSource? {
        guard let catalogItem = try? await catalogItem(ratingKey: item.ratingKey),
              let source = try? await files.resolveDownload(catalogItem.node) else { return nil }
        return DownloadSource(url: source.url, ext: catalogItem.ext, headers: source.headers)
    }

    func reportPlaybackStart(ratingKey: String, offset: Int) async {
        let current = playbackStore.snapshot(connectionID: connectionId)[ratingKey]
        playbackStore.update(
            connectionID: connectionId,
            ratingKey: ratingKey,
            positionMillis: offset,
            durationMillis: current?.durationMillis ?? 0
        )
    }

    func reportPlaybackProgress(ratingKey: String, offset: Int, duration: Int, paused: Bool) async {
        playbackStore.update(
            connectionID: connectionId,
            ratingKey: ratingKey,
            positionMillis: offset,
            durationMillis: duration
        )
    }

    func reportPlaybackStop(ratingKey: String, offset: Int, duration: Int) async {
        let watched = duration > 0 && Double(offset) >= Double(duration) * 0.95
        playbackStore.update(
            connectionID: connectionId,
            ratingKey: ratingKey,
            positionMillis: watched ? 0 : offset,
            durationMillis: duration,
            watched: watched
        )
    }

    func setWatched(ratingKey: String) async {
        playbackStore.setWatched(connectionID: connectionId, ratingKey: ratingKey, watched: true)
    }

    func setUnwatched(ratingKey: String) async {
        playbackStore.setWatched(connectionID: connectionId, ratingKey: ratingKey, watched: false)
    }

    private func catalog() async throws -> [CatalogItem] {
        if let cachedAt, Date().timeIntervalSince(cachedAt) < 300 { return cachedCatalog }
        if let catalogTask { return try await catalogTask.value }

        let task = Task { @MainActor [weak self] () throws -> [CatalogItem] in
            guard let self else { return [] }
            return try await scanCatalog()
        }
        catalogTask = task
        defer { catalogTask = nil }
        return try await task.value
    }

    private func scanCatalog() async throws -> [CatalogItem] {
        var videos: [RemoteNode] = []
        var visited = Set<String>()
        var lastProgressAt = Date.distantPast

        func publishProgress(isScanning: Bool, force: Bool = false) {
            let now = Date()
            guard force || now.timeIntervalSince(lastProgressAt) >= 0.1 else { return }
            lastProgressAt = now
            let progress = MediaCatalogProgress(
                scannedFolders: visited.count,
                discoveredItems: videos.count,
                isScanning: isScanning
            )
            catalogProgress = progress
            for continuation in catalogProgressContinuations.values {
                continuation.yield(progress)
            }
        }

        func walk(_ nodes: [RemoteNode], depth: Int) async {
            guard depth <= 10, videos.count < 2_000, visited.count < 500 else { return }
            for node in nodes {
                guard videos.count < 2_000, visited.count < 500 else { break }
                if node.isDirectory {
                    guard visited.insert(node.id).inserted else { continue }
                    publishProgress(isScanning: true)
                    let children = (try? await files.listFolder(node)) ?? []
                    await walk(children, depth: depth + 1)
                } else if node.isVideo {
                    videos.append(node)
                    publishProgress(isScanning: true)
                }
            }
        }

        publishProgress(isScanning: true, force: true)
        defer { publishProgress(isScanning: false, force: true) }
        let root = try await files.listRoot()
        await walk(root, depth: 0)
        let ratingKeys = playbackStore.ratingKeys(connectionID: connectionId, nodes: videos)
        let catalog = zip(videos, ratingKeys).map { catalogItem($0.0, ratingKey: $0.1) }
        cachedCatalog = catalog
        cachedAt = Date()
        return catalog
    }

    private func metadataMatchQuery(_ item: CatalogItem) -> String {
        var value = item.title
        if let range = value.range(of: #"\b(19|20)\d{2}\b"#, options: .regularExpression) {
            value = String(value[..<range.lowerBound])
        }
        value = value.replacingOccurrences(
            of: #"\b(2160p|1080p|720p|480p|uhd|bluray|blu-ray|webrip|web-dl|hdtv|x26[45]|hevc|av1|hdr10?|dv|dovi|remux|aac|dts|atmos)\b"#,
            with: " ",
            options: [.regularExpression, .caseInsensitive]
        )
        let cleaned = value.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? item.title : cleaned
    }

    private func catalogItem(ratingKey: String) async throws -> CatalogItem {
        guard let item = try await catalog().first(where: { $0.ratingKey == ratingKey }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return item
    }

    private func catalogItem(_ node: RemoteNode, ratingKey: String) -> CatalogItem {
        let base = (node.name as NSString).deletingPathExtension
        let title = base.replacingOccurrences(of: #"[._]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let yearRange = title.range(of: #"(?<!\d)(19|20)\d{2}(?!\d)"#, options: .regularExpression)
        return CatalogItem(
            ratingKey: ratingKey,
            node: node,
            title: title.isEmpty ? node.name : title,
            year: yearRange.flatMap { Int(title[$0]) },
            ext: (node.name as NSString).pathExtension.lowercased().isEmpty
                ? "mp4"
                : (node.name as NSString).pathExtension.lowercased()
        )
    }

    private func hub(
        _ item: CatalogItem,
        progress: FilePlaybackRecord?,
        metadata: FileMetadataRecord?
    ) -> PlexHubItem {
        let match = metadata?.match
        if match?.kind == .series {
            let identity = episodeIdentity(item.title)
            return .episode(PlexEpisode(
                id: item.ratingKey,
                ratingKey: item.ratingKey,
                title: identity.title,
                summary: match?.summary,
                index: identity.episode,
                parentIndex: identity.season,
                durationMillis: progress?.durationMillis,
                viewOffsetMillis: progress?.positionMillis,
                viewCount: progress?.watched == true ? 1 : 0,
                thumbPath: match?.backdropURL ?? match?.posterURL,
                artPath: match?.backdropURL,
                grandparentTitle: match?.title,
                grandparentRatingKey: nil,
                grandparentThumbPath: match?.posterURL,
                parentTitle: identity.season.map { "Season \($0)" },
                parentRatingKey: nil,
                librarySectionID: libraryID,
                partKey: item.node.id,
                addedAt: item.node.modifiedDate,
                versions: [],
                lastViewedAt: progress?.lastViewedAt
            ))
        }

        return .movie(PlexMovie(
            id: item.ratingKey,
            ratingKey: item.ratingKey,
            title: match?.title ?? item.title,
            year: match?.year ?? item.year,
            summary: match?.summary,
            contentRating: nil,
            studio: match?.studio ?? connection.type.displayName,
            audienceRating: match?.audienceRating,
            criticRating: nil,
            durationMillis: progress?.durationMillis,
            viewOffsetMillis: progress?.positionMillis,
            viewCount: progress?.watched == true ? 1 : 0,
            thumbPath: match?.posterURL,
            artPath: match?.backdropURL,
            partKey: item.node.id,
            addedAt: item.node.modifiedDate,
            genres: match?.genres ?? [],
            directors: [],
            writers: [],
            cast: [],
            originallyAvailableAt: nil,
            versions: [],
            librarySectionID: libraryID,
            lastViewedAt: progress?.lastViewedAt
        ))
    }

    private func episodeIdentity(_ title: String) -> (season: Int?, episode: Int?, title: String) {
        let pattern = #"\b(?:S(\d{1,2})[ ._-]*E(\d{1,3})|(\d{1,2})x(\d{1,3}))\b"#
        guard let expression = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = expression.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
              let range = Range(match.range, in: title) else {
            return (nil, nil, title)
        }
        func integer(_ index: Int) -> Int? {
            guard match.range(at: index).location != NSNotFound,
                  let range = Range(match.range(at: index), in: title) else { return nil }
            return Int(title[range])
        }
        let season = integer(1) ?? integer(3)
        let episode = integer(2) ?? integer(4)
        var episodeTitle = String(title[range.upperBound...])
        episodeTitle = episodeTitle.replacingOccurrences(
            of: #"\b(2160p|1080p|720p|480p|uhd|bluray|blu-ray|webrip|web-dl|hdtv|x26[45]|hevc|av1|hdr10?|dv|dovi|remux|aac|dts|atmos)\b"#,
            with: " ",
            options: [.regularExpression, .caseInsensitive]
        ).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " -–—."))
        return (season, episode, episodeTitle.isEmpty ? episode.map { "Episode \($0)" } ?? title : episodeTitle)
    }
}
