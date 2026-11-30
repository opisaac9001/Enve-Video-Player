import Foundation

enum WebDAVError: LocalizedError {
    case invalidURL
    case unauthorized
    case httpError(Int)
    case emptyResponse
    case parseFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL:     return "Invalid server URL."
        case .unauthorized:   return "Incorrect username or password."
        case .httpError(let c): return "Server error (HTTP \(c))."
        case .emptyResponse:  return "Server returned an empty response. WebDAV may not be enabled."
        case .parseFailed:    return "Couldn't parse the server's directory listing."
        }
    }
}
