#if canImport(ActivityKit)
import ActivityKit
import Foundation

// Shared between the app (which starts/updates/ends the activity) and the widget
// extension (which renders the lock-screen + Dynamic Island UI). ActivityKit is
// unavailable on tvOS, so the whole file compiles away there via canImport.
nonisolated struct NowShowingAttributes: ActivityAttributes {
    nonisolated struct ContentState: Codable, Hashable {
        var progress: Double        // 0…1
        var isPlaying: Bool
        var remainingSeconds: Int   // seconds left in the item
        // Artwork is written to the App Group container by the manager; the
        // widget reads it as a file. Carried in state so the glyph fallback can
        // swap to art the moment it lands.
        var imageFile: String?
    }

    var title: String
    var subtitle: String
    var ratingKey: String  // deep link back into the app
}
#endif
