import XCTest
import UIKit
@testable import EnvePlex

@MainActor
final class DownloadServiceTests: XCTestCase {
    private var services: [PlexDownloadService] = []
    private var roots: [URL] = []
    private var suites: [String] = []

    override func tearDown() async throws {
        for service in services {
            for download in service.downloads { service.cancel(downloadID: download.id) }
            service.session.invalidateAndCancel()
            service.sidecarSession.invalidateAndCancel()
        }
        for root in roots { try? FileManager.default.removeItem(at: root) }
        for suite in suites { UserDefaults.standard.removePersistentDomain(forName: suite) }
    }

    private func fixture(_ name: String, secure: Bool = false, delay: Duration = .zero) -> (PlexDownloadService, TestProvider, PlexDownloadStore) {
        let suite = "download-tests.\(UUID().uuidString)"
        suites.append(suite)
        let root = URL.temporaryDirectory.appendingPathComponent(suite)
        roots.append(root)
        let store = PlexDownloadStore(defaults: UserDefaults(suiteName: suite)!, root: root)
        let provider = TestProvider(url: URL(string: "\(secure ? "https" : "http")://127.0.0.1:\(secure ? 57872 : 57871)/file/\(name)-\(UUID().uuidString)")!, delay: delay)
        let service = PlexDownloadService(store: store, sessionIdentifier: suite) { _ in provider }
        services.append(service)
        return (service, provider, store)
    }

    private func wait(_ condition: () -> Bool, timeout: TimeInterval = 45) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(condition())
    }

    func testBackgroundSessionAllowsCellularAndHonorsLowDataMode() {
        let (service, _, _) = fixture("config")
        XCTAssertNotNil(service.session.configuration.identifier)
        XCTAssertTrue(service.session.configuration.allowsCellularAccess)
        XCTAssertTrue(service.session.configuration.allowsExpensiveNetworkAccess)
        XCTAssertFalse(service.session.configuration.allowsConstrainedNetworkAccess)
        XCTAssertFalse(service.session.configuration.isDiscretionary)
        XCTAssertTrue(service.session.configuration.sessionSendsLaunchEvents)
    }

    func testDownloadSurvivesTemporaryHTTPFailureAndSavesCompleteBytes() async throws {
        let (service, provider, _) = fixture("retry")
        service.enqueue(item: Self.movie(), provider: provider, quality: .medium)
        try await wait { service.downloads.first?.status == .completed }
        let download = try XCTUnwrap(service.downloads.first)
        let name = try XCTUnwrap(download.localFileName)
        let bytes = try Data(contentsOf: service.downloadsDirectory.appendingPathComponent(name))
        XCTAssertEqual(bytes, Data((0..<(1024 * 1024)).map { UInt8($0 % 256) }))
        XCTAssertEqual(download.quality, .medium)
        XCTAssertEqual(download.partKey, "/original.mp4")
        XCTAssertGreaterThanOrEqual(provider.preparations.count, 2)
        XCTAssertTrue(provider.preparations.allSatisfy { $0.0 == "/original.mp4" && $0.1 == .medium })
    }

    func testSelfSignedLocalHTTPSUsesBackgroundSession() async throws {
        let (service, provider, _) = fixture("tls", secure: true)
        service.enqueue(item: Self.movie(), provider: provider)
        try await wait { service.downloads.first?.status == .completed }
        XCTAssertEqual(service.downloads.first?.progress, 1)
    }

    func testCellularHandoffRepreparesALocalTransferAndResumesItsBytes() async throws {
        let (service, provider, _) = fixture("background-handoff")
        service.enqueue(item: Self.movie(), provider: provider)
        try await wait { (service.downloads.first?.progress ?? 0) > 0 }
        service.updateConnectivity(isAvailable: true, isCellular: true)
        try await wait { service.downloads.first?.status == .completed }
        XCTAssertGreaterThanOrEqual(provider.preparations.count, 2)
        let (bytes, _) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:57871/state")!)
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [[String: Any]])
        XCTAssertTrue(rows.contains { row in
            guard row["path"] as? String == provider.url.path, let range = row["range"] as? String else { return false }
            return range.range(of: #"^bytes=[1-9][0-9]*-$"#, options: .regularExpression) != nil
        })
    }

    func testInterruptedFileResumesWithoutPublishingTruncatedMedia() async throws {
        let (service, provider, _) = fixture("partial")
        service.enqueue(item: Self.movie(), provider: provider)
        try await wait { service.downloads.first?.status == .completed }
        let download = try XCTUnwrap(service.downloads.first)
        let url = service.downloadsDirectory.appendingPathComponent(try XCTUnwrap(download.localFileName))
        XCTAssertEqual(try Data(contentsOf: url).count, 1024 * 1024)
        let (bytes, _) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:57871/state")!)
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [[String: Any]])
        XCTAssertTrue(rows.contains { ($0["path"] as? String) == provider.url.path && $0["range"] is String })
    }

    func testCancelWhileSourceIsBeingPreparedDoesNotStartOrResurrectDownload() async throws {
        let (service, provider, store) = fixture("cancel", delay: .seconds(1))
        service.enqueue(item: Self.movie(), provider: provider)
        try await wait { !provider.preparations.isEmpty }
        service.cancel(downloadID: try XCTUnwrap(service.downloads.first?.id))
        try await Task.sleep(for: .seconds(1.2))
        XCTAssertTrue(service.downloads.isEmpty)
        XCTAssertTrue(store.loadAll().isEmpty)
        let tasks = await service.session.allTasks
        XCTAssertTrue(tasks.isEmpty)
    }

    func testResumeDataIsProtectedAndCannotReuseChangedURLOrCredentials() throws {
        let (_, _, store) = fixture("resume")
        var request = URLRequest(url: URL(string: "https://example.invalid/video?token=fixture")!)
        request.setValue("Bearer fixture", forHTTPHeaderField: "Authorization")
        let data = Data("opaque-resume-fixture".utf8)
        try store.saveResumeData(data, downloadID: "one", request: request)
        XCTAssertEqual(store.resumeData(downloadID: "one", request: request), data)
        let directory = store.downloadsDirectory.appendingPathComponent(".resume")
        let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first(where: { $0.lastPathComponent != "queue.json" }))
        #if !targetEnvironment(simulator)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.protectionKey] as? FileProtectionType, .completeUntilFirstUserAuthentication)
        #endif
        XCTAssertEqual(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        request.setValue("Bearer changed", forHTTPHeaderField: "Authorization")
        XCTAssertNil(store.resumeData(downloadID: "one", request: request))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        try store.saveResumeData(data, downloadID: "one", request: request)
        request.url = URL(string: "https://another.invalid/video")!
        XCTAssertNil(store.resumeData(downloadID: "one", request: request))
    }

    func testRestoredPendingDownloadKeepsOriginalFileAndQuality() async throws {
        let (_, provider, store) = fixture("restored")
        var record = Self.record(id: "restored", providerID: provider.connectionId)
        record.quality = .low
        record.partKey = "/retained.mp4"
        store.save([record])
        let service = PlexDownloadService(store: store, sessionIdentifier: "restore.\(UUID().uuidString)") { _ in provider }
        services.append(service)
        try await wait { service.downloads.first?.status == .completed }
        XCTAssertEqual(provider.preparations.first?.0, "/retained.mp4")
        XCTAssertEqual(provider.preparations.first?.1, .low)
    }

    func testDeniedDownloadSurfacesFailureWithoutAutomaticRetry() async throws {
        let (service, provider, _) = fixture("denied")
        service.enqueue(item: Self.movie(), provider: provider)
        try await wait { service.downloads.first?.status == .failed }
        XCTAssertEqual(provider.preparations.count, 1)
        XCTAssertEqual(service.downloads.first?.statusMessage, "Server denied the download; check access")
    }

    func testExistingDownloadQueueMigratesWithoutLosingFilesOrPlaybackPosition() throws {
        let suite = "migration.\(UUID().uuidString)"
        suites.append(suite)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let root = URL.temporaryDirectory.appendingPathComponent(suite)
        roots.append(root)
        let store = PlexDownloadStore(defaults: defaults, root: root)
        var record = Self.record(id: "existing", providerID: UUID())
        record.status = .completed
        record.localFileName = "existing.mp4"
        record.resumeMillis = 12000
        try FileManager.default.createDirectory(at: store.downloadsDirectory, withIntermediateDirectories: true)
        let file = store.downloadsDirectory.appendingPathComponent("existing.mp4")
        try Data([1, 2, 3]).write(to: file)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any])
        for key in ["quality", "partKey", "statusMessage", "automaticRetryCount"] { legacy.removeValue(forKey: key) }
        defaults.set(try JSONSerialization.data(withJSONObject: [legacy]), forKey: "enveplex.downloads")
        XCTAssertEqual(store.loadAll().first?.resumeMillis, 12000)
        XCTAssertNil(defaults.data(forKey: "enveplex.downloads"))
        let reopened = PlexDownloadStore(defaults: defaults, root: root).loadAll()
        XCTAssertEqual(reopened.first?.status, .completed)
        XCTAssertEqual(reopened.first?.localFileName, "existing.mp4")
        XCTAssertEqual(reopened.first?.automaticRetryCount, 0)
        XCTAssertEqual(try Data(contentsOf: file), Data([1, 2, 3]))
    }

    private func isolatedStore(_ name: String) throws -> (PlexDownloadStore, URL) {
        let suite = "\(name).\(UUID().uuidString)"
        suites.append(suite)
        let root = URL.temporaryDirectory.appendingPathComponent(suite)
        roots.append(root)
        let store = PlexDownloadStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)), root: root)
        return (store, store.downloadsDirectory.appendingPathComponent(".resume/queue.json"))
    }

    func testUndecodableIndexIsPreservedInsteadOfOverwrittenWithAnEmptyQueue() throws {
        let (store, index) = try isolatedStore("corrupt")
        XCTAssertTrue(store.save([]))
        let original = Data("{ not a queue".utf8)
        try original.write(to: index)
        XCTAssertTrue(store.loadAll().isEmpty)
        XCTAssertTrue(store.indexIsUnreadable)
        XCTAssertFalse(store.save([Self.record(id: "new", providerID: UUID())]))
        XCTAssertEqual(try Data(contentsOf: index), original)
    }

    func testUnreadableIndexKeepsRecordsAndReloadsWhenProtectedDataReturns() async throws {
        let (store, index) = try isolatedStore("unreadable")
        let provider = TestProvider(url: URL(string: "http://127.0.0.1:57871/file/unreadable")!, delay: .zero)
        var record = Self.record(id: "kept", providerID: provider.connectionId)
        record.status = .completed
        record.localFileName = "kept.mp4"
        XCTAssertTrue(store.save([record]))
        let bytes = try Data(contentsOf: index)
        // A directory in place of the file makes the read fail like locked protected data.
        try FileManager.default.removeItem(at: index)
        try FileManager.default.createDirectory(at: index, withIntermediateDirectories: false)

        let service = PlexDownloadService(store: store, sessionIdentifier: "unreadable.\(UUID().uuidString)") { _ in provider }
        services.append(service)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(service.downloads.isEmpty)
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: index.path, isDirectory: &isDirectory) && isDirectory.boolValue)

        try FileManager.default.removeItem(at: index)
        try bytes.write(to: index)
        NotificationCenter.default.post(name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
        try await wait { service.downloads.first?.id == record.id }
        XCTAssertEqual(service.downloads.first?.status, .completed)
        XCTAssertFalse(store.indexIsUnreadable)
        XCTAssertEqual(store.loadAll().map(\.id), [record.id])
    }

    func testPlexDownloadRefreshesTheEndpointAfterAConnectionChange() async throws {
        let id = UUID()
        func connection(port: Int) -> PlexVideoService.ActiveConnection {
            let uri = "http://127.0.0.1:\(port)"
            let server = PlexServer(id: "fixture", name: "Fixture", uri: uri, owned: true, accessToken: "fixture",
                                    connections: [PlexConnection(uri: uri, local: false, relay: false, protocol: "http", address: "127.0.0.1", port: port)])
            return PlexVideoService.ActiveConnection(serverUrl: "http://127.0.0.1:1", token: "fixture", server: server, connectionId: id)
        }
        let service = PlexVideoService.shared
        let first = try await service.prepareDownloadSource(connection: connection(port: 57871), item: Self.movie(), quality: .high, mediaIndex: 0)
        XCTAssertEqual(first?.url.port, 57871)
        XCTAssertEqual(first?.url.path, "/original.mp4")
        let unavailable = try? await service.prepareDownloadSource(connection: connection(port: 1), item: Self.movie(), quality: .high, mediaIndex: 0)
        XCTAssertNil(unavailable, "The old cached endpoint must not mask a changed connection")
    }

    func testZSeedBackgroundUIFixture() throws {
        let id = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let connection = ServerConnection(id: id, name: "Download Fixture", url: "http://127.0.0.1:57871", type: .jellyfin, userId: "fixture", isConnected: true)
        ConnectionStore.shared.add(connection, token: "fixture-token")
        PlexDownloadStore.shared.save([Self.record(id: "background", providerID: id), Self.record(id: "relaunch", providerID: id)])
        XCTAssertTrue(UserDefaults.standard.synchronize())
    }

    static func record(id: String, providerID: UUID) -> PlexDownload {
        PlexDownload(sourceKey: providerID.uuidString, ratingKey: "\(providerID.uuidString)|\(id)", mediaRatingKey: id,
                     displayTitle: "Fixture \(id)", thumbPath: nil, status: .pending, progress: 0, localFileName: nil,
                     addedAt: Date(), durationMillis: 60000, isMovie: true)
    }

    static func movie() -> PlexPlayable {
        .movie(PlexMovie(id: "fixture", ratingKey: "fixture", title: "Fixture movie", year: nil, summary: nil,
                         contentRating: nil, studio: nil, audienceRating: nil, criticRating: nil, durationMillis: 60000,
                         viewOffsetMillis: nil, viewCount: nil, thumbPath: nil, artPath: nil, partKey: "/original.mp4",
                         addedAt: nil, genres: [], directors: [], writers: [], cast: [], originallyAvailableAt: nil,
                         versions: [], librarySectionID: nil))
    }
}

@MainActor
private final class TestProvider: MediaProvider {
    let connectionId = UUID()
    let url: URL
    let delay: Duration
    var preparations: [(String?, PlexVideoQuality)] = []
    init(url: URL, delay: Duration) {
        self.url = url
        self.delay = delay
    }
    func prepareDownloadSource(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int) async -> DownloadSource? {
        preparations.append((item.partKey, quality))
        try? await Task.sleep(for: delay)
        return DownloadSource(url: url, ext: "mp4")
    }
    func validate() async throws {}
    func fetchLibraries() async throws -> [PlexLibrary] { [] }
    func fetchOnDeck(limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchRecentlyAdded(limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchRecentlyWatched(limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchItems(library: PlexLibrary, sort: PlexLibrarySort, direction: PlexSortDirection, genreKey: String?, offset: Int, limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchGenres(library: PlexLibrary) async throws -> [PlexGenre] { [] }
    func fetchCollections(limit: Int) async throws -> [MediaCollection] { [] }
    func fetchCollectionItems(collectionId: String, offset: Int, limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchSeasons(show: PlexShow) async throws -> [PlexSeason] { [] }
    func fetchEpisodes(season: PlexSeason) async throws -> [PlexEpisode] { [] }
    func fetchFullMetadata(ratingKey: String, includeNextEpisode: Bool) async throws -> PlexFullMetadata { throw URLError(.unsupportedURL) }
    func search(query: String, limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchRelated(ratingKey: String, limit: Int) async throws -> [PlexHubItem] { [] }
    func imageURL(path: String, width: Int, height: Int) -> URL? { nil }
    func playbackSource(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int, audioStreamID: Int?, subtitleStreamID: Int?, offsetMillis: Int?) -> PlaybackSource? { nil }
    func downloadURL(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int) -> (url: URL, ext: String)? { (url, "mp4") }
    func reportPlaybackStart(ratingKey: String, offset: Int) async {}
    func reportPlaybackProgress(ratingKey: String, offset: Int, duration: Int, paused: Bool) async {}
    func reportPlaybackStop(ratingKey: String, offset: Int, duration: Int) async {}
    func setWatched(ratingKey: String) async {}
    func setUnwatched(ratingKey: String) async {}
}
