import Foundation

// MARK: - Video

struct PlexMovie: Identifiable, Hashable {
    let id: String
    let ratingKey: String
    let title: String
    let year: Int?
    let summary: String?
    let contentRating: String?
    let studio: String?
    let audienceRating: Double?
    let criticRating: Double?
    let durationMillis: Int?
    let viewOffsetMillis: Int?
    let viewCount: Int?
    let thumbPath: String?
    let artPath: String?
    let partKey: String?
    let addedAt: Date?
    let genres: [String]
    let directors: [String]
    let writers: [String]
    let cast: [PlexCastMember]
    let originallyAvailableAt: String?
    let versions: [PlexMediaVersion]
    let librarySectionID: String?
    var lastViewedAt: Date? = nil

    var hasResume: Bool {
        guard let off = viewOffsetMillis, let dur = durationMillis, dur > 0 else { return false }
        return off > 60_000 && Double(off) < Double(dur) * 0.95
    }

    var isWatched: Bool { (viewCount ?? 0) > 0 }
}

struct PlexShow: Identifiable, Hashable {
    let id: String
    let ratingKey: String
    let title: String
    let year: Int?
    let summary: String?
    let contentRating: String?
    let audienceRating: Double?
    let criticRating: Double?
    let thumbPath: String?
    let artPath: String?
    let childCount: Int?
    let leafCount: Int?
    let viewedLeafCount: Int?
    let addedAt: Date?
    let genres: [String]
    let studio: String?
    let librarySectionID: String?
    var lastViewedAt: Date? = nil

    var unwatchedCount: Int? {
        guard let leaf = leafCount, let viewed = viewedLeafCount else { return nil }
        return leaf - viewed
    }

    var isWatched: Bool {
        guard let leaf = leafCount, leaf > 0, let viewed = viewedLeafCount else { return false }
        return viewed >= leaf
    }
}

struct PlexSeason: Identifiable, Hashable {
    let id: String
    let ratingKey: String
    let title: String
    let index: Int?
    let leafCount: Int?
    let viewedLeafCount: Int?
    let thumbPath: String?
    let artPath: String?
    let parentRatingKey: String?
    let parentTitle: String?

    var unwatchedCount: Int? {
        guard let leaf = leafCount, let viewed = viewedLeafCount else { return nil }
        return leaf - viewed
    }
}

struct PlexEpisode: Identifiable, Hashable {
    let id: String
    let ratingKey: String
    let title: String
    let summary: String?
    let index: Int?
    let parentIndex: Int?
    let durationMillis: Int?
    let viewOffsetMillis: Int?
    let viewCount: Int?
    let thumbPath: String?
    let artPath: String?
    let grandparentTitle: String?
    let grandparentRatingKey: String?
    let grandparentThumbPath: String?
    let parentTitle: String?
    let parentRatingKey: String?
    let librarySectionID: String?
    let partKey: String?
    let addedAt: Date?
    let versions: [PlexMediaVersion]
    var lastViewedAt: Date? = nil

    var hasResume: Bool {
        guard let off = viewOffsetMillis, let dur = durationMillis, dur > 0 else { return false }
        return off > 60_000 && Double(off) < Double(dur) * 0.95
    }

    var isWatched: Bool { (viewCount ?? 0) > 0 }

    var seasonEpisodeLabel: String {
        let s = parentIndex.map { String(format: "S%02d", $0) } ?? ""
        let e = index.map { String(format: "E%02d", $0) } ?? ""
        return [s, e].filter { !$0.isEmpty }.joined()
    }
}

// MARK: - Music

struct PlexArtist: Identifiable, Hashable {
    let id: String
    let ratingKey: String
    let title: String
    let summary: String?
    let thumbPath: String?
    let artPath: String?
    let childCount: Int?
    let addedAt: Date?
    let genres: [String]
}

struct PlexAlbum: Identifiable, Hashable {
    let id: String
    let ratingKey: String
    let title: String
    let parentTitle: String?
    let year: Int?
    let thumbPath: String?
    let leafCount: Int?
    let addedAt: Date?
}

struct PlexTrack: Identifiable, Hashable {
    let id: String
    let ratingKey: String
    let title: String
    let index: Int?
    let durationMillis: Int?
    let thumbPath: String?
    let partKey: String?
    let grandparentTitle: String?
    let parentTitle: String?
    let viewCount: Int?
}

// MARK: - Shared detail models

struct PlexCastMember: Identifiable, Hashable {
    let id: Int
    let name: String
    let role: String?
    let thumbPath: String?
}

struct PlexMediaVersion: Identifiable, Hashable {
    let mediaIndex: Int
    let id: Int
    let videoResolution: String?
    let bitrateKbps: Int?
    let container: String?
    let videoCodec: String?
    let audioCodec: String?
    let partSizeBytes: Int64?
    let durationMillis: Int?

    var displayLabel: String {
        var parts: [String] = []
        if let res = videoResolution, !res.isEmpty { parts.append(res.uppercased()) }
        if let c = container?.uppercased(), !c.isEmpty { parts.append(c) }
        if let kbps = bitrateKbps { parts.append(formatBitrate(kbps: kbps)) }
        return parts.isEmpty ? "Version \(mediaIndex + 1)" : parts.joined(separator: " · ")
    }

    var isOfflineCompatible: Bool {
        guard let raw = container?.lowercased() else { return false }
        let parts = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let supported: Set<String> = ["mp4", "m4v", "mov", "3gp", "3gpp"]
        return parts.contains { supported.contains($0) }
    }

    private func formatBitrate(kbps: Int) -> String {
        kbps >= 1000 ? String(format: "%.1f Mbps", Double(kbps) / 1000) : "\(kbps) kbps"
    }
}

// MARK: - Playback tracks & markers

struct PlexVideoTrack: Identifiable, Hashable {
    let id: Int
    let kind: Kind
    let isDefault: Bool
    let isSelected: Bool
    let language: String?
    let languageCode: String?
    let displayTitle: String
    let codec: String?
    let isForced: Bool

    enum Kind: Int {
        case audio = 2
        case subtitle = 3
    }

    static let subtitlesOffID = 0
}

struct PlexMarker: Hashable {
    let kind: Kind
    let startMillis: Int
    let endMillis: Int

    enum Kind: String {
        case intro, credits, commercial
    }
}

struct PlexChapter: Hashable, Identifiable {
    let id: Int
    let index: Int
    let title: String
    let startMillis: Int
    let endMillis: Int
    let thumbPath: String?
}

// Jellyfin/Emby tiled trickplay index for scrubber thumbnails. `sheetURLPattern`
// carries an "{index}" placeholder for the sheet number.
struct PlexTrickplayInfo {
    let sheetURLPattern: String
    let width: Int
    let height: Int
    let tileWidth: Int
    let tileHeight: Int
    let thumbnailCount: Int
    let intervalMillis: Int
}

struct PlexMediaTracks {
    let partID: Int?
    let audioTracks: [PlexVideoTrack]
    let subtitleTracks: [PlexVideoTrack]
    let bifPartID: Int?
}

struct PlexFullMetadata {
    let ratingKey: String
    var mediaPartID: Int?
    var audioTracks: [PlexVideoTrack]
    var subtitleTracks: [PlexVideoTrack]
    let markers: [PlexMarker]
    let chapters: [PlexChapter]
    let viewCount: Int
    let viewOffsetMillis: Int
    let durationMillis: Int
    let nextEpisode: PlexEpisode?
    let genres: [String]
    let directors: [String]
    let writers: [String]
    let cast: [PlexCastMember]
    let studio: String?
    let contentRating: String?
    let audienceRating: Double?
    let criticRating: Double?
    let versions: [PlexMediaVersion]
    var bifPartID: Int?
    var trickplay: PlexTrickplayInfo? = nil
    var previousEpisode: PlexEpisode? = nil
    var mediaTracksByIndex: [Int: PlexMediaTracks] = [:]

    func selectingVersion(_ mediaIndex: Int) -> PlexFullMetadata {
        guard let tracks = mediaTracksByIndex[mediaIndex] else { return self }
        var metadata = self
        metadata.mediaPartID = tracks.partID
        metadata.audioTracks = tracks.audioTracks
        metadata.subtitleTracks = tracks.subtitleTracks
        metadata.bifPartID = tracks.bifPartID
        return metadata
    }
}

// MARK: - Playable item

enum PlexPlayable: Identifiable, Equatable {
    case movie(PlexMovie)
    case episode(PlexEpisode)

    var id: String {
        switch self {
        case .movie(let m):   return "m-\(m.id)"
        case .episode(let e): return "e-\(e.id)"
        }
    }

    var ratingKey: String {
        switch self {
        case .movie(let m):   return m.ratingKey
        case .episode(let e): return e.ratingKey
        }
    }

    var partKey: String? {
        switch self {
        case .movie(let m):   return m.partKey
        case .episode(let e): return e.partKey
        }
    }

    var displayTitle: String {
        switch self {
        case .movie(let m): return m.title
        case .episode(let e):
            if let show = e.grandparentTitle {
                let label = e.seasonEpisodeLabel
                return label.isEmpty ? "\(show) — \(e.title)" : "\(show) · \(label) — \(e.title)"
            }
            return e.title
        }
    }

    var resumeMillis: Int {
        switch self {
        case .movie(let m):   return m.viewOffsetMillis ?? 0
        case .episode(let e): return e.viewOffsetMillis ?? 0
        }
    }

    var durationMillis: Int {
        switch self {
        case .movie(let m):   return m.durationMillis ?? 0
        case .episode(let e): return e.durationMillis ?? 0
        }
    }

    var thumbPath: String? {
        switch self {
        case .movie(let m):   return m.thumbPath
        case .episode(let e): return e.grandparentThumbPath ?? e.thumbPath
        }
    }

    var librarySectionID: String? {
        switch self {
        case .movie(let m):   return m.librarySectionID
        case .episode(let e): return e.librarySectionID
        }
    }

    var libraryItemRatingKey: String {
        switch self {
        case .movie(let m):   return m.ratingKey
        case .episode(let e): return e.grandparentRatingKey ?? e.ratingKey
        }
    }
}
