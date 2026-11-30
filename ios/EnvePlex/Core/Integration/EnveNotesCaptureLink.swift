import Foundation

enum EnveNotesCaptureLink {
    static func url(item: PlexPlayable, timestampMillis: Int) -> URL {
        var components = URLComponents()
        components.scheme = "enve-notes"
        components.host = "capture"
        components.queryItems = [
            URLQueryItem(name: "title", value: "\(item.displayTitle) — Scene note"),
            URLQueryItem(name: "tags", value: "video,scene"),
            URLQueryItem(name: "app", value: "video"),
            URLQueryItem(name: "type", value: "scene"),
            URLQueryItem(name: "provider", value: "Enve Video"),
            URLQueryItem(name: "externalID", value: item.ratingKey),
            URLQueryItem(name: "sourceTitle", value: item.displayTitle),
            URLQueryItem(name: "timestamp", value: String(Double(timestampMillis) / 1000)),
        ]
        return components.url!
    }
}
