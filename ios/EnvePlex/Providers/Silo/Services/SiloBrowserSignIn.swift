import AuthenticationServices
import CryptoKit
import Foundation

enum SiloOrigin {
    /// `scheme://host[:port]`, lower-cased, default port omitted, IPv6 bracketed: the server's `iss` form.
    static func serialize(_ base: String) -> String? {
        guard let components = URLComponents(string: base),
              let scheme = components.scheme?.lowercased(),
              var host = components.host?.lowercased(), !host.isEmpty
        else { return nil }
        if host.contains(":"), !host.hasPrefix("[") { host = "[\(host)]" }
        let defaultPort = scheme == "https" ? 443 : scheme == "http" ? 80 : nil
        if let port = components.port, port != defaultPort {
            return "\(scheme)://\(host):\(port)"
        }
        return "\(scheme)://\(host)"
    }
}

/// One native OAuth sign-in: PKCE S256, an opaque `app_state`, and the app-redirect checks.
struct SiloOAuthFlow: Sendable {
    static let callbackScheme = "org.siloserver.silo"

    let codeVerifier: String
    let state: String
    let issuer: String
    let serverID: String

    init?(serverBase: String, serverID: String) {
        guard let issuer = SiloOrigin.serialize(serverBase) else { return nil }
        self.init(codeVerifier: Self.randomToken(), state: Self.randomToken(), issuer: issuer, serverID: serverID)
    }

    init(codeVerifier: String, state: String, issuer: String, serverID: String) {
        self.codeVerifier = codeVerifier
        self.state = state
        self.issuer = issuer
        self.serverID = serverID
    }

    var codeChallenge: String {
        Self.base64URL(Data(SHA256.hash(data: Data(codeVerifier.utf8))))
    }

    func startURL(serverBase: String, nativeStartPath: String) -> URL? {
        guard var components = URLComponents(string: serverBase + nativeStartPath) else { return nil }
        components.queryItems = [
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "app_state", value: state)
        ]
        return components.url
    }

    /// Redirects that are malformed or come from another flow or server are discarded unredeemed.
    func authorizationCode(from callback: URL) throws -> String {
        guard let components = URLComponents(url: callback, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == Self.callbackScheme,
              (components.host ?? "").isEmpty, components.user == nil, components.port == nil,
              components.fragment == nil,
              components.path == "/auth/callback"
        else { throw SiloError.signInFromDifferentServer }
        let items = components.queryItems ?? []
        func single(_ name: String) throws -> String? {
            let values = items.filter { $0.name == name }
            guard values.count <= 1 else { throw SiloError.signInFromDifferentServer }
            return values.first.map { $0.value ?? "" }
        }
        let state = try single("state")
        let issuer = try single("iss")
        let server = try single("server")
        let code = try single("code")
        let error = try single("error")
        let link = try single("link")
        guard state == self.state, issuer == self.issuer, server == serverID else {
            throw SiloError.signInFromDifferentServer
        }
        guard link == nil else { throw SiloError.signInRejected("unexpected_link") }
        switch (code, error) {
        case (nil, let reason?):
            throw SiloError.signInRejected(reason.isEmpty ? "login_failed" : reason)
        case (let code?, nil) where !code.isEmpty:
            return code
        default:
            throw SiloError.signInRejected("login_failed")
        }
    }

    private static func randomToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

#if os(iOS)
/// Runs the system-browser leg of a native sign-in and returns the app redirect.
@MainActor
final class SiloBrowserSession {
    private var session: ASWebAuthenticationSession?

    func callback(
        for url: URL,
        presenter: ASWebAuthenticationPresentationContextProviding
    ) async throws -> URL {
        defer { session = nil }
        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: SiloOAuthFlow.callbackScheme
            ) { callbackURL, error in
                if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else if let error = error as? ASWebAuthenticationSessionError, error.code != .canceledLogin {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(throwing: SiloError.signInCancelled)
                }
            }
            session.presentationContextProvider = presenter
            self.session = session
            if !session.start() {
                continuation.resume(throwing: SiloError.signInCancelled)
            }
        }
    }
}
#endif
