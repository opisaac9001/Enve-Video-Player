import Foundation

enum PlexError: LocalizedError {
    case invalidURL
    case invalidToken
    case serverUnreachable
    case networkError(Error)
    case decodingError(Error)
    case pinExpired
    case authenticationFailed
    case unknownStatusCode(Int)
    case httpError(code: Int, body: String?)

    var errorDescription: String? {
        switch self {
        case .invalidURL:               return "Invalid server URL."
        case .invalidToken:             return "Invalid or expired authentication token."
        case .serverUnreachable:        return "Cannot reach the Plex server."
        case .networkError(let e):      return "Network error: \(e.localizedDescription)"
        case .decodingError(let e):     return "Failed to decode response: \(e.localizedDescription)"
        case .pinExpired:               return "Sign-in PIN expired. Please try again."
        case .authenticationFailed:     return "Authentication failed."
        case .unknownStatusCode(let c): return "Unexpected HTTP status \(c)."
        case .httpError(let c, let b):
            if let b, !b.isEmpty {
                let snippet = b.trimmingCharacters(in: .whitespacesAndNewlines)
                return "Plex returned HTTP \(c): \(snippet.count > 200 ? String(snippet.prefix(200)) + "…" : snippet)"
            }
            return "Plex returned HTTP \(c)."
        }
    }
}
