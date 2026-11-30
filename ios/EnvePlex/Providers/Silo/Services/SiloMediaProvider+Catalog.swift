import Foundation

extension SiloMediaProvider {
    // MARK: - Browsing

    func fetchLibraries() async throws -> [PlexLibrary] {
        try await send(SiloCollection<SiloLibrary>.self) {
            try request("/user/libraries")
        }.items.compactMap { library in
            guard let kind = library.type.siloLibraryKind else { return nil }
            return PlexLibrary(
                id: library.id,
                title: library.name,
                kind: kind,
                updatedAt: library.lastScannedAt,
                artPath: library.posterUrl,
                thumbPath: library.posterUrl,
                itemCount: nil
            )
        }
    }

    func fetchOnDeck(limit: Int) async throws -> [PlexHubItem] {
        let sections = try await send(SiloSectionList.self) {
            try request("/home/sections")
        }.sections
        guard let section = sections.first(where: { $0.sectionType == "continue_watching" }) else { return [] }
        return section.items.prefix(limit).compactMap(hubItem(from:))
    }

    func fetchRecentlyAdded(limit: Int) async throws -> [PlexHubItem] {
        try await browse([
            URLQueryItem(name: "type", value: "video"),
            URLQueryItem(name: "sort", value: "-added_at"),
            URLQueryItem(name: "limit", value: String(Self.pageLimit(limit)))
        ]).items.compactMap(hubItem(from:))
    }

    func fetchRecentlyWatched(limit: Int) async throws -> [PlexHubItem] {
        try await browse([
            URLQueryItem(name: "source", value: "history"),
            URLQueryItem(name: "sort", value: "-date_viewed"),
            URLQueryItem(name: "limit", value: String(Self.pageLimit(limit)))
        ]).items.compactMap(hubItem(from:))
    }

    func fetchItems(
        library: PlexLibrary,
        sort: PlexLibrarySort,
        direction: PlexSortDirection,
        genreKey: String?,
        offset: Int,
        limit: Int
    ) async throws -> [PlexHubItem] {
        var query = [
            URLQueryItem(name: "library_id", value: library.id),
            URLQueryItem(name: "type", value: library.kind == .show ? "series" : "movie"),
            URLQueryItem(name: "limit", value: String(Self.pageLimit(limit)))
        ]
        if let sortItem = Self.sortQuery(sort, direction) { query.append(sortItem) }
        if let genreKey { query.append(URLQueryItem(name: "genre", value: genreKey)) }
        let key = query.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&")
        let page: SiloCatalogBrowse
        do {
            page = try await browse(query + catalogPager.positionQuery(key: key, offset: offset))
        } catch SiloError.problem(let problem) where problem.code == "invalid_cursor" {
            catalogPager.reset(key: key)
            page = try await browse(query + catalogPager.positionQuery(key: key, offset: offset))
        }
        catalogPager.record(key: key, offset: offset, count: page.items.count, page: page.page, windowCursor: page.windowCursor)
        return page.items.compactMap(hubItem(from:))
    }

    func fetchGenres(library: PlexLibrary) async throws -> [PlexGenre] {
        try await send(SiloCatalogFilters.self) {
            try request("/catalog/filters", query: [
                URLQueryItem(name: "library_id", value: library.id),
                URLQueryItem(name: "type", value: library.kind == .show ? "series" : "movie")
            ])
        }.genres.map { PlexGenre(key: $0, title: $0) }
    }

    func search(query: String, limit: Int) async throws -> [PlexHubItem] {
        try await browse([
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "type", value: "video"),
            URLQueryItem(name: "limit", value: String(Self.pageLimit(limit)))
        ]).items.compactMap(hubItem(from:))
    }

    private func browse(_ query: [URLQueryItem]) async throws -> SiloCatalogBrowse {
        try await send(SiloCatalogBrowse.self) { try request("/catalog", query: query) }
    }

    private static func pageLimit(_ limit: Int) -> Int { min(max(limit, 1), 200) }

    /// `nil` where Silo has no equivalent field, leaving the server's default order.
    static func sortQuery(_ sort: PlexLibrarySort, _ direction: PlexSortDirection) -> URLQueryItem? {
        let field: String
        switch sort {
        case .title:                 field = "title"
        case .year:                  field = "year"
        case .originallyAvailableAt: field = "release_date"
        case .lastEpisodeAired:      field = "last_air_date"
        case .addedAt:               field = "added_at"
        case .lastViewedAt:          field = "date_viewed"
        case .rating:                field = "rating_imdb"
        case .duration:              field = "runtime"
        case .unviewedLeafCount:     return nil
        }
        return URLQueryItem(name: "sort", value: direction == .descending ? "-" + field : field)
    }

    // MARK: - Show hierarchy

    func fetchSeasons(show: PlexShow) async throws -> [PlexSeason] {
        try await seasonList(seriesID: show.ratingKey).map {
            PlexSeason(
                id: $0.contentId,
                ratingKey: $0.contentId,
                title: $0.title,
                index: $0.seasonNumber,
                leafCount: $0.episodeCount,
                viewedLeafCount: $0.userData?.watchedCount,
                thumbPath: $0.posterUrl,
                artPath: show.artPath,
                parentRatingKey: show.ratingKey,
                parentTitle: show.title
            )
        }
    }

    func fetchEpisodes(season: PlexSeason) async throws -> [PlexEpisode] {
        guard let seriesID = season.parentRatingKey, let number = season.index else { return [] }
        let context = SiloSeasonContext(
            seriesID: seriesID,
            seriesTitle: season.parentTitle,
            seasonKey: season.ratingKey,
            seasonTitle: season.title
        )
        return try await episodeList(seriesID: seriesID, seasonNumber: number).map { episode(from: $0, in: context) }
    }

    private func seasonList(seriesID: String) async throws -> [SiloSeason] {
        try await send(SiloCollection<SiloSeason>.self) {
            try request("/catalog/series/\(Self.segment(seriesID))/seasons")
        }.items
    }

    private func episodeList(seriesID: String, seasonNumber: Int) async throws -> [SiloEpisode] {
        try await send(SiloCollection<SiloEpisode>.self) {
            try request("/catalog/series/\(Self.segment(seriesID))/seasons/\(seasonNumber)/episodes")
        }.items
    }

    // MARK: - Detail

    func fetchItem(ratingKey: String) async throws -> PlexHubItem? {
        hubItem(from: try await itemDetail(ratingKey))
    }

    func fetchFullMetadata(ratingKey: String, includeNextEpisode: Bool) async throws -> PlexFullMetadata {
        let detail = try await itemDetail(ratingKey)
        guard detail.type == "movie" || detail.type == "episode" else {
            return fullMetadata(detail: detail, watch: nil, next: nil, previous: nil)
        }
        let watch = try await watchDetail(ratingKey)
        var adjacent: (previous: PlexEpisode?, next: PlexEpisode?) = (nil, nil)
        if includeNextEpisode, watch.type == "episode", let seriesID = watch.seriesId, let season = watch.seasonNumber {
            adjacent = await adjacentEpisodes(
                seriesID: seriesID,
                seriesTitle: watch.seriesTitle,
                seasonNumber: season,
                episodeID: watch.contentId
            )
        }
        return fullMetadata(detail: detail, watch: watch, next: adjacent.next, previous: adjacent.previous)
    }

    func itemDetail(_ id: String) async throws -> SiloItemDetail {
        try await send(SiloItemDetail.self) {
            try request("/catalog/items/\(Self.segment(id))")
        }
    }

    func watchDetail(_ id: String) async throws -> SiloWatchDetail {
        let watch = try await send(SiloWatchDetail.self) {
            try request("/watch/\(Self.segment(id))")
        }
        watchDetails[id] = watch
        return watch
    }

    private func fullMetadata(
        detail: SiloItemDetail,
        watch: SiloWatchDetail?,
        next: PlexEpisode?,
        previous: PlexEpisode?
    ) -> PlexFullMetadata {
        let version = watch?.versions.first
        let audioTracks = (version?.audioTracks ?? []).enumerated().map { index, track in
            let selected = version?.effectiveAudioTrackIndex.map { $0 == index } ?? track.isDefault
            return PlexVideoTrack(
                id: index,
                kind: .audio,
                isDefault: track.isDefault,
                isSelected: selected,
                language: track.language,
                languageCode: track.language,
                displayTitle: track.title ?? track.embeddedTitle ?? track.language ?? track.codec ?? "Audio \(index + 1)",
                codec: track.codec,
                isForced: false
            )
        }
        let subtitles = version?.subtitleTracks ?? []
        let effectiveSubtitle = watch?.effectiveSubtitleTrackSignature.flatMap { signature in
            subtitles.firstIndex { $0.matches(signature) }
        }
        let subtitleTracks = subtitles.enumerated().map { index, track in
            PlexVideoTrack(
                id: Self.subtitleTrackID(position: index),
                kind: .subtitle,
                isDefault: track.isDefault,
                isSelected: index == effectiveSubtitle,
                language: track.language,
                languageCode: track.language,
                displayTitle: track.title ?? track.embeddedTitle ?? track.language ?? track.codec ?? "Subtitle \(index + 1)",
                codec: track.codec,
                isForced: track.forced
            )
        }
        let segments = version?.markerSegments ?? []
        let markerKinds: [(name: String, kind: PlexMarker.Kind)] = [("intro", .intro), ("credits", .credits)]
        let markers = markerKinds.compactMap { marker in
            segments.first { $0.kind == marker.name }.map {
                PlexMarker(kind: marker.kind, startMillis: Int($0.startSeconds * 1000), endMillis: Int($0.endSeconds * 1000))
            }
        }
        let chapters = (version?.chapters ?? []).map {
            PlexChapter(
                id: $0.index,
                index: $0.index,
                title: $0.title,
                startMillis: Int($0.startSeconds * 1000),
                endMillis: Int($0.endSeconds * 1000),
                thumbPath: $0.thumbnailUrl
            )
        }
        let userData = watch?.userData ?? detail.userData
        let versions: [PlexMediaVersion]
        if let watch {
            versions = watch.versions.enumerated().map { Self.mediaVersion(index: $0.offset, version: $0.element) }
        } else {
            versions = detail.versions.enumerated().map { Self.mediaVersion(index: $0.offset, version: $0.element) }
        }
        var metadata = PlexFullMetadata(
            ratingKey: detail.contentId,
            mediaPartID: nil,
            audioTracks: audioTracks,
            subtitleTracks: subtitleTracks,
            markers: markers,
            chapters: chapters,
            viewCount: detail.played ? 1 : 0,
            viewOffsetMillis: Int((userData?.positionSeconds ?? 0) * 1000),
            durationMillis: version.map { $0.durationSeconds * 1000 } ?? detail.durationMillis ?? 0,
            nextEpisode: next,
            genres: detail.genres,
            directors: detail.crew.filter { $0.job == "Director" }.map(\.name),
            writers: detail.crew.filter { $0.job == "Writer" || $0.job == "Screenplay" }.map(\.name),
            cast: detail.castMembers,
            studio: detail.studios?.first,
            contentRating: detail.contentRating,
            audienceRating: detail.ratingTmdb ?? detail.ratingImdb,
            criticRating: detail.ratingImdb,
            versions: versions,
            bifPartID: nil
        )
        metadata.previousEpisode = previous
        return metadata
    }

    /// Subtitle ids the player shows: the watch-detail position plus one, since 0 is "off".
    static func subtitleTrackID(position: Int) -> Int { position + 1 }

    private func adjacentEpisodes(
        seriesID: String,
        seriesTitle: String?,
        seasonNumber: Int,
        episodeID: String
    ) async -> (previous: PlexEpisode?, next: PlexEpisode?) {
        guard let seasons = try? await seasonList(seriesID: seriesID),
              let episodes = try? await episodeList(seriesID: seriesID, seasonNumber: seasonNumber),
              let position = episodes.firstIndex(where: { $0.contentId == episodeID })
        else { return (nil, nil) }
        let ordered = seasons
            .filter { seasonNumber == 0 ? $0.seasonNumber == 0 : $0.seasonNumber > 0 }
            .sorted { $0.seasonNumber < $1.seasonNumber }
        func context(_ number: Int) -> SiloSeasonContext {
            let season = ordered.first { $0.seasonNumber == number }
            return SiloSeasonContext(
                seriesID: seriesID,
                seriesTitle: seriesTitle,
                seasonKey: season?.contentId,
                seasonTitle: season?.title ?? "Season \(number)"
            )
        }
        var previous = position > 0 ? episode(from: episodes[position - 1], in: context(seasonNumber)) : nil
        var next = position < episodes.count - 1 ? episode(from: episodes[position + 1], in: context(seasonNumber)) : nil
        if previous == nil, let season = ordered.last(where: { $0.seasonNumber < seasonNumber }),
           let last = try? await episodeList(seriesID: seriesID, seasonNumber: season.seasonNumber).last {
            previous = episode(from: last, in: context(season.seasonNumber))
        }
        if next == nil, let season = ordered.first(where: { $0.seasonNumber > seasonNumber }),
           let first = try? await episodeList(seriesID: seriesID, seasonNumber: season.seasonNumber).first {
            next = episode(from: first, in: context(season.seasonNumber))
        }
        return (previous, next)
    }

    // MARK: - Watch state

    func setWatched(ratingKey: String) async {
        _ = try? await perform { try request("/watched/\(Self.segment(ratingKey))", method: "POST") }
        watchDetails[ratingKey] = nil
    }

    func setUnwatched(ratingKey: String) async {
        _ = try? await perform { try request("/watched/\(Self.segment(ratingKey))", method: "DELETE") }
        watchDetails[ratingKey] = nil
    }

    // MARK: - Artwork

    /// Catalog artwork URLs are presigned; relative ones are server-relative to the saved base.
    func imageURL(path: String, width: Int, height: Int) -> URL? {
        if let url = URL(string: path), url.scheme != nil { return url }
        guard path.hasPrefix("/") else { return nil }
        return URL(string: normalizedBase + path)
    }

    // MARK: - Mapping

    func hubItem(from item: SiloCatalogItem) -> PlexHubItem? {
        switch item.type {
        case "movie":   return .movie(movie(from: item))
        case "series":  return .show(show(from: item))
        case "episode": return .episode(episode(from: item))
        default:        return nil
        }
    }

    private func hubItem(from detail: SiloItemDetail) -> PlexHubItem? {
        switch detail.type {
        case "movie":   return .movie(movie(from: detail))
        case "series":  return .show(show(from: detail))
        case "episode": return .episode(episode(from: detail))
        default:        return nil
        }
    }

    private func movie(from item: SiloCatalogItem) -> PlexMovie {
        PlexMovie(
            id: item.contentId,
            ratingKey: item.contentId,
            title: item.title,
            year: item.year,
            summary: item.overview,
            contentRating: item.contentRating,
            studio: item.studios?.first,
            audienceRating: item.ratingTmdb ?? item.ratingImdb,
            criticRating: item.ratingImdb,
            durationMillis: item.durationMillis,
            viewOffsetMillis: item.positionSeconds.map { Int($0 * 1000) },
            viewCount: item.playCount,
            thumbPath: item.posterUrl,
            artPath: item.backdropUrl,
            partKey: nil,
            addedAt: item.addedAt,
            genres: item.genres,
            directors: [],
            writers: [],
            cast: [],
            originallyAvailableAt: item.releaseDate,
            versions: [],
            librarySectionID: nil,
            lastViewedAt: item.lastViewedAt
        )
    }

    private func show(from item: SiloCatalogItem) -> PlexShow {
        let watched = item.userState?.watchedCount
        let leafCount = watched.flatMap { watched in item.userState?.unplayedCount.map { watched + $0 } }
        return PlexShow(
            id: item.contentId,
            ratingKey: item.contentId,
            title: item.title,
            year: item.year,
            summary: item.overview,
            contentRating: item.contentRating,
            audienceRating: item.ratingTmdb ?? item.ratingImdb,
            criticRating: item.ratingImdb,
            thumbPath: item.posterUrl,
            artPath: item.backdropUrl,
            childCount: nil,
            leafCount: leafCount,
            viewedLeafCount: watched,
            addedAt: item.addedAt,
            genres: item.genres,
            studio: item.studios?.first,
            librarySectionID: nil,
            lastViewedAt: item.lastViewedAt
        )
    }

    private func episode(from item: SiloCatalogItem) -> PlexEpisode {
        PlexEpisode(
            id: item.contentId,
            ratingKey: item.contentId,
            title: item.title,
            summary: item.overview,
            index: item.episodeNumber,
            parentIndex: item.seasonNumber,
            durationMillis: item.durationMillis,
            viewOffsetMillis: item.positionSeconds.map { Int($0 * 1000) },
            viewCount: item.playCount,
            thumbPath: item.posterUrl ?? item.backdropUrl,
            artPath: item.backdropUrl,
            grandparentTitle: item.seriesTitle,
            grandparentRatingKey: item.seriesId,
            grandparentThumbPath: item.seriesPosterUrl,
            parentTitle: item.seasonNumber.map { "Season \($0)" },
            parentRatingKey: nil,
            librarySectionID: nil,
            partKey: nil,
            addedAt: item.addedAt,
            versions: [],
            lastViewedAt: item.lastViewedAt
        )
    }

    private func movie(from detail: SiloItemDetail) -> PlexMovie {
        PlexMovie(
            id: detail.contentId,
            ratingKey: detail.contentId,
            title: detail.title,
            year: detail.year,
            summary: detail.overview,
            contentRating: detail.contentRating,
            studio: detail.studios?.first,
            audienceRating: detail.ratingTmdb ?? detail.ratingImdb,
            criticRating: detail.ratingImdb,
            durationMillis: detail.versions.first.map { $0.duration * 1000 } ?? detail.durationMillis,
            viewOffsetMillis: detail.userData?.positionSeconds.map { Int($0 * 1000) },
            viewCount: detail.played ? 1 : 0,
            thumbPath: detail.posterUrl,
            artPath: detail.backdropUrl,
            partKey: nil,
            addedAt: detail.addedAt,
            genres: detail.genres,
            directors: detail.crew.filter { $0.job == "Director" }.map(\.name),
            writers: detail.crew.filter { $0.job == "Writer" || $0.job == "Screenplay" }.map(\.name),
            cast: detail.castMembers,
            originallyAvailableAt: detail.releaseDate,
            versions: detail.versions.enumerated().map { Self.mediaVersion(index: $0.offset, version: $0.element) },
            librarySectionID: nil
        )
    }

    private func show(from detail: SiloItemDetail) -> PlexShow {
        PlexShow(
            id: detail.contentId,
            ratingKey: detail.contentId,
            title: detail.title,
            year: detail.year,
            summary: detail.overview,
            contentRating: detail.contentRating,
            audienceRating: detail.ratingTmdb ?? detail.ratingImdb,
            criticRating: detail.ratingImdb,
            thumbPath: detail.posterUrl,
            artPath: detail.backdropUrl,
            childCount: detail.seasonCount,
            leafCount: detail.episodeCount,
            viewedLeafCount: detail.userData?.watchedCount,
            addedAt: detail.addedAt,
            genres: detail.genres,
            studio: detail.studios?.first,
            librarySectionID: nil
        )
    }

    private func episode(from detail: SiloItemDetail) -> PlexEpisode {
        PlexEpisode(
            id: detail.contentId,
            ratingKey: detail.contentId,
            title: detail.title,
            summary: detail.overview,
            index: detail.episodeNumber,
            parentIndex: detail.seasonNumber,
            durationMillis: detail.versions.first.map { $0.duration * 1000 } ?? detail.durationMillis,
            viewOffsetMillis: detail.userData?.positionSeconds.map { Int($0 * 1000) },
            viewCount: detail.played ? 1 : 0,
            thumbPath: detail.posterUrl ?? detail.backdropUrl,
            artPath: detail.backdropUrl,
            grandparentTitle: detail.seriesTitle,
            grandparentRatingKey: detail.seriesId,
            grandparentThumbPath: detail.seriesPosterUrl,
            parentTitle: detail.seasonNumber.map { "Season \($0)" },
            parentRatingKey: nil,
            librarySectionID: nil,
            partKey: nil,
            addedAt: detail.addedAt,
            versions: detail.versions.enumerated().map { Self.mediaVersion(index: $0.offset, version: $0.element) }
        )
    }

    private func episode(from episode: SiloEpisode, in context: SiloSeasonContext) -> PlexEpisode {
        let durationMillis = episode.runtime * 60_000
        return PlexEpisode(
            id: episode.contentId,
            ratingKey: episode.contentId,
            title: episode.title,
            summary: episode.overview,
            index: episode.episodeNumber,
            parentIndex: episode.seasonNumber,
            durationMillis: durationMillis,
            viewOffsetMillis: episode.userData?.positionSeconds.map { Int($0 * 1000) },
            viewCount: episode.userData?.played == true ? 1 : 0,
            thumbPath: episode.stillUrl,
            artPath: episode.stillUrl,
            grandparentTitle: context.seriesTitle,
            grandparentRatingKey: context.seriesID,
            grandparentThumbPath: nil,
            parentTitle: context.seasonTitle,
            parentRatingKey: context.seasonKey,
            librarySectionID: nil,
            partKey: nil,
            addedAt: nil,
            versions: (episode.files ?? []).enumerated().map { index, file in
                PlexMediaVersion(
                    mediaIndex: index,
                    id: index,
                    videoResolution: file.resolution,
                    bitrateKbps: nil,
                    container: file.container,
                    videoCodec: file.codecVideo,
                    audioCodec: nil,
                    partSizeBytes: file.fileSize,
                    durationMillis: durationMillis
                )
            }
        )
    }

    /// Version ids are positions: Silo file ids are opaque strings and never leave the provider.
    static func mediaVersion(index: Int, version: SiloFileVersion) -> PlexMediaVersion {
        PlexMediaVersion(
            mediaIndex: index,
            id: index,
            videoResolution: version.resolution,
            bitrateKbps: version.bitrate,
            container: version.container,
            videoCodec: version.codecVideo,
            audioCodec: version.codecAudio,
            partSizeBytes: version.fileSize,
            durationMillis: version.duration * 1000
        )
    }

    static func mediaVersion(index: Int, version: SiloWatchFileVersion) -> PlexMediaVersion {
        PlexMediaVersion(
            mediaIndex: index,
            id: index,
            videoResolution: version.resolution,
            bitrateKbps: version.bitrate / 1000,
            container: version.container,
            videoCodec: version.codecVideo,
            audioCodec: version.codecAudio,
            partSizeBytes: version.fileSize,
            durationMillis: version.durationSeconds * 1000
        )
    }
}

struct SiloSeasonContext {
    let seriesID: String
    let seriesTitle: String?
    let seasonKey: String?
    let seasonTitle: String
}

private extension String {
    var siloLibraryKind: PlexLibraryKind? {
        switch self {
        case "movies": return .movie
        case "tv": return .show
        default:       return nil
        }
    }
}

extension SiloCatalogItem {
    var durationMillis: Int? {
        durationSeconds.map { Int($0 * 1000) } ?? runtime.map { $0 * 60_000 }
    }

    var playCount: Int? {
        userState?.played == true ? 1 : sortMetrics?.playCount
    }

    var lastViewedAt: Date? {
        progressUpdatedAt ?? sortMetrics?.viewedAt.flatMap(SiloMediaProvider.parseDate)
    }
}

extension SiloItemDetail {
    var played: Bool { userState?.played ?? userData?.played ?? false }

    var durationMillis: Int? {
        durationSeconds.map { Int($0 * 1000) } ?? runtime.map { $0 * 60_000 }
    }

    var castMembers: [PlexCastMember] {
        cast.map { PlexCastMember(id: $0.order, name: $0.name, role: $0.character, thumbPath: $0.photoUrl) }
    }
}

extension SiloSubtitleTrack {
    func matches(_ signature: SiloSubtitleSignature) -> Bool {
        forced == signature.forced
            && hearingImpaired == signature.hearingImpaired
            && (signature.language.map { $0.caseInsensitiveCompare(language ?? "") == .orderedSame } ?? true)
            && (signature.codec.map { $0 == codec } ?? true)
            && (signature.source.map { ($0 == "external") == external } ?? true)
    }
}
