import XCTest
@testable import EnvePlex

@MainActor
final class PlexCredentialTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var keychain: KeychainHelper!

    override func setUp() async throws {
        suiteName = "PlexCredentialTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        keychain = KeychainHelper(service: suiteName)
    }

    override func tearDown() async throws {
        for key in ["plexUserToken", "plexActiveProfileToken", "plexServerToken"] {
            _ = try keychain.remove(key)
        }
        defaults.removePersistentDomain(forName: suiteName)
        keychain = nil
        defaults = nil
        suiteName = nil
    }

    func testSavingServerKeepsCredentialOutOfPreferences() throws {
        let store = PlexAuthStore(defaults: defaults, keychain: keychain)
        let server = fixture(token: "fixture-server-token")
        store.saveServer(server)

        XCTAssertEqual(keychain.get("plexServerToken"), server.accessToken)
        XCTAssertEqual(store.loadServer(), server)
        let stored = try persistedServer()
        XCTAssertEqual(stored.accessToken, "")
        XCTAssertEqual(stored.id, server.id)
        XCTAssertEqual(stored.connections, server.connections)
    }

    func testStartupMigratesLegacyCredentialWithoutLoadingServer() throws {
        defaults.set(try JSONEncoder().encode(fixture(token: "fixture-legacy-token")), forKey: "plexServerBlob")

        _ = PlexAuthStore(defaults: defaults, keychain: keychain)

        XCTAssertEqual(keychain.get("plexServerToken"), "fixture-legacy-token")
        XCTAssertEqual(try persistedServer().accessToken, "")
    }

    func testMigrationPreservesCurrentServerCredential() throws {
        defaults.set(try JSONEncoder().encode(fixture(token: "fixture-owner-token")), forKey: "plexServerBlob")
        keychain.set("fixture-profile-server-token", key: "plexServerToken")

        let store = PlexAuthStore(defaults: defaults, keychain: keychain)

        XCTAssertEqual(store.loadServer()?.accessToken, "fixture-profile-server-token")
        XCTAssertEqual(try persistedServer().accessToken, "")
    }

    func testMigrationDoesNotRestoreOwnerCredentialOverActiveProfile() throws {
        defaults.set(try JSONEncoder().encode(fixture(token: "fixture-owner-token")), forKey: "plexServerBlob")
        keychain.set("fixture-profile-token", key: "plexActiveProfileToken")

        let store = PlexAuthStore(defaults: defaults, keychain: keychain)

        XCTAssertNil(keychain.get("plexServerToken"))
        XCTAssertEqual(store.loadServer()?.accessToken, "fixture-profile-token")
        XCTAssertEqual(store.tokenForServerRequests(), "fixture-profile-token")
        XCTAssertEqual(try persistedServer().accessToken, "")
    }

    func testLoadedServerUsesCurrentKeychainCredential() {
        let store = PlexAuthStore(defaults: defaults, keychain: keychain)
        store.saveServer(fixture(token: "fixture-first-token"))
        store.saveServerAccessToken("fixture-second-token")

        XCTAssertEqual(store.loadServer()?.accessToken, "fixture-second-token")
    }

    func testRemovingMigratedCredentialCannotRestoreItFromPreferences() throws {
        defaults.set(try JSONEncoder().encode(fixture(token: "fixture-legacy-token")), forKey: "plexServerBlob")
        let store = PlexAuthStore(defaults: defaults, keychain: keychain)
        store.removeServerAccessToken()

        let relaunched = PlexAuthStore(defaults: defaults, keychain: keychain)

        XCTAssertNil(relaunched.loadServerAccessToken())
        XCTAssertEqual(relaunched.loadServer()?.accessToken, "")
    }

    func testSignOutClearsServerMetadataAndEveryCredential() {
        let store = PlexAuthStore(defaults: defaults, keychain: keychain)
        store.saveToken("fixture-account-token")
        store.saveActiveProfileToken("fixture-profile-token")
        store.saveServer(fixture(token: "fixture-server-token"))
        store.clearAll()

        let relaunched = PlexAuthStore(defaults: defaults, keychain: keychain)

        XCTAssertNil(relaunched.loadServer())
        XCTAssertNil(relaunched.loadToken())
        XCTAssertNil(relaunched.loadActiveProfileToken())
        XCTAssertNil(relaunched.loadServerAccessToken())
        XCTAssertNil(defaults.data(forKey: "plexServerBlob"))
    }

    private func persistedServer() throws -> PlexServer {
        let data = try XCTUnwrap(defaults.data(forKey: "plexServerBlob"))
        return try JSONDecoder().decode(PlexServer.self, from: data)
    }

    private func fixture(token: String) -> PlexServer {
        PlexServer(
            id: "fixture-server",
            name: "Fixture Server",
            uri: "https://media.example.test:32400",
            owned: true,
            accessToken: token,
            connections: [PlexConnection(
                uri: "https://media.example.test:32400", local: false,
                relay: false, protocol: "https", address: "media.example.test", port: 32400
            )]
        )
    }
}
