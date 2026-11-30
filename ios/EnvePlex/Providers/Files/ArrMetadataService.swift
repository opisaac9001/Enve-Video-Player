import Foundation

@MainActor
final class ArrMetadataService {
    static let shared = ArrMetadataService()

    private let session = URLSession.makeMediaSession()

    private init() {}

    func search(query: String, year: Int?) async -> [MediaMetadataMatch] {
        async let movies = searchMovies(query: query, year: year)
        async let series = searchSeries(query: query)
        var seen = Set<String>()
        return (await movies + series).filter { seen.insert("\($0.kind.rawValue):\($0.id)").inserted }.prefix(30).map { $0 }
    }

    private func searchMovies(query: String, year: Int?) async -> [MediaMetadataMatch] {
        guard var components = URLComponents(string: "https://api.radarr.video/v1/search") else { return [] }
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "year", value: year.map(String.init) ?? "")
        ]
        guard let url = components.url, let objects = await jsonArray(url: url) else { return [] }
        return objects.compactMap { object in
            guard let id = integer(object, keys: ["TmdbId", "tmdbId"]),
                  let title = string(object, keys: ["Title", "title"]) else { return nil }
            return MediaMetadataMatch(
                id: "tmdb:\(id)",
                kind: .movie,
                title: title,
                year: integer(object, keys: ["Year", "year"]),
                summary: string(object, keys: ["Overview", "overview"]),
                posterURL: imageURL(object, coverType: "Poster"),
                backdropURL: imageURL(object, coverType: "Fanart"),
                genres: strings(object, keys: ["Genres", "genres"]),
                studio: nil,
                audienceRating: tmdbRating(object),
                source: "Radarr · TMDB"
            )
        }
    }

    private func searchSeries(query: String) async -> [MediaMetadataMatch] {
        guard var components = URLComponents(string: "https://skyhook.sonarr.tv/v1/tvdb/search/en/") else { return [] }
        components.queryItems = [URLQueryItem(name: "term", value: query)]
        guard let url = components.url, let objects = await jsonArray(url: url) else { return [] }
        return objects.compactMap { object in
            guard let id = integer(object, keys: ["tvdbId"]),
                  let title = string(object, keys: ["title"]) else { return nil }
            let firstAired = string(object, keys: ["firstAired"])
            let rating = (object["rating"] as? [String: Any])?["value"]
            return MediaMetadataMatch(
                id: "tvdb:\(id)",
                kind: .series,
                title: title,
                year: firstAired.flatMap { Int($0.prefix(4)) },
                summary: string(object, keys: ["overview"]),
                posterURL: imageURL(object, coverType: "Poster"),
                backdropURL: imageURL(object, coverType: "Fanart"),
                genres: strings(object, keys: ["genres"]),
                studio: string(object, keys: ["network", "originalNetwork"]),
                audienceRating: number(rating),
                source: "Sonarr · TVDB"
            )
        }
    }

    private func jsonArray(url: URL) async -> [[String: Any]]? {
        var request = URLRequest(url: url)
        request.setValue("EnveVideo/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
    }

    private func string(_ object: [String: Any], keys: [String]) -> String? {
        keys.compactMap { object[$0] as? String }.first { !$0.isEmpty }
    }

    private func integer(_ object: [String: Any], keys: [String]) -> Int? {
        for key in keys {
            if let value = object[key] as? Int { return value }
            if let value = object[key] as? NSNumber { return value.intValue }
        }
        return nil
    }

    private func strings(_ object: [String: Any], keys: [String]) -> [String] {
        for key in keys {
            if let value = object[key] as? [String] { return value }
        }
        return []
    }

    private func imageURL(_ object: [String: Any], coverType: String) -> String? {
        let images = (object["Images"] ?? object["images"]) as? [[String: Any]]
        return images?.first {
            let type = ($0["CoverType"] ?? $0["coverType"]) as? String
            return type?.caseInsensitiveCompare(coverType) == .orderedSame
        }.flatMap { ($0["Url"] ?? $0["url"]) as? String }
    }

    private func tmdbRating(_ object: [String: Any]) -> Double? {
        let ratings = (object["Ratings"] ?? object["ratings"]) as? [[String: Any]]
        let rating = ratings?.first {
            let origin = ($0["Origin"] ?? $0["origin"]) as? String
            return origin?.caseInsensitiveCompare("Tmdb") == .orderedSame
        }
        return number(rating?["Value"] ?? rating?["value"])
    }

    private func number(_ value: Any?) -> Double? {
        if let value = value as? Double { return value }
        if let value = value as? NSNumber { return value.doubleValue }
        if let value = value as? String { return Double(value) }
        return nil
    }
}
