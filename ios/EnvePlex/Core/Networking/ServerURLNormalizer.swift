import Foundation

enum ServerURLNormalizer {

    /// Normalise `rawURL` for the given provider. Returns `nil` only if the input
    /// is empty or fundamentally malformed.
    static func normalize(rawURL: String, providerType: ProviderType) -> URL? {
        URL(string: normalizedString(rawURL: rawURL, providerType: providerType) ?? "")
    }

    /// The normalised absolute string, or `nil` for empty input. Most call sites
    /// want the string (ServerConnection.url stores a String).
    static func normalizedString(rawURL: String, providerType: ProviderType) -> String? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return stripTrailingSlashes(ensureScheme(trimmed, providerType: providerType))
    }

    /// If the user already supplied `http://`/`https://`, that wins; otherwise
    /// infer per-provider.
    private static func ensureScheme(_ raw: String, providerType: ProviderType) -> String {
        let lower = raw.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return raw }
        return inferDefaultScheme(for: raw, providerType: providerType) + raw
    }

    /// Per-provider scheme defaults:
    /// - Jellyfin / Emby — `:8920` → https; `:8096` → http; else network-locality.
    /// - All others — network-locality (local → http, remote → https).
    private static func inferDefaultScheme(for raw: String, providerType: ProviderType) -> String {
        switch providerType {
        case .jellyfin, .emby:
            if raw.contains(":8920") { return "https://" }
            if raw.contains(":8096") { return "http://" }
            return isLikelyLocalHost(raw) ? "http://" : "https://"
        default:
            return isLikelyLocalHost(raw) ? "http://" : "https://"
        }
    }

    private static func stripTrailingSlashes(_ str: String) -> String {
        var result = str
        while result.hasSuffix("/") { result.removeLast() }
        return result
    }

    /// Conservative RFC 1918 / `.local` / loopback detector.
    private static func isLikelyLocalHost(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        if lower.hasPrefix("localhost") || lower.contains("://localhost") { return true }
        if lower.hasPrefix("127.") || lower.contains("://127.") { return true }
        if lower.hasSuffix(".local") || lower.hasSuffix(".lan") { return true }
        if lower.contains(".local:") || lower.contains(".lan:") { return true }
        if lower.hasPrefix("10.") || lower.contains("://10.") { return true }
        if lower.hasPrefix("192.168.") || lower.contains("://192.168.") { return true }
        if lower.hasPrefix("172.") || lower.contains("://172.") {
            let token = lower
                .replacingOccurrences(of: "https://", with: "")
                .replacingOccurrences(of: "http://", with: "")
            let parts = token.split(separator: ".")
            if parts.count >= 2, let second = Int(parts[1]), (16...31).contains(second) {
                return true
            }
        }
        return false
    }
}
