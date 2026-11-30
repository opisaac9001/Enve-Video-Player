import Foundation

enum JellyfinError: LocalizedError {
    case invalidURL
    case unauthorized
    case notAuthenticated
    case tokenNotUserScoped
    case httpError(Int)
    case decodingError(Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL:         return "Invalid server URL."
        case .unauthorized:       return "Incorrect username or password."
        case .notAuthenticated:   return "Not signed in."
        case .tokenNotUserScoped: return "That token isn't tied to a user. Use a personal access token (from your account), or sign in with a username and password."
        case .httpError(let c):   return "Server error (HTTP \(c))."
        case .decodingError:      return "Unexpected response from server."
        }
    }
}
