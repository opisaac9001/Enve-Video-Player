import Foundation

// Threaded through detail views and the player so they talk to the source an
// item actually came from.
@MainActor
struct MediaContext {
    let provider: MediaProvider

    static func forItemID(_ id: String, in home: HomeViewModel) -> MediaContext? {
        guard let provider = home.provider(forItemID: id) else { return nil }
        return MediaContext(provider: provider)
    }

    static func forProvider(_ provider: MediaProvider) -> MediaContext {
        MediaContext(provider: provider)
    }
}
