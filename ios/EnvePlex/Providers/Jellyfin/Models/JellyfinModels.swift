import Foundation

// Jellyfin/Emby share this API shape. Only the fields the video surface needs.

struct JFAuthResponse: Decodable {
    let AccessToken: String
    let User: JFUser
    struct JFUser: Decodable { let Id: String }
}

// An entry from GET /Users. An Emby admin API key has no user context, so the
// API-key connect flow lists these and plays as the chosen profile.
struct JFUserSummary: Decodable, Identifiable {
    let Id: String
    let Name: String?
    var id: String { Id }
}

struct JFItemsResponse: Decodable {
    let Items: [JFItem]?
    let TotalRecordCount: Int?
}

struct JFUserData: Decodable {
    let PlaybackPositionTicks: Int64?
    let PlayCount: Int?
    let Played: Bool?
    let LastPlayedDate: String?
    let UnplayedItemCount: Int?
}

struct JFChapter: Decodable {
    let Name: String?
    let StartPositionTicks: Int64?
}

struct JFMediaSegment: Decodable {
    let StartTicks: Int64?
    let EndTicks: Int64?
    let segmentType: String?

    enum CodingKeys: String, CodingKey {
        case segmentType = "Type"
        case StartTicks, EndTicks
    }
}

struct JFMediaSegmentsResponse: Decodable {
    let Items: [JFMediaSegment]?
}

struct JFMediaStream: Decodable {
    let streamType: String?        // "Audio" | "Subtitle" | "Video"
    let Index: Int?
    let Language: String?
    let DisplayTitle: String?
    let Codec: String?
    let IsDefault: Bool?
    let IsForced: Bool?
    let IsExternal: Bool?          // subtitle lives as a sidecar file, not embedded
    let Height: Int?

    enum CodingKeys: String, CodingKey {
        case streamType = "Type"
        case Index, Language, DisplayTitle, Codec, IsDefault, IsForced, IsExternal, Height
    }
}

struct JFMediaSource: Decodable {
    let Id: String?
    let Name: String?
    let Container: String?
    let Bitrate: Int?
    let MediaStreams: [JFMediaStream]?
    let DefaultAudioStreamIndex: Int?
    let DefaultSubtitleStreamIndex: Int?
    // Populated only by the PlaybackInfo negotiation response.
    let TranscodingUrl: String?
    let DirectStreamUrl: String?
    let RequiredHttpHeaders: [String: String]?
}

// Response of POST /Items/{id}/PlaybackInfo — the server resolves DirectStream vs
// Transcoding for the given DeviceProfile and returns the URL to hit.
struct JFPlaybackInfoResponse: Decodable {
    let PlaySessionId: String?
    let MediaSources: [JFMediaSource]?
}

struct JFTrickplayInfo: Decodable {
    let Width: Int?
    let Height: Int?
    let TileWidth: Int?
    let TileHeight: Int?
    let ThumbnailCount: Int?
    let Interval: Int?
}

// The Trickplay field is `{mediaSourceId: {width: info}}` on current servers but
// has shipped as a flat `{width: info}` map — accept both, never fail item decode.
struct JFTrickplay: Decodable {
    let bySource: [String: [String: JFTrickplayInfo]]

    init(from decoder: Decoder) throws {
        if let nested = try? [String: [String: JFTrickplayInfo]](from: decoder) {
            bySource = nested
        } else if let flat = try? [String: JFTrickplayInfo](from: decoder) {
            bySource = ["": flat]
        } else {
            bySource = [:]
        }
    }
}

struct JFItem: Decodable {
    let Id: String
    let Name: String?
    let itemType: String?          // "Movie" | "Series" | "Season" | "Episode"
    let CollectionType: String?    // on Views: "movies" | "tvshows"
    let Overview: String?
    let ProductionYear: Int?
    let RunTimeTicks: Int64?
    let IndexNumber: Int?
    let ParentIndexNumber: Int?
    let SeriesId: String?
    let SeriesName: String?
    let SeasonId: String?
    let SeasonName: String?
    let ParentId: String?
    let ChildCount: Int?
    let RecursiveItemCount: Int?
    let OfficialRating: String?
    let CommunityRating: Double?
    let Genres: [String]?
    let Studios: [JFNamed]?
    let People: [JFPerson]?
    let UserData: JFUserData?
    let MediaSources: [JFMediaSource]?
    let MediaStreams: [JFMediaStream]?
    let ImageTags: [String: String]?
    let BackdropImageTags: [String]?
    let DateCreated: String?
    let Trickplay: JFTrickplay?
    let Chapters: [JFChapter]?

    enum CodingKeys: String, CodingKey {
        case itemType = "Type"
        case Id, Name, CollectionType, Overview, ProductionYear, RunTimeTicks
        case IndexNumber, ParentIndexNumber, SeriesId, SeriesName, SeasonId
        case SeasonName, ParentId, ChildCount, RecursiveItemCount, OfficialRating
        case CommunityRating, Genres, Studios, People, UserData, MediaSources
        case MediaStreams, ImageTags, BackdropImageTags, DateCreated, Trickplay, Chapters
    }
}

struct JFNamed: Decodable { let Name: String? }

struct JFPerson: Decodable {
    let Id: String?
    let Name: String?
    let Role: String?
    let personType: String?        // "Actor" | "Director" | "Writer"

    enum CodingKeys: String, CodingKey {
        case personType = "Type"
        case Id, Name, Role
    }
}
