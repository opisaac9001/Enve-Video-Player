import SwiftUI

// Manual server backends addable on tvOS (Plex is its own PIN tile). Each maps to
// a ProviderType and carries the small bits of per-backend UI the form needs.
enum TVBackend: String, CaseIterable, Identifiable {
    case jellyfin, emby, silo, webdav, torbox, premiumize

    var id: String { rawValue }
    var providerType: ProviderType {
        switch self {
        case .jellyfin: return .jellyfin
        case .emby:     return .emby
        case .silo:     return .silo
        case .webdav:   return .webdav
        case .torbox:   return .torbox
        case .premiumize: return .premiumize
        }
    }
    var displayName: String { providerType.displayName }
    var systemImage: String { providerType.systemImage }

    /// Fixed endpoint for hosted backends; nil means the user types a URL.
    var presetURL: String? {
        switch self {
        case .torbox:     return "https://webdav.torbox.app"
        case .premiumize: return "https://www.premiumize.me"
        default:          return nil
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
        self == .premiumize ? "API Key / PIN" : "Password"
    }
    var tokenLabel: String {
        switch self {
        case .jellyfin, .emby: return "Access Token"
        case .premiumize:      return "API Key / PIN"
        default:               return "API Token"
        }
    }

    var supportsQuickConnect: Bool { self == .jellyfin }
    var supportsToken: Bool { self == .webdav || self == .premiumize || self == .jellyfin || self == .emby }
    var defaultsToToken: Bool { self == .premiumize }
}

struct AddSourceView_tvOS: View {
    @State private var auth = AuthViewModel.shared

    private let columns = [GridItem(.adaptive(minimum: 360), spacing: 40)]
    private let visibleBackends: [TVBackend] = [.jellyfin, .emby, .silo, .webdav, .torbox, .premiumize]

    var body: some View {
        ZStack {
            DynamicBackground_tvOS()
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header

                    LazyVGrid(columns: columns, spacing: 40) {
                        Button {
                            Task { await auth.startSignIn() }
                        } label: {
                            sourceTile(
                                title: "Plex",
                                subtitle: "PIN sign-in",
                                providerType: .plex
                            )
                        }
                            .buttonStyle(.card)

                        ForEach(visibleBackends) { backend in
                            NavigationLink {
                                ServerLoginForm_tvOS(backend: backend)
                            } label: {
                                sourceTile(
                                    title: backend.displayName,
                                    subtitle: sourceSubtitle(for: backend),
                                    providerType: backend.providerType
                                )
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(.top, 12)
                }
                .padding(70)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a Source")
                .font(.hearthDisplay(56))
            Text("Connect a media server or storage source.")
                .font(.title3)
                .foregroundStyle(.secondary)
            Text("Media servers appear in Home, Libraries, and Search. Storage sources appear in Files.")
                .font(.callout)
                .foregroundStyle(.secondary.opacity(0.9))
        }
    }

    private func sourceTile(title: String, subtitle: String, providerType: ProviderType) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.white.opacity(0.08))
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(.white.opacity(0.06), lineWidth: 1)
                }

            VStack(alignment: .leading, spacing: 20) {
                ZStack {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(providerTint(for: providerType).opacity(0.16))
                        .frame(width: 82, height: 82)
                    providerIcon(for: providerType, size: 40)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(title)
                        .font(.system(size: 28, weight: .semibold))
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Spacer(minLength: 0)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 360, height: 220)
    }

    private func sourceSubtitle(for backend: TVBackend) -> String {
        switch backend {
        case .jellyfin: return "Password, token, Quick Connect"
        case .emby: return "Password or token"
        case .silo: return "Server account"
        case .webdav: return "URL and access token"
        case .torbox: return "Hosted WebDAV"
        case .premiumize: return "Customer ID and API key"
        }
    }

    private func providerIcon(for type: ProviderType, size: CGFloat) -> some View {
        Image(systemName: type.systemImage)
            .font(.system(size: size * 0.72, weight: .medium))
            .foregroundStyle(providerTint(for: type))
            .frame(width: size, height: size)
    }

    private func providerTint(for type: ProviderType) -> Color {
        switch type {
        case .plex: return Color(red: 0.96, green: 0.57, blue: 0.10)
        case .silo: return Color(red: 0.18, green: 0.62, blue: 0.72)
        case .jellyfin: return Color(red: 0.47, green: 0.36, blue: 0.78)
        case .emby: return Color(red: 0.32, green: 0.71, blue: 0.36)
        case .premiumize: return Color(red: 0.90, green: 0.18, blue: 0.18)
        case .torbox: return Color(red: 0.20, green: 0.55, blue: 0.95)
        case .webdav: return Color(red: 0.30, green: 0.64, blue: 0.78)
        case .local: return Color(red: 0.25, green: 0.55, blue: 0.95)
        }
    }
}
