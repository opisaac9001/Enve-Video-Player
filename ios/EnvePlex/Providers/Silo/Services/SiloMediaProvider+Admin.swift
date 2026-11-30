import Foundation

// Admin routes take no profile header; when one is present it must be the primary profile.
extension SiloMediaProvider {
    func fetchAdminStats() async throws -> SiloAdminStats {
        try await send(SiloAdminStats.self) { try request("/admin/stats", profile: .none) }
    }

    func fetchServerStatus() async throws -> SiloServerStatus {
        try await send(SiloServerStatus.self) { try request("/admin/server/status", profile: .none) }
    }

    func fetchAdminLibraries() async throws -> [SiloLibrary] {
        try await send(SiloCollection<SiloLibrary>.self) { try request("/libraries", profile: .none) }.items
    }

    func fetchAdminSessions() async throws -> [SiloPlaybackSession] {
        var sessions: [SiloPlaybackSession] = []
        var cursor: String?
        repeat {
            var query = [URLQueryItem(name: "limit", value: "200")]
            if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
            let page = try await send(SiloCollection<SiloPlaybackSession>.self) {
                try request("/admin/sessions", query: query, profile: .none)
            }
            sessions += page.items
            cursor = page.page?.hasMore == true ? page.page?.nextCursor : nil
        } while cursor != nil
        return sessions
    }

    func refreshLibrary(libraryID: String) async throws {
        try await perform {
            try request("/scan", method: "POST", profile: .none, body: try body(SiloScanBody(libraryId: libraryID)))
        }
    }

    func refreshAllLibraries() async throws {
        for library in try await fetchAdminLibraries() where library.enabled != false {
            try await refreshLibrary(libraryID: library.id)
        }
    }

    func cancelScan() async throws {
        for library in try await fetchAdminLibraries() {
            try await perform {
                try request("/scan/cancel", method: "POST", profile: .none, body: try body(SiloScanBody(libraryId: library.id)))
            }
        }
    }

    func restartServer() async throws {
        try await perform {
            try request("/admin/server/restart", method: "POST", profile: .none, body: try body(SiloServerRestartBody()))
        }
    }
}
