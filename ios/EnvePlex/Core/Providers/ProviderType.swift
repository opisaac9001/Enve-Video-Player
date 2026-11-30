import Foundation

// Every backend the app can talk to. Library-style providers merge into
// Home/Libraries/Search; file-browser providers get the separate Files tab.
enum ProviderType: String, Codable, CaseIterable, Sendable {
    case plex
    case silo
    case jellyfin
    case emby
    case webdav
    case torbox
    case premiumize
    case local

    var isLibraryStyle: Bool {
        switch self {
        case .plex, .silo, .jellyfin, .emby, .local: return true
        case .webdav, .torbox, .premiumize:   return false
        }
    }

    var isFileBrowser: Bool { !isLibraryStyle }

    var displayName: String {
        switch self {
        case .plex:       return "Plex"
        case .silo:       return "Silo"
        case .jellyfin:   return "Jellyfin"
        case .emby:       return "Emby"
        case .webdav:     return "WebDAV"
        case .torbox:     return "TorBox"
        case .premiumize: return "Premiumize"
        case .local:      return "On This Device"
        }
    }

    var systemImage: String {
        switch self {
        case .plex:       return "play.tv"
        case .silo:       return "server.rack"
        case .jellyfin:   return "film"
        case .emby:       return "tv"
        case .webdav:     return "globe"
        case .torbox:     return "shippingbox"
        case .premiumize: return "cloud.fill"
        case .local:      return "folder"
        }
    }

    /// Brand logo in Assets.xcassets, when one exists. Providers without a
    /// dedicated logo (WebDAV, TorBox, Local) fall back to `systemImage`.
    var assetIconName: String? {
        switch self {
        case .plex:       return "PlexLogo"
        case .silo:       return "SiloLogo"
        case .jellyfin:   return "JellyfinLogo"
        case .emby:       return "EmbyLogo"
        case .premiumize: return "PremiumizeLogo"
        case .webdav, .torbox, .local: return nil
        }
    }
}
