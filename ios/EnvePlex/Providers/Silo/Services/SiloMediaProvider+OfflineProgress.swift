import Foundation

extension SiloMediaProvider {
    func offlineProgressIdentity() async throws -> OfflineProgressIdentity {
        let captured = connection
        guard let accountID = captured.userId, let profileID else { throw SiloError.missingProfile }
        let capabilities = try await currentPlaybackCapabilities(force: true)
        guard connection == captured, let installationID = capabilities.installationId else { throw CancellationError() }
        return OfflineProgressIdentity(connectionId: connectionId, serverOrigin: normalizedBase,
            accountId: accountID, profileId: profileID, installationId: installationID)
    }

    func matchesOfflineIdentity(_ identity: OfflineProgressIdentity) -> Bool {
        guard identity.connectionId == connectionId, identity.serverOrigin == normalizedBase,
              identity.accountId == connection.userId, identity.profileId == profileID else { return false }
        if let saved = ConnectionStore.shared.connections.first(where: { $0.id == connectionId }) {
            return saved.url.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == identity.serverOrigin
                && saved.userId == identity.accountId && saved.providerData?["profileId"] == identity.profileId
        }
        return true
    }

    func uploadOfflineProgress(_ events: [OfflinePlaybackProgress]) async throws -> Set<UUID> {
        guard let identity = events.first?.identity, events.allSatisfy({ $0.identity == identity }),
              matchesOfflineIdentity(identity) else { return [] }
        let account = try await send(SiloAccount.self) { try request("/account/me", profile: .none) }
        guard account.id == identity.accountId, matchesOfflineIdentity(identity) else { return [] }
        let capabilities = try await currentPlaybackCapabilities(force: true)
        guard capabilities.installationId == identity.installationId, matchesOfflineIdentity(identity) else { return [] }
        let payload = SiloOfflineProgressBody(items: events.map(SiloOfflineProgressBody.Item.init))
        let result = try await send(SiloOfflineProgressResult.self) {
            guard matchesOfflineIdentity(identity) else { throw CancellationError() }
            return try request("/sync/progress", method: "POST", body: body(payload))
        }
        return result.acknowledged(events)
    }
}

struct SiloOfflineProgressBody: Encodable {
    struct Item: Encodable {
        let clientRef: String
        let mediaItemId: String
        let positionMs: Int
        let durationMs: Int
        let updatedAt: String

        init(_ event: OfflinePlaybackProgress) {
            clientRef = event.id.uuidString.lowercased()
            mediaItemId = event.ratingKey
            positionMs = event.positionMillis
            durationMs = event.durationMillis
            updatedAt = event.updatedAt.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(separator: .omitted))
        }
    }
    let items: [Item]
}

struct SiloOfflineProgressResult: Decodable {
    struct Item: Decodable {
        let clientRef: String?
        let mediaItemId: String
        let index: Int
        let status: String
    }
    let items: [Item]

    func acknowledged(_ events: [OfflinePlaybackProgress]) -> Set<UUID> {
        Set(items.compactMap { item in
            guard item.status == "success", events.indices.contains(item.index) else { return nil }
            let event = events[item.index]
            guard item.mediaItemId == event.ratingKey,
                  item.clientRef == event.id.uuidString.lowercased() else { return nil }
            return event.id
        })
    }
}
