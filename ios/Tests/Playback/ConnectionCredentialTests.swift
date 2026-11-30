import XCTest
@testable import EnvePlex

@MainActor
final class ConnectionCredentialTests: XCTestCase {
    func testLegacyEmbyKeyIsRemovedWithoutDiscardingUnknownProviders() throws {
        let suite = "ConnectionCredentialTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let connection = ServerConnection(name: "Fixture", url: "https://example.invalid", type: .emby,
            providerData: ["connectAccessKey": "fixture-secret", "connectUserId": "fixture-user"])
        let known = try JSONSerialization.jsonObject(with: JSONEncoder().encode(connection))
        let unknown: [String: Any] = ["id": UUID().uuidString, "type": "future-provider", "name": "Future"]
        defaults.set(try JSONSerialization.data(withJSONObject: [known, unknown]), forKey: "enveplex.connections.v1")

        let store = ConnectionStore(defaults: defaults)
        XCTAssertEqual(store.connections.count, 1)
        XCTAssertNil(store.connections.first?.providerData?["connectAccessKey"])
        XCTAssertEqual(store.connections.first?.providerData?["connectUserId"], "fixture-user")
        let saved = try XCTUnwrap(defaults.data(forKey: "enveplex.connections.v1"))
        XCTAssertFalse(String(decoding: saved, as: UTF8.self).contains("fixture-secret"))
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: saved) as? [[String: Any]])
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.last?["type"] as? String, "future-provider")
    }

    func testUnreadableConnectionDataIsNotOverwritten() throws {
        let suite = "ConnectionCredentialTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let original = Data("invalid fixture".utf8)
        defaults.set(original, forKey: "enveplex.connections.v1")
        _ = ConnectionStore(defaults: defaults)
        XCTAssertEqual(defaults.data(forKey: "enveplex.connections.v1"), original)
    }
}
