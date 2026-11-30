import Foundation

// Accepts self-signed TLS on local-network hosts (RFC 1918, .local/.lan, loopback).
// Required for home servers (Plex direct, etc.) that use self-signed certs.
// This is an acknowledged risk for same-LAN connections only.
final class InsecureSessionDelegate: NSObject, URLSessionDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let serverTrust = challenge.protectionSpace.serverTrust,
              NetworkHostUtils.isLocalNetworkHost(challenge.protectionSpace.host)
        else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: serverTrust))
    }
}

enum NetworkHostUtils {
    nonisolated static func isLocalNetworkHost(_ host: String) -> Bool {
        if host == "localhost" || host == "127.0.0.1" || host == "::1" { return true }
        if host.hasSuffix(".local") || host.hasSuffix(".lan") { return true }
        if isRFC1918(host) { return true }
        return false
    }

    private nonisolated static func isRFC1918(_ host: String) -> Bool {
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        if parts[0] == 10 { return true }
        if parts[0] == 172, (16...31).contains(parts[1]) { return true }
        if parts[0] == 192, parts[1] == 168 { return true }
        return false
    }
}

extension URLSession {
    // `waitsForConnectivity` defaults off: metadata/API sessions must fail fast
    // when a server is unreachable so the UI can surface an error and a retry.
    // With it on, an unreachable host ignores `timeoutIntervalForRequest` and
    // hangs until `timeoutIntervalForResource` (a permanent-looking spinner).
    static func makeMediaSession(
        timeoutRequest: TimeInterval = 20,
        timeoutResource: TimeInterval = 300,
        waitsForConnectivity: Bool = false
    ) -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeoutRequest
        config.timeoutIntervalForResource = timeoutResource
        config.waitsForConnectivity = waitsForConnectivity
        return URLSession(configuration: config, delegate: InsecureSessionDelegate(), delegateQueue: nil)
    }
}
