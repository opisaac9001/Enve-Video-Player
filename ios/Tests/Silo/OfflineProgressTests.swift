import XCTest
@testable import EnvePlex

@MainActor
final class OfflineProgressTests: XCTestCase {
    private func identity(profile: String = "profile") -> OfflineProgressIdentity {
        OfflineProgressIdentity(connectionId: UUID(uuidString: "12345678-1234-1234-1234-123456789012")!,
            serverOrigin: "https://fixture.invalid", accountId: "account", profileId: profile, installationId: "installation")
    }

    func testQueueSurvivesRestartAndFailedReplay() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("queue.json")
        let event = OfflinePlaybackProgress(identity: identity(), ratingKey: "movie", positionMillis: 42_000,
            durationMillis: 100_000, updatedAt: Date(timeIntervalSince1970: 1000))
        try OfflineProgressStore(url: url).enqueue(event)
        let restored = OfflineProgressStore(url: url)
        XCTAssertEqual(restored.entries, [event])
        await restored.flush { _ in throw URLError(.notConnectedToInternet) }
        XCTAssertEqual(OfflineProgressStore(url: url).entries, [event])
    }

    func testAcknowledgementCannotRemoveNewerObservationOrOtherProfile() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = OfflineProgressStore(url: root.appendingPathComponent("queue.json"))
        let first = OfflinePlaybackProgress(identity: identity(), ratingKey: "movie", positionMillis: 20_000,
            durationMillis: 100_000, updatedAt: Date(timeIntervalSince1970: 1000))
        let next = OfflinePlaybackProgress(identity: identity(), ratingKey: "movie", positionMillis: 10_000,
            durationMillis: 100_000, updatedAt: Date(timeIntervalSince1970: 1001))
        let other = OfflinePlaybackProgress(identity: identity(profile: "other"), ratingKey: "movie", positionMillis: 30_000,
            durationMillis: 100_000)
        try store.enqueue(first)
        try store.enqueue(other)
        await store.flush { events in
            if events.first?.identity == first.identity {
                try store.enqueue(next)
                return [first.id]
            }
            return []
        }
        XCTAssertEqual(Set(store.entries.map(\.id)), [next.id, other.id])
        try store.enqueue(first)
        XCTAssertEqual(Set(store.entries.map(\.id)), [next.id, other.id])
    }

    func testWireReceiptAcknowledgesOnlyMatchingSuccessfulEvents() throws {
        let first = OfflinePlaybackProgress(identity: identity(), ratingKey: "movie", positionMillis: 42_000, durationMillis: 100_000)
        let second = OfflinePlaybackProgress(identity: identity(), ratingKey: "episode", positionMillis: 15_000, durationMillis: 100_000)
        let provider = SiloMediaProvider(connection: ServerConnection(name: "Fixture", url: "https://fixture.invalid", type: .silo))
        let data = try provider.encoder.encode(SiloOfflineProgressBody(items: [first, second].map(SiloOfflineProgressBody.Item.init)))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let items = try XCTUnwrap(object["items"] as? [[String: Any]])
        XCTAssertEqual(items[0]["position_ms"] as? Int, 42_000)
        XCTAssertEqual(items[0]["client_ref"] as? String, first.id.uuidString.lowercased())
        let date = try XCTUnwrap(items[0]["updated_at"] as? String)
        XCTAssertNotNil(SiloMediaProvider.parseDate(date))
        let reply = """
        {"items":[{"index":0,"media_item_id":"movie","client_ref":"\(first.id.uuidString.lowercased())","status":"success"},
        {"index":1,"media_item_id":"episode","client_ref":"\(second.id.uuidString.lowercased())","status":"failure"},
        {"index":1,"media_item_id":"wrong","client_ref":"\(second.id.uuidString.lowercased())","status":"success"}]}
        """
        let result = try provider.decoder.decode(SiloOfflineProgressResult.self, from: Data(reply.utf8))
        XCTAssertEqual(result.acknowledged([first, second]), [first.id])
    }

    func testChangedAuthorityNeverUploads() async throws {
        var connection = ServerConnection(id: identity().connectionId, name: "Fixture", url: "https://fixture.invalid", type: .silo,
            userId: "account", providerData: ["profileId": "different-profile"])
        let event = OfflinePlaybackProgress(identity: identity(), ratingKey: "movie", positionMillis: 42_000, durationMillis: 100_000)
        let provider = SiloMediaProvider(connection: connection)
        XCTAssertFalse(provider.matchesOfflineIdentity(event.identity))
        let receipt = try await provider.uploadOfflineProgress([event])
        XCTAssertTrue(receipt.isEmpty)
        connection.providerData = ["profileId": "profile"]
        connection.userId = "other-account"
        provider.connection = connection
        XCTAssertFalse(provider.matchesOfflineIdentity(event.identity))
        connection.userId = "account"
        connection.url = "https://another.invalid"
        provider.connection = connection
        XCTAssertFalse(provider.matchesOfflineIdentity(event.identity))
    }

    func testLegacyDownloadRemainsReadableWithoutGuessingOwnership() throws {
        let download = PlexDownload(ratingKey: "movie", displayTitle: "Fixture", thumbPath: nil, status: .completed,
            progress: 1, localFileName: "fixture.mp4", addedAt: Date(), durationMillis: 100_000, isMovie: true, resumeMillis: 42_000)
        let saved = try JSONEncoder().encode(download)
        let restored = try JSONDecoder().decode(PlexDownload.self, from: saved)
        XCTAssertNil(restored.offlineProgressIdentity)
        XCTAssertEqual(restored.resumeMillis, 42_000)
        XCTAssertEqual(restored.localFileName, "fixture.mp4")
    }

    func testUnreadableQueueIsNotOverwritten() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let original = Data("unreadable queue".utf8)
        try original.write(to: file)
        let store = OfflineProgressStore(url: file)
        XCTAssertThrowsError(try store.enqueue(OfflinePlaybackProgress(identity: identity(), ratingKey: "movie",
            positionMillis: 1_000, durationMillis: 100_000)))
        XCTAssertEqual(try Data(contentsOf: file), original)
    }
}
