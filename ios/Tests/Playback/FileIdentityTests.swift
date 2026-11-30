import XCTest
@testable import EnvePlex

@MainActor
final class FileIdentityTests: XCTestCase {
    private let connectionID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    private let originalURL = "https://cdn.example.test/original.mp4"
    private let rotatedURL = "https://cdn.example.test/rotated.mp4"
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var store: FilePlaybackStore!

    override func setUp() async throws {
        suiteName = "FileIdentityTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        store = FilePlaybackStore(defaults: defaults)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        store = nil
        defaults = nil
        suiteName = nil
    }

    func testFirstAssociationRetainsLegacyKeyAndProgress() {
        let legacyKey = "file-\(connectionID.uuidString)-40670f871cc0c4"
        store.update(connectionID: connectionID, ratingKey: legacyKey,
            positionMillis: 35_000, durationMillis: 90_000)

        let keys = store.ratingKeys(connectionID: connectionID, nodes: [node(url: originalURL)])

        XCTAssertEqual(keys, [legacyKey])
        XCTAssertEqual(store.snapshot(connectionID: connectionID)[keys[0]]?.positionMillis, 35_000)
    }

    func testRotatedLinkKeepsCanonicalKey() {
        let first = store.ratingKeys(connectionID: connectionID, nodes: [node(url: originalURL)])
        let rotated = store.ratingKeys(connectionID: connectionID, nodes: [node(url: rotatedURL)])

        XCTAssertEqual(rotated, first)
    }

    func testAssociationsAreScopedToConnection() {
        let otherConnection = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        _ = store.ratingKeys(connectionID: connectionID, nodes: [node(url: originalURL)])
        let otherNode = node(url: rotatedURL, connectionID: otherConnection)

        let keys = store.ratingKeys(connectionID: otherConnection, nodes: [otherNode])

        XCTAssertEqual(keys, ["file-\(otherConnection.uuidString)-c2399883deefc9de"])
    }

    func testMissingOrEmptyProviderIDRetainsURLBasedIdentity() {
        let nodes = [node(url: originalURL, providerID: nil), node(url: rotatedURL, providerID: "")]

        let keys = store.ratingKeys(connectionID: connectionID, nodes: nodes)

        XCTAssertEqual(keys, [
            "file-\(connectionID.uuidString)-40670f871cc0c4",
            "file-\(connectionID.uuidString)-c2399883deefc9de"
        ])
        XCTAssertNil(defaults.object(forKey: "enveplex.filePlayback.identities.\(connectionID.uuidString)"))
    }

    func testAssociationsSurviveStoreRecreation() {
        let first = store.ratingKeys(connectionID: connectionID, nodes: [node(url: originalURL)])
        let relaunched = FilePlaybackStore(defaults: defaults)

        XCTAssertEqual(relaunched.ratingKeys(connectionID: connectionID, nodes: [node(url: rotatedURL)]), first)
    }

    func testBatchKeepsDistinctFilesSeparateAndPreservesOrder() {
        let first = store.ratingKeys(connectionID: connectionID, nodes: [
            node(url: originalURL, providerID: "file-a"),
            node(url: rotatedURL, providerID: "file-b")
        ])
        let second = store.ratingKeys(connectionID: connectionID, nodes: [
            node(url: originalURL, providerID: "file-b"),
            node(url: rotatedURL, providerID: "file-a")
        ])

        XCTAssertEqual(second, Array(first.reversed()))
    }

    func testRemovingConnectionClearsOnlyItsAssociations() {
        let otherConnection = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        _ = store.ratingKeys(connectionID: connectionID, nodes: [node(url: originalURL)])
        let otherKeys = store.ratingKeys(connectionID: otherConnection,
            nodes: [node(url: originalURL, connectionID: otherConnection)])
        store.removeConnection(connectionID)

        XCTAssertEqual(store.ratingKeys(connectionID: connectionID, nodes: [node(url: rotatedURL)]),
            ["file-\(connectionID.uuidString)-c2399883deefc9de"])
        XCTAssertEqual(store.ratingKeys(connectionID: otherConnection,
            nodes: [node(url: rotatedURL, connectionID: otherConnection)]), otherKeys)
    }

    private func node(url: String, providerID: String? = "stable-file", connectionID: UUID? = nil) -> RemoteNode {
        RemoteNode(connectionId: connectionID ?? self.connectionID, id: url, name: "Fixture.mp4",
            isDirectory: false, size: nil, modifiedDate: nil, mimeType: nil, stableProviderID: providerID)
    }
}
