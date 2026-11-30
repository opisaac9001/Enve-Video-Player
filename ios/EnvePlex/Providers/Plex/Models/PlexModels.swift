import Foundation

// MARK: - Server & Connection

struct PlexServer: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let uri: String
    let owned: Bool
    let accessToken: String
    let connections: [PlexConnection]

    var sortedConnections: [PlexConnection] {
        connections.sorted { a, b in
            if a.local != b.local { return a.local }
            if a.isPlexDirect != b.isPlexDirect { return !a.isPlexDirect }
            return false
        }
    }
}

struct PlexConnection: Codable, Hashable {
    let uri: String
    let local: Bool
    let relay: Bool?
    let `protocol`: String?
    let address: String?
    let port: Int?

    var isSecure: Bool { uri.hasPrefix("https://") || `protocol` == "https" }
    var isPlexDirect: Bool { uri.contains("plex.direct") }
    var isRelay: Bool { relay == true }
}

// MARK: - Libraries

struct PlexLibrary: Identifiable, Hashable {
    let id: String
    let title: String
    let kind: PlexLibraryKind
    let updatedAt: Date?
    let artPath: String?
    let thumbPath: String?
    let itemCount: Int?
}

enum PlexLibraryKind: String, CaseIterable {
    case movie
    case show
    case music
    case photo

    var isVideo: Bool { self == .movie || self == .show }

    var displayName: String {
        switch self {
        case .movie: return "Movies"
        case .show:  return "TV Shows"
        case .music: return "Music"
        case .photo: return "Photos"
        }
    }

    var plexTypeCode: String {
        switch self {
        case .movie: return "1"
        case .show:  return "2"
        case .music: return "9"
        case .photo: return "13"
        }
    }

    var systemImage: String {
        switch self {
        case .movie: return "film"
        case .show:  return "tv"
        case .music: return "music.note"
        case .photo: return "photo"
        }
    }
}

// MARK: - Home user

struct PlexHomeUser: Identifiable, Hashable {
    let id: String
    let uuid: String?
    let title: String
    let thumb: String?
    let isManaged: Bool
    let isAdmin: Bool
    let hasPin: Bool
    let isGuest: Bool
}

// MARK: - Hub items (on deck, recently added)

enum PlexHubItem: Identifiable, Hashable {
    case movie(PlexMovie)
    case episode(PlexEpisode)
    case show(PlexShow)
    case album(PlexAlbum)

    var id: String {
        switch self {
        case .movie(let m):   return "movie-\(m.id)"
        case .episode(let e): return "ep-\(e.id)"
        case .show(let s):    return "show-\(s.id)"
        case .album(let a):   return "album-\(a.id)"
        }
    }

    var title: String {
        switch self {
        case .movie(let m):   return m.title
        case .episode(let e): return e.grandparentTitle ?? e.title
        case .show(let s):    return s.title
        case .album(let a):   return a.title
        }
    }

    var subtitle: String? {
        switch self {
        case .movie(let m):   return m.year.map(String.init)
        case .episode(let e):
            let label = e.seasonEpisodeLabel
            return label.isEmpty ? e.title : "\(label) · \(e.title)"
        case .show:           return nil
        case .album(let a):   return a.parentTitle
        }
    }

    /// Owning library section, when the source reports one. Albums don't carry it.
    var librarySectionID: String? {
        switch self {
        case .movie(let m):   return m.librarySectionID
        case .episode(let e): return e.librarySectionID
        case .show(let s):    return s.librarySectionID
        case .album:          return nil
        }
    }

    var thumbnailKey: String? {
        switch self {
        case .movie(let m):   return m.thumbPath ?? m.artPath
        case .episode(let e): return e.grandparentThumbPath ?? e.thumbPath ?? e.artPath
        case .show(let s):    return s.thumbPath ?? s.artPath
        case .album(let a):   return a.thumbPath
        }
    }

    /// Landscape-art key, preferred for wide "Continue Watching" cards.
    var wideArtKey: String? {
        switch self {
        case .movie(let m):   return m.artPath ?? m.thumbPath
        case .episode(let e): return e.thumbPath ?? e.artPath ?? e.grandparentThumbPath
        case .show(let s):    return s.artPath ?? s.thumbPath
        case .album(let a):   return a.thumbPath
        }
    }

    var progressFraction: Double? {
        switch self {
        case .movie(let m):
            guard let off = m.viewOffsetMillis, let dur = m.durationMillis, dur > 0 else { return nil }
            return min(1, Double(off) / Double(dur))
        case .episode(let e):
            guard let off = e.viewOffsetMillis, let dur = e.durationMillis, dur > 0 else { return nil }
            return min(1, Double(off) / Double(dur))
        case .show, .album:
            return nil
        }
    }

    var ratingKey: String {
        switch self {
        case .movie(let m):   return m.ratingKey
        case .episode(let e): return e.ratingKey
        case .show(let s):    return s.ratingKey
        case .album(let a):   return a.ratingKey
        }
    }

    var libraryItemRatingKey: String {
        switch self {
        case .movie(let m):   return m.ratingKey
        case .episode(let e): return e.grandparentRatingKey ?? e.ratingKey
        case .show(let s):    return s.ratingKey
        case .album(let a):   return a.ratingKey
        }
    }

    var addedAt: Date? {
        switch self {
        case .movie(let m):   return m.addedAt
        case .episode(let e): return e.addedAt
        case .show(let s):    return s.addedAt
        case .album(let a):   return a.addedAt
        }
    }

    var isWatched: Bool {
        switch self {
        case .movie(let m):   return m.isWatched
        case .episode(let e): return e.isWatched
        case .show(let s):    return s.isWatched
        case .album:          return false
        }
    }

    var year: Int? {
        switch self {
        case .movie(let m): return m.year
        case .show(let s):  return s.year
        case .album(let a): return a.year
        case .episode:      return nil
        }
    }

    var genres: [String] {
        switch self {
        case .movie(let m): return m.genres
        case .show(let s):  return s.genres
        case .episode, .album: return []
        }
    }

    // When the item was last played — drives chronological Continue Watching.
    var lastViewedAt: Date? {
        switch self {
        case .movie(let m):   return m.lastViewedAt
        case .episode(let e): return e.lastViewedAt
        case .show(let s):    return s.lastViewedAt
        case .album:          return nil
        }
    }
}

// MARK: - Sort

enum PlexLibrarySort: String, CaseIterable, Identifiable {
    case title, year, originallyAvailableAt, lastEpisodeAired
    case addedAt, lastViewedAt, rating, unviewedLeafCount, duration

    var id: String { rawValue }

    var plexFieldKey: String {
        switch self {
        case .title:                 return "titleSort"
        case .year:                  return "year"
        case .originallyAvailableAt: return "originallyAvailableAt"
        case .lastEpisodeAired:      return "episode.originallyAvailableAt"
        case .addedAt:               return "addedAt"
        case .lastViewedAt:          return "lastViewedAt"
        case .rating:                return "rating"
        case .unviewedLeafCount:     return "unviewedLeafCount"
        case .duration:              return "duration"
        }
    }

    var displayName: String {
        switch self {
        case .title:                 return "Title"
        case .year:                  return "Year"
        case .originallyAvailableAt: return "Release Date"
        case .lastEpisodeAired:      return "Newest Episode"
        case .addedAt:               return "Date Added"
        case .lastViewedAt:          return "Last Viewed"
        case .rating:                return "Rating"
        case .unviewedLeafCount:     return "Unplayed Count"
        case .duration:              return "Duration"
        }
    }

    var defaultDirection: PlexSortDirection {
        switch self {
        case .title: return .ascending
        default:     return .descending
        }
    }

    static func options(for kind: PlexLibraryKind) -> [PlexLibrarySort] {
        switch kind {
        case .movie:
            return [.title, .originallyAvailableAt, .year, .addedAt, .lastViewedAt, .rating, .duration]
        case .show:
            return [.title, .year, .lastEpisodeAired, .addedAt, .lastViewedAt, .rating, .unviewedLeafCount]
        case .music, .photo:
            return [.title, .addedAt]
        }
    }
}

enum PlexSortDirection: String, CaseIterable {
    case ascending, descending

    var plexSuffix: String { self == .ascending ? "asc" : "desc" }
    var symbol: String { self == .ascending ? "arrow.up" : "arrow.down" }
}

// MARK: - Video quality

enum PlexVideoQuality: String, CaseIterable, Identifiable, Codable {
    case auto, ultra, high, medium, low, minimum

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto:    return "Auto"
        case .ultra:   return "Original / 1080p 12 Mbps"
        case .high:    return "1080p · 8 Mbps"
        case .medium:  return "720p · 4 Mbps"
        case .low:     return "480p · 1.5 Mbps"
        case .minimum: return "320p · 0.7 Mbps"
        }
    }

    var shortLabel: String {
        switch self {
        case .auto:    return "Auto"
        case .ultra:   return "Original"
        case .high:    return "1080p"
        case .medium:  return "720p"
        case .low:     return "480p"
        case .minimum: return "320p"
        }
    }

    var maxBitrateKbps: Int {
        switch self {
        case .auto:    return 20_000
        case .ultra:   return 12_000
        case .high:    return 8_000
        case .medium:  return 4_000
        case .low:     return 1_500
        case .minimum: return 720
        }
    }

    var videoResolution: String {
        switch self {
        case .auto, .ultra, .high: return "1920x1080"
        case .medium:              return "1280x720"
        case .low:                 return "854x480"
        case .minimum:             return "568x320"
        }
    }
}

// MARK: - Response DTOs

struct PlexMediaContainerEnvelope<Item: Decodable>: Decodable {
    let MediaContainer: Container
    struct Container: Decodable {
        let Metadata: [Item]?
        let size: Int?
        let totalSize: Int?
    }
}

struct PlexDirectoryEnvelope: Decodable {
    let MediaContainer: Container
    struct Container: Decodable {
        let Directory: [PlexDirectoryDTO]?
        let size: Int?
        let totalSize: Int?
    }
}

struct PlexDirectoryDTO: Decodable {
    let key: String?
    let title: String?
    let type: String?
    let updatedAt: Int?
    let art: String?
    let thumb: String?
    let count: Int?
}

struct PlexHubsSearchEnvelope: Decodable {
    let MediaContainer: Container
    struct Container: Decodable { let Hub: [Hub]? }
    struct Hub: Decodable {
        let type: String?
        let title: String?
        let Metadata: [PlexMetadataDTO]?
    }
}

struct PlexMetadataDTO: Decodable {
    let ratingKey: String?
    let key: String?
    let librarySectionID: Int?
    let type: String?
    let title: String?
    let summary: String?
    let year: Int?
    let index: Int?
    let parentIndex: Int?
    let parentRatingKey: String?
    let parentTitle: String?
    let parentThumb: String?
    let grandparentRatingKey: String?
    let grandparentTitle: String?
    let grandparentThumb: String?
    let thumb: String?
    let art: String?
    let duration: Int?
    let viewOffset: Int?
    let viewCount: Int?
    let childCount: Int?
    let leafCount: Int?
    let viewedLeafCount: Int?
    let addedAt: Int?
    let lastViewedAt: Int?
    let updatedAt: Int?
    let studio: String?
    let contentRating: String?
    let rating: Double?
    let audienceRating: Double?
    let originallyAvailableAt: String?
    let Media: [PlexMediaDTO]?
    let Marker: [PlexMarkerDTO]?
    let Chapter: [PlexChapterDTO]?
    let Genre: [PlexTagDTO]?
    let Director: [PlexTagDTO]?
    let Writer: [PlexTagDTO]?
    let Role: [PlexTagDTO]?
}

struct PlexMediaDTO: Decodable {
    let id: Int?
    let duration: Int?
    let videoCodec: String?
    let audioCodec: String?
    let container: String?
    let videoResolution: String?
    let bitrate: Int?
    let width: Int?
    let height: Int?
    let Part: [PlexPartDTO]?
}

struct PlexPartDTO: Decodable {
    let id: Int?
    let key: String?
    let file: String?
    let duration: Int?
    let container: String?
    let size: Int64?
    let indexes: String?
    let Stream: [PlexStreamDTO]?
}

struct PlexStreamDTO: Decodable {
    let id: Int?
    let streamType: Int?
    let `default`: Bool?
    let selected: Bool?
    let language: String?
    let languageCode: String?
    let displayTitle: String?
    let extendedDisplayTitle: String?
    let title: String?
    let codec: String?
    let channels: Int?
    let forced: Bool?
    // External (sidecar) subtitle streams carry a `key` like "/library/streams/<id>";
    // embedded streams don't. `format` is the on-disk subtitle format when present.
    let key: String?
    let format: String?
}

struct PlexMarkerDTO: Decodable {
    let id: Int?
    let type: String?
    let startTimeOffset: Int?
    let endTimeOffset: Int?
}

struct PlexChapterDTO: Decodable {
    let id: Int?
    let index: Int?
    let tag: String?
    let startTimeOffset: Int?
    let endTimeOffset: Int?
    let thumb: String?
}

struct PlexTagDTO: Decodable {
    let id: Int?
    let tag: String?
    let role: String?
    let thumb: String?
}

struct PlexGenre: Hashable, Identifiable {
    let key: String
    let title: String
    var id: String { key }
}
