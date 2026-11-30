import Foundation

struct SiloProblem: Decodable, Sendable {
    let type: String
    let title: String
    let status: Int
    let detail: String
    let errors: [SiloProblemError]?

    // The final path segment of `type` is the stable problem identifier.
    var code: String {
        let withoutQuery = type.split(separator: "?").first.map(String.init) ?? type
        let withoutFragment = withoutQuery.split(separator: "#").first.map(String.init) ?? withoutQuery
        return withoutFragment.split(separator: "/").last.map(String.init) ?? withoutFragment
    }
}

struct SiloProblemError: Decodable, Sendable {
    let location: String
    let code: String
    let detail: String
}

enum SiloError: LocalizedError {
    case invalidURL
    case invalidCredentials
    case sessionExpired
    case missingProfile
    case invalidPIN
    case profileUnverified
    case pinLocked(retryAfter: Int?)
    case rateLimited(retryAfter: Int?)
    case serviceUnavailable(retryAfter: Int?)
    case passwordChangeRequired
    case playbackUnavailable(String)
    case playbackSessionEnded
    case noPlayableVersion
    case signInUnavailable
    case signInCancelled
    case signInRejected(String)
    case signInFromDifferentServer
    case problem(SiloProblem)
    case httpError(Int)
    case decodingError(Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL:                 return "Invalid Silo server URL."
        case .invalidCredentials:         return "Incorrect username or password."
        case .sessionExpired:             return "Your Silo session expired. Sign in again in Settings → Sources & Servers."
        case .missingProfile:             return "No Silo profile is available for this account."
        case .invalidPIN:                 return "Incorrect profile PIN."
        case .profileUnverified:          return "This profile requires PIN verification. Re-select the profile in Settings → Sources & Servers."
        case .pinLocked(let seconds):     return "Too many incorrect PINs. \(Self.retryPhrase(seconds))"
        case .rateLimited(let seconds):   return "Too many requests to Silo. \(Self.retryPhrase(seconds))"
        case .serviceUnavailable(let s):  return "Silo is temporarily unavailable. \(Self.retryPhrase(s))"
        case .passwordChangeRequired:     return "This Silo account has a temporary password. Change it on the Silo web app, then sign in again."
        case .playbackUnavailable(let m): return m.isEmpty ? "Silo can't play this item on this device." : m
        case .playbackSessionEnded:       return "Playback was ended on the Silo server."
        case .noPlayableVersion:          return "This item does not have a playable file version."
        case .signInUnavailable:          return "This Silo server doesn't offer single sign-on for apps."
        case .signInCancelled:            return "Sign-in was cancelled."
        case .signInRejected(let reason): return "Silo refused the sign-in (\(reason))."
        case .signInFromDifferentServer:  return "This sign-in came back from a different server. Nothing was signed in."
        case .problem(let problem):       return problem.detail.isEmpty ? problem.title : problem.detail
        case .httpError(let c):           return "Silo server error (HTTP \(c))."
        case .decodingError:              return "Unexpected response from Silo."
        }
    }

    private static func retryPhrase(_ seconds: Int?) -> String {
        guard let seconds, seconds > 0 else { return "Try again shortly." }
        let minutes = (seconds + 59) / 60
        return minutes > 1 ? "Try again in \(minutes) minutes." : "Try again in a minute."
    }
}
