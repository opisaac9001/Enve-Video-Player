import XCTest
@testable import EnvePlex

@MainActor
final class SiloLiveTests: XCTestCase {
    func testNativeVideoLifecycle() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let base = env["ENVE_VIDEO_SILO_URL"],
              let username = env["ENVE_VIDEO_SILO_USERNAME"],
              let password = env["ENVE_VIDEO_SILO_PASSWORD"] else {
            throw XCTSkip("Requires isolated Silo video fixtures")
        }
        let connection = ServerConnection(name: "Native video verification", url: base, type: .silo)
        let provider = SiloMediaProvider(connection: connection)
        defer {
            for key in SiloMediaProvider.secretKeys(for: connection) + [connection.tokenKey, connection.passwordKey] {
                _ = try? KeychainHelper.shared.remove(key)
            }
        }
        let profiles = try await provider.authenticate(username: username, password: password)
        let profile = try XCTUnwrap(profiles.first(where: \.isPrimary))
        try await provider.selectProfile(profile, pin: nil)
        let libraries = try await provider.fetchLibraries()
        XCTAssertEqual(libraries.count, 2)
        let movieLibrary = try XCTUnwrap(libraries.first { $0.kind == .movie })
        let showLibrary = try XCTUnwrap(libraries.first { $0.kind == .show })
        let movies = try await provider.fetchItems(library: movieLibrary, sort: .title, direction: .ascending, genreKey: nil, offset: 0, limit: 1)
        guard case .movie(let movie) = try XCTUnwrap(movies.first) else { return XCTFail("Missing movie fixture") }
        let nextPage = try await provider.fetchItems(library: movieLibrary, sort: .title, direction: .ascending, genreKey: nil, offset: 1, limit: 1)
        XCTAssertTrue(nextPage.isEmpty)
        let shows = try await provider.fetchItems(library: showLibrary, sort: .title, direction: .ascending, genreKey: nil, offset: 0, limit: 1)
        guard case .show(let show) = try XCTUnwrap(shows.first) else { return XCTFail("Missing series fixture") }
        let seasons = try await provider.fetchSeasons(show: show)
        let episodes = try await provider.fetchEpisodes(season: XCTUnwrap(seasons.first))
        XCTAssertEqual(episodes.count, 2)
        let episodeMetadata = try await provider.fetchFullMetadata(ratingKey: episodes[0].ratingKey, includeNextEpisode: true)
        XCTAssertEqual(episodeMetadata.nextEpisode?.ratingKey, episodes[1].ratingKey)
        _ = try await provider.fetchRecentlyAdded(limit: 10)
        _ = try await provider.fetchOnDeck(limit: 10)
        _ = try await provider.fetchRecentlyWatched(limit: 10)
        _ = try await provider.fetchGenres(library: movieLibrary)
        let search = try await provider.search(query: "Enve Native", limit: 10)
        XCTAssertFalse(search.isEmpty)
        _ = try await provider.fetchFullMetadata(ratingKey: movie.ratingKey, includeNextEpisode: false)
        let item = PlexPlayable.movie(movie)
        do {
            let initial = await provider.preparePlaybackSource(item: item, quality: .auto, mediaIndex: 0, audioStreamID: nil, subtitleStreamID: PlexVideoTrack.subtitlesOffID, offsetMillis: 12_000, reason: .start)
            let source = try XCTUnwrap(initial, provider.lastPlaybackError?.localizedDescription ?? "No playback source")
            XCTAssertEqual(source.startPositionMillis, 12_000)
            var request = URLRequest(url: source.url)
            source.headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
            request.setValue("bytes=0-127", forHTTPHeaderField: "Range")
            let (bytes, response) = try await provider.session.data(for: request)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, source.isHLS ? 200 : 206)
            XCTAssertFalse(bytes.isEmpty)
            await provider.reportPlaybackProgress(ratingKey: item.ratingKey, offset: 23_000, duration: 100_000, paused: true)
            let replanned = await provider.preparePlaybackSource(item: item, quality: .minimum, mediaIndex: 0, audioStreamID: nil, subtitleStreamID: PlexVideoTrack.subtitlesOffID, offsetMillis: 23_000, reason: .selectionChange)
            let transcode = try XCTUnwrap(replanned, provider.lastPlaybackError?.localizedDescription ?? "No transcode source")
            XCTAssertTrue(transcode.isHLS)
            XCTAssertEqual(transcode.startPositionMillis, 23_000)
            let sought = await provider.preparePlaybackSource(item: item, quality: .minimum, mediaIndex: 0, audioStreamID: nil, subtitleStreamID: PlexVideoTrack.subtitlesOffID, offsetMillis: 42_000, reason: .seek)
            XCTAssertEqual(try XCTUnwrap(sought, provider.lastPlaybackError?.localizedDescription ?? "No seek source").startPositionMillis, 42_000)
            await provider.reportPlaybackStop(ratingKey: item.ratingKey, offset: 42_000, duration: 100_000)
            let resumed = try await provider.fetchFullMetadata(ratingKey: item.ratingKey, includeNextEpisode: false)
            XCTAssertEqual(resumed.viewOffsetMillis, 42_000)
            let downloadValue = await provider.prepareDownloadSource(item: item, quality: .auto, mediaIndex: 0)
            let download = try XCTUnwrap(downloadValue)
            var downloadRequest = URLRequest(url: download.url)
            download.headers.forEach { downloadRequest.setValue($0.value, forHTTPHeaderField: $0.key) }
            let (file, downloadResponse) = try await provider.session.data(for: downloadRequest)
            XCTAssertEqual((downloadResponse as? HTTPURLResponse)?.statusCode, 200)
            XCTAssertGreaterThan(file.count, 100_000)
            XCTAssertFalse(download.url.absoluteString.contains("token="))
            let identity = try XCTUnwrap(download.offlineProgressIdentity)
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let queueURL = root.appendingPathComponent("progress.json")
            let queued = OfflinePlaybackProgress(identity: identity, ratingKey: item.ratingKey,
                positionMillis: 55_000, durationMillis: 100_000)
            let queue = OfflineProgressStore(url: queueURL)
            try queue.enqueue(queued)
            await queue.flush { _ in throw URLError(.notConnectedToInternet) }
            XCTAssertEqual(queue.entries, [queued])
            let restored = OfflineProgressStore(url: queueURL)
            await restored.flush { try await provider.uploadOfflineProgress($0) }
            XCTAssertTrue(restored.entries.isEmpty)
            let replayed = try await provider.fetchFullMetadata(ratingKey: item.ratingKey, includeNextEpisode: false)
            XCTAssertEqual(replayed.viewOffsetMillis, 55_000)
            let stale = OfflinePlaybackProgress(identity: identity, ratingKey: item.ratingKey,
                positionMillis: 5_000, durationMillis: 100_000, updatedAt: queued.updatedAt.addingTimeInterval(-3600))
            let receipt = try await provider.uploadOfflineProgress([stale])
            XCTAssertEqual(receipt, [stale.id])
            let afterStale = try await provider.fetchFullMetadata(ratingKey: item.ratingKey, includeNextEpisode: false)
            XCTAssertEqual(afterStale.viewOffsetMillis, 55_000)
            let completed = OfflinePlaybackProgress(identity: identity, ratingKey: item.ratingKey,
                positionMillis: 100_000, durationMillis: 100_000)
            let completedReceipt = try await provider.uploadOfflineProgress([completed])
            XCTAssertEqual(completedReceipt, [completed.id])
            let finished = try await provider.fetchFullMetadata(ratingKey: item.ratingKey, includeNextEpisode: false)
            XCTAssertEqual(finished.viewOffsetMillis, 0)
            XCTAssertGreaterThan(finished.viewCount, 0)
            try await provider.refreshSession()
            try await provider.validate()
        } catch {
            await provider.reportPlaybackStop(ratingKey: item.ratingKey, offset: 0, duration: 100_000)
            throw error
        }
    }
}
