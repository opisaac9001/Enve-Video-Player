import Foundation

enum ConnectURLScheme: String, CaseIterable, Identifiable {
    case https = "https://"
    case http  = "http://"

    var id: String { rawValue }
    var displayName: String { rawValue == "https://" ? "HTTPS" : "HTTP" }

    func resolvedURL(from raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard !trimmed.isEmpty else { return "" }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return trimmed
        }
        return rawValue + trimmed
    }
}

enum WebDAVPreset: String, CaseIterable, Identifiable {
    case generic    = "Generic"
    case torbox     = "TorBox"
    case premiumize = "Premiumize"

    var id: String { rawValue }

    var resolvedURL: String? {
        switch self {
        case .generic:    return nil
        case .torbox:     return "https://webdav.torbox.app"
        case .premiumize: return "https://www.premiumize.me"
        }
    }

    var suggestedName: String? {
        switch self {
        case .generic:    return nil
        case .torbox:     return "TorBox"
        case .premiumize: return "Premiumize"
        }
    }

    var usernameLabel: String {
        switch self {
        case .premiumize: return "Customer ID"
        case .torbox:     return "Email"
        default:          return "Username"
        }
    }

    var passwordLabel: String {
        switch self {
        case .premiumize: return "API Key / PIN"
        default:          return "Password"
        }
    }

    var helperText: String {
        switch self {
        case .generic:
            return "Connect to any WebDAV-compatible server using a URL and either credentials or a token."
        case .torbox:
            return "Uses TorBox's hosted WebDAV endpoint over HTTPS."
        case .premiumize:
            return "Uses your Premiumize API key to browse your cloud files."
        }
    }

    var preferredAuthMethod: WebDAVAuthMethod {
        self == .premiumize ? .token : .usernamePassword
    }
}

enum WebDAVAuthMethod: String, CaseIterable {
    case usernamePassword = "Username & Password"
    case token            = "Token / API Key"
}

enum EmbyAuthMethod: String, CaseIterable, Identifiable {
    case password = "password"
    case apiKey = "apiKey"
    case connect = "connect"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .password: return "Password"
        case .apiKey:   return "API Key"
        case .connect:  return "Emby Connect"
        }
    }
}


enum JellyfinAuthMethod: String, CaseIterable, Identifiable {
    case password = "password"
    case quickConnect = "quickConnect"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .password:     return "Password"
        case .quickConnect: return "Quick Connect"
        }
    }
}
