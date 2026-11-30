import Foundation

// Foundation-only because the same snapshot model also builds for tvOS.
struct ContinueWatchingItem: Codable, Identifiable, Equatable {
    var id: String          // PlexHubItem.id, e.g. "movie-123"
    var ratingKey: String   // drives the enveplex://resume/<ratingKey> deep link
    var title: String
    var subtitle: String
    var progress: Double    // 0…1
    var imageFile: String?  // filename within the App Group container
}

enum SharedContinueWatchingStore {
    static let appGroup = "group.com.enveplex.shared"
    static let widgetKind = "EnvePlexContinueWatching"

    private static let itemsKey = "enveplex.widget.continueWatching"
    private static let accentKey = "enveplex.widget.accentHex"

    static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }

    static func imageURL(for file: String) -> URL? {
        containerURL?.appendingPathComponent(file)
    }

    static func load() -> [ContinueWatchingItem] {
        guard let data = defaults?.data(forKey: itemsKey),
              let items = try? JSONDecoder().decode([ContinueWatchingItem].self, from: data) else { return [] }
        return items
    }

    static func save(_ items: [ContinueWatchingItem]) {
        if let data = try? JSONEncoder().encode(items) { defaults?.set(data, forKey: itemsKey) }
    }

    /// The user's custom accent, mirrored into the App Group so the widget's
    /// palette matches the app. Falls back to brand ember when unset.
    static func saveAccentHex(_ hex: String?) {
        defaults?.set(hex, forKey: accentKey)
    }

    static func accentHex() -> String? {
        defaults?.string(forKey: accentKey)
    }
}
