import Foundation

// Decoded with `.convertFromSnakeCase`: properties are the camel-case /api/v2 member names.

struct SiloCollection<Item: Decodable>: Decodable {
    let items: [Item]
    let page: SiloPageInfo?
}

struct SiloPageInfo: Decodable, Sendable {
    let hasMore: Bool
    let nextCursor: String?
}

// MARK: - Auth

struct SiloAccount: Decodable, Sendable {
    let id: String
    let username: String
    let email: String
    let role: String
    let downloadAllowed: Bool
    let passwordChangeRequired: Bool
}

struct SiloTokenPair: Decodable {
    let accessToken: String
    let refreshToken: String
    let expiresIn: Int
    let user: SiloAccount
}

struct SiloRefreshedTokens: Decodable {
    let accessToken: String
    let refreshToken: String
    let expiresIn: Int
}

struct SiloAuthProviderList: Decodable {
    let items: [SiloAuthProvider]
    let passwordLogin: Bool
}

struct SiloAuthProvider: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let displayName: String
    let mode: String
    let isDefault: Bool
    let nativeStartPath: String?

    enum CodingKeys: String, CodingKey {
        case id, displayName, mode, nativeStartPath
        case isDefault = "default"
    }

    var offersNativeSignIn: Bool { mode == "oauth" && !(nativeStartPath ?? "").isEmpty }
}

struct SiloServerIdentity: Decodable {
    let serverId: String
}

struct SiloLoginBody: Encodable {
    let username: String
    let password: String
}

struct SiloRefreshBody: Encodable {
    let refreshToken: String
}

struct SiloOAuthCompleteBody: Encodable {
    let code: String
    let codeVerifier: String
}

// MARK: - Profiles

struct SiloProfile: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let isPrimary: Bool
    let hasPIN: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, isPrimary
        case hasPIN = "hasPin"
    }
}

struct SiloPINBody: Encodable {
    let pin: String
}

struct SiloProfileVerification: Decodable {
    let valid: Bool
    let profileToken: String?
}

// MARK: - Libraries

struct SiloLibrary: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let type: String
    let sortOrder: Int
    let posterUrl: String?
    let enabled: Bool?
    let lastScannedAt: Date?
}

// MARK: - Catalog

struct SiloCatalogBrowse: Decodable {
    let items: [SiloCatalogItem]
    let page: SiloPageInfo?
    let total: Int
    let windowCursor: String
}

struct SiloCatalogItem: Decodable, Hashable {
    let contentId: String
    let type: String
    let title: String
    let seriesId: String?
    let seriesTitle: String?
    let seasonNumber: Int?
    let episodeNumber: Int?
    let year: Int?
    let runtime: Int?
    let durationSeconds: Double?
    let positionSeconds: Double?
    let genres: [String]
    let studios: [String]?
    let contentRating: String?
    let overview: String?
    let posterUrl: String?
    let backdropUrl: String?
    let seriesPosterUrl: String?
    let releaseDate: String?
    let addedAt: Date?
    let progressUpdatedAt: Date?
    let ratingImdb: Double?
    let ratingTmdb: Double?
    let userState: SiloUserState?
    let sortMetrics: SiloSortMetrics?
}

struct SiloUserState: Decodable, Hashable {
    let played: Bool
    let watchedCount: Int?
    let unplayedCount: Int?
}

struct SiloSortMetrics: Decodable, Hashable {
    let playCount: Int?
    let viewedAt: String?
}

struct SiloCatalogFilters: Decodable {
    let genres: [String]
}

struct SiloSectionList: Decodable {
    let sections: [SiloSection]
}

struct SiloSection: Decodable {
    let id: String
    let sectionType: String
    let items: [SiloCatalogItem]
}

struct SiloItemDetail: Decodable {
    let contentId: String
    let type: String
    let title: String
    let year: Int?
    let overview: String?
    let runtime: Int?
    let durationSeconds: Double?
    let contentRating: String?
    let genres: [String]
    let ratingImdb: Double?
    let ratingTmdb: Double?
    let cast: [SiloCastCredit]
    let crew: [SiloCrewCredit]
    let studios: [String]?
    let posterUrl: String?
    let backdropUrl: String?
    let seriesPosterUrl: String?
    let seasonCount: Int?
    let episodeCount: Int?
    let seriesId: String?
    let seriesTitle: String?
    let seasonNumber: Int?
    let episodeNumber: Int?
    let releaseDate: String?
    let addedAt: Date?
    let userData: SiloWatchRollup?
    let userState: SiloUserState?
    let versions: [SiloFileVersion]
}

struct SiloWatchRollup: Decodable, Hashable {
    let played: Bool
    let positionSeconds: Double?
    let durationSeconds: Double?
    let watchedCount: Int
    let unplayedCount: Int
    let inProgressCount: Int
}

struct SiloCastCredit: Decodable, Hashable {
    let name: String
    let character: String
    let order: Int
    let photoUrl: String?
}

struct SiloCrewCredit: Decodable, Hashable {
    let name: String
    let job: String
}

/// Catalog-detail file version: `duration` is seconds, `bitrate` is kbps.
struct SiloFileVersion: Decodable, Hashable {
    let fileId: String
    let resolution: String
    let codecVideo: String
    let codecAudio: String
    let container: String
    let fileSize: Int64
    let duration: Int
    let bitrate: Int
}

struct SiloSeason: Decodable, Hashable {
    let contentId: String
    let seasonNumber: Int
    let title: String
    let episodeCount: Int
    let posterUrl: String?
    let userData: SiloWatchRollup?
}

struct SiloEpisode: Decodable, Hashable {
    let contentId: String
    let seasonNumber: Int
    let episodeNumber: Int
    let title: String
    let overview: String?
    let runtime: Int
    let stillUrl: String?
    let userData: SiloWatchRollup?
    let files: [SiloEpisodeFile]?
}

struct SiloEpisodeFile: Decodable, Hashable {
    let fileId: String
    let resolution: String?
    let codecVideo: String?
    let container: String?
    let fileSize: Int64
}

// MARK: - Watch detail

struct SiloWatchDetail: Decodable {
    let contentId: String
    let type: String
    let title: String
    let seriesId: String?
    let seriesTitle: String?
    let seasonNumber: Int?
    let episodeNumber: Int?
    let posterUrl: String?
    let userData: SiloWatchRollup?
    let effectiveSubtitleTrackSignature: SiloSubtitleSignature?
    let versions: [SiloWatchFileVersion]
}

struct SiloSubtitleSignature: Decodable {
    let language: String?
    let codec: String?
    let source: String?
    let forced: Bool
    let hearingImpaired: Bool
}

/// Watch-detail file version: `durationSeconds` is seconds, `bitrate` is bits per second.
struct SiloWatchFileVersion: Decodable {
    let fileId: String
    let resolution: String
    let codecVideo: String
    let codecAudio: String
    let container: String
    let fileSize: Int64
    let durationSeconds: Int
    let bitrate: Int
    let effectiveAudioTrackIndex: Int?
    let audioTracks: [SiloAudioTrack]?
    let subtitleTracks: [SiloSubtitleTrack]?
    let chapters: [SiloChapter]?
    let markerSegments: [SiloMarkerSegment]
}

struct SiloAudioTrack: Decodable {
    let language: String?
    let codec: String?
    let title: String?
    let embeddedTitle: String?
    let channels: Int?
    let isDefault: Bool

    enum CodingKeys: String, CodingKey {
        case language, codec, title, embeddedTitle, channels
        case isDefault = "default"
    }
}

struct SiloSubtitleTrack: Decodable {
    let language: String?
    let codec: String?
    let title: String?
    let embeddedTitle: String?
    let forced: Bool
    let external: Bool
    let hearingImpaired: Bool
    let isDefault: Bool

    enum CodingKeys: String, CodingKey {
        case language, codec, title, embeddedTitle, forced, external, hearingImpaired
        case isDefault = "default"
    }
}

struct SiloChapter: Decodable {
    let index: Int
    let title: String
    let startSeconds: Double
    let endSeconds: Double
    let thumbnailUrl: String?
}

struct SiloMarkerSegment: Decodable {
    let kind: String
    let startSeconds: Double
    let endSeconds: Double
}

// MARK: - Admin

struct SiloAdminStats: Decodable {
    let totalItems: Int
    let totalFiles: Int
    let totalUsers: Int
    let totalMovies: Int
    let totalShows: Int
    let activeStreams: Int
    let totalStorageBytes: Int64
}

struct SiloServerStatus: Decodable {
    let startedAt: Date
    let restartRequired: Bool
    let restartRequiredReason: String?
    let restartRequested: Bool
}

struct SiloPlaybackSession: Decodable, Identifiable, Hashable {
    var id: String { sessionId }
    let sessionId: String
    let username: String
    let profileName: String?
    let mediaTitle: String
    let mediaType: String
    let positionSeconds: Double
    let isPaused: Bool
    let playMethod: String
    let clientName: String?
}

struct SiloScanBody: Encodable {
    let libraryId: String
}

struct SiloServerRestartBody: Encodable {}
