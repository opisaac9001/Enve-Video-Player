import Foundation

// Emby shares Jellyfin's API surface. The only behavioural difference is the
// base path: some Emby deployments live under "/emby". Everything else is
// inherited unchanged.
@MainActor
final class EmbyMediaProvider: JellyfinMediaProvider {
    override func normalizedBase() -> String {
        var s = connection.url.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasSuffix("/") { s.removeLast() }
        if !s.hasSuffix("/emby") { s += "/emby" }
        return s
    }
}
