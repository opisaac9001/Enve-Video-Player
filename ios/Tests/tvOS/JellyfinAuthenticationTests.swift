import XCTest
@testable import EnvePlexTV

private final class JellyfinStubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            let (status, data) = try Self.handler!(request)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(
                url: request.url!, statusCode: status, httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@MainActor
final class JellyfinAuthenticationTests: XCTestCase {
    private func provider() -> JellyfinMediaProvider {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [JellyfinStubProtocol.self]
        return JellyfinMediaProvider(
            connection: ServerConnection(name: "Test", url: "http://jellyfin.test/base", type: .jellyfin),
            session: URLSession(configuration: configuration)
        )
    }

    private func removeToken(_ provider: JellyfinMediaProvider) {
        _ = try? KeychainHelper.shared.remove(provider.connection.tokenKey)
        JellyfinStubProtocol.handler = nil
    }

    nonisolated private static func body(_ request: URLRequest) throws -> [String: String] {
        if let data = request.httpBody {
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        }
        let stream = try XCTUnwrap(request.httpBodyStream)
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
    }

    func testPasswordSignInUsesModernAuthorizationForLibraryRequest() async throws {
        let provider = provider()
        defer { removeToken(provider) }
        JellyfinStubProtocol.handler = { request in
            switch request.url!.path {
            case "/base/Users/AuthenticateByName":
                XCTAssertEqual(request.httpMethod, "POST")
                let body = try Self.body(request)
                XCTAssertEqual(body["Username"], "alice")
                XCTAssertEqual(body["Pw"], " password ")
                return (200, Data(#"{"AccessToken":"session-token","User":{"Id":"user-1"}}"#.utf8))
            case "/base/Users/user-1/Views":
                XCTAssertTrue(request.value(forHTTPHeaderField: "Authorization")!.contains(#"Token="session-token""#))
                return (200, Data(#"{"Items":[]}"#.utf8))
            default:
                XCTFail("Unexpected endpoint")
                return (404, Data())
            }
        }
        try await provider.authenticate(username: " alice\n", password: " password ")
        try await provider.validate()
        XCTAssertEqual(provider.connection.userId, "user-1")
        XCTAssertFalse(ConnectionStore.shared.connections.contains { $0.id == provider.connectionId })
        let image = try XCTUnwrap(provider.imageURL(path: "movie|Primary", width: 200, height: 300))
        let query = URLComponents(url: image, resolvingAgainstBaseURL: false)!.queryItems!
        XCTAssertEqual(query.first { $0.name == "ApiKey" }?.value, "session-token")
        XCTAssertFalse(query.contains { $0.name == "api_key" })
    }

    func testPasswordlessAccountCanAuthenticate() async throws {
        let provider = provider()
        defer { removeToken(provider) }
        JellyfinStubProtocol.handler = { request in
            XCTAssertEqual(try Self.body(request)["Pw"], "")
            return (200, Data(#"{"AccessToken":"session-token","User":{"Id":"user-1"}}"#.utf8))
        }
        try await provider.authenticate(username: "alice", password: "")
        XCTAssertEqual(provider.connection.userId, "user-1")
    }

    func testAccessTokenIsSentInAuthorizationHeader() async throws {
        let provider = provider()
        defer { removeToken(provider) }
        JellyfinStubProtocol.handler = { request in
            XCTAssertEqual(request.url!.path, "/base/Users/Me")
            XCTAssertTrue(request.value(forHTTPHeaderField: "Authorization")!.contains(#"Token="personal-token""#))
            return (200, Data(#"{"Id":"user-1"}"#.utf8))
        }
        try await provider.authenticate(accessToken: " personal-token\n")
        XCTAssertEqual(provider.connection.userId, "user-1")
    }

    func testAccessTokenPreservesNetworkError() async throws {
        let provider = provider()
        defer { removeToken(provider) }
        JellyfinStubProtocol.handler = { _ in throw URLError(.cannotConnectToHost) }
        do {
            try await provider.authenticate(accessToken: "token")
            XCTFail("An unreachable server must fail")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .cannotConnectToHost)
        }
        XCTAssertNil(ConnectionStore.shared.token(for: provider.connection))
    }

    func testQuickConnectExchangesOriginalSecretAfterApproval() async throws {
        let provider = provider()
        defer { removeToken(provider) }
        JellyfinStubProtocol.handler = { request in
            switch request.url!.path {
            case "/base/QuickConnect/Initiate":
                XCTAssertEqual(request.httpMethod, "POST")
                return (200, Data(#"{"Code":"123456","Secret":"original-secret"}"#.utf8))
            case "/base/QuickConnect/Connect":
                XCTAssertEqual(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems?.first?.value, "original-secret")
                return (200, Data(#"{"Authenticated":true,"Secret":"original-secret","Code":"123456"}"#.utf8))
            case "/base/Users/AuthenticateWithQuickConnect":
                XCTAssertEqual(try Self.body(request), ["Secret": "original-secret"])
                return (200, Data(#"{"AccessToken":"quick-token","User":{"Id":"user-2"}}"#.utf8))
            default:
                XCTFail("Unexpected endpoint")
                return (404, Data())
            }
        }
        let result = try await provider.startQuickConnect()
        XCTAssertEqual(result.code, "123456")
        try await provider.pollQuickConnect(secret: result.secret)
        XCTAssertEqual(provider.connection.userId, "user-2")
        XCTAssertEqual(ConnectionStore.shared.token(for: provider.connection), "quick-token")
    }

    func testQuickConnectReportsExpiredCode() async throws {
        let provider = provider()
        defer { removeToken(provider) }
        JellyfinStubProtocol.handler = { _ in (404, Data()) }
        do {
            try await provider.pollQuickConnect(secret: "expired")
            XCTFail("An expired code must fail immediately")
        } catch JellyfinError.httpError(let status) {
            XCTAssertEqual(status, 404)
        }
        XCTAssertNil(ConnectionStore.shared.token(for: provider.connection))
    }

    func testCancelledQuickConnectDoesNotSaveToken() async throws {
        let provider = provider()
        defer { removeToken(provider) }
        JellyfinStubProtocol.handler = { _ in
            XCTFail("Cancelled sign-in must not make a request")
            return (500, Data())
        }
        let task = Task { try await provider.pollQuickConnect(secret: "cancelled") }
        task.cancel()
        do {
            try await task.value
            XCTFail("Cancellation must propagate")
        } catch is CancellationError {}
        XCTAssertNil(ConnectionStore.shared.token(for: provider.connection))
    }

    func testConnectionProbeDoesNotAddASource() async throws {
        let draft = ServerConnection(name: "Unsaved", url: "http://127.0.0.1:18096", type: .jellyfin, username: "fixture")
        let before = ConnectionStore.shared.connections
        let error = await SourceConnector.testSource(draft, auth: .password(""))
        XCTAssertNil(error)
        XCTAssertEqual(ConnectionStore.shared.connections, before)
        XCTAssertNil(ConnectionStore.shared.token(for: draft))
    }

    func testFailedEditPreservesOriginalConnectionAndToken() async throws {
        let store = ConnectionStore.shared
        let original = ServerConnection(name: "Original", url: "http://127.0.0.1:18096", type: .jellyfin,
                                        username: "fixture", userId: "fixture-user", isConnected: true)
        store.add(original, token: "original-token")
        defer { store.remove(original) }
        var draft = original
        draft.name = "Edited"
        let error = await SourceConnector.saveSource(draft, original: original, auth: .password("wrong"), onConnected: {
            XCTFail("A failed edit must not complete")
        })
        XCTAssertNotNil(error)
        XCTAssertEqual(store.connections.first { $0.id == original.id }, original)
        XCTAssertEqual(store.token(for: original), "original-token")
    }

    func testSavedSignInProbeLeavesStoredSourceUntouched() async throws {
        let store = ConnectionStore.shared
        let original = ServerConnection(name: "Original", url: "http://127.0.0.1:18096", type: .jellyfin,
                                        username: "fixture", userId: "fixture-user", isConnected: true)
        store.add(original, token: "fixture-token")
        defer { store.remove(original) }
        var draft = original
        draft.name = "Unsaved name"
        let error = await SourceConnector.testSource(draft, original: original, auth: .saved)
        XCTAssertNil(error)
        XCTAssertEqual(store.connections.first { $0.id == original.id }, original)
        XCTAssertEqual(store.token(for: original), "fixture-token")
    }

    func testSuccessfulEditPreservesSourceIdentityAndLibrarySelection() async throws {
        let store = ConnectionStore.shared
        let original = ServerConnection(name: "Original", url: "http://127.0.0.1:18097", type: .jellyfin,
                                        username: "fixture", userId: "old-user", isConnected: true,
                                        selectedLibraryIds: ["library-1"], rootPath: "/saved-path")
        store.add(original, token: "original-token")
        defer { store.remove(original) }
        let count = store.connections.count
        var draft = original
        draft.name = "Edited"
        draft.url = "http://127.0.0.1:18096"
        let error = await SourceConnector.saveSource(draft, original: original, auth: .password(""), onConnected: {})
        XCTAssertNil(error)
        let saved = try XCTUnwrap(store.connections.first { $0.id == original.id })
        XCTAssertEqual(store.connections.count, count)
        XCTAssertEqual(saved.id, original.id)
        XCTAssertEqual(saved.name, "Edited")
        XCTAssertEqual(saved.url, draft.url)
        XCTAssertEqual(saved.userId, "fixture-user")
        XCTAssertEqual(saved.selectedLibraryIds, original.selectedLibraryIds)
        XCTAssertEqual(saved.rootPath, original.rootPath)
        XCTAssertNotNil(saved.lastVerified)
        XCTAssertEqual(store.token(for: saved), "fixture-token")
    }

}
