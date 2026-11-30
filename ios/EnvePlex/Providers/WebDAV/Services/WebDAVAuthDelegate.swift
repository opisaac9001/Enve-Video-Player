import Foundation

// Answers Basic/Digest auth challenges and accepts self-signed certs on
// local-network hosts (same policy as InsecureSessionDelegate, reused via
// NetworkHostUtils). Ported from Enve's ProviderWebDAVAuthDelegate.
final class WebDAVAuthDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let credential: URLCredential?

    init(username: String, password: String) {
        self.credential = username.isEmpty ? nil : URLCredential(user: username, password: password, persistence: .forSession)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let method = challenge.protectionSpace.authenticationMethod
        if (method == NSURLAuthenticationMethodHTTPBasic || method == NSURLAuthenticationMethodHTTPDigest),
           let credential {
            completionHandler(.useCredential, credential)
        } else if method == NSURLAuthenticationMethodServerTrust,
                  let trust = challenge.protectionSpace.serverTrust,
                  NetworkHostUtils.isLocalNetworkHost(challenge.protectionSpace.host) {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}
