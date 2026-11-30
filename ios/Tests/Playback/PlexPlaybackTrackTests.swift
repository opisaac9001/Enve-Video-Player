import XCTest
@testable import EnvePlex

private final class PlexTrackStubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> Int)?

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host?.hasSuffix(".example.test") == true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            let status = try Self.handler!(request)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(
                url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil
            )!, cacheStoragePolicy: .notAllowed)
            if request.url?.path == "/library/metadata/episode" {
                let metadata = #"{"MediaContainer":{"Metadata":[{"ratingKey":"episode","Media":[{"id":1,"Part":[{"id":42,"indexes":"sd","Stream":[{"id":101,"streamType":2,"selected":true,"language":"English","languageCode":"eng"},{"id":203,"streamType":3,"selected":true,"language":"English","languageCode":"eng"},{"id":204,"streamType":3,"language":"Spanish","languageCode":"spa"}]}]},{"id":2,"Part":[{"id":43,"Stream":[{"id":201,"streamType":2,"selected":true,"language":"English","languageCode":"eng"},{"id":303,"streamType":3,"selected":true,"language":"English","languageCode":"eng"},{"id":304,"streamType":3,"language":"Spanish","languageCode":"spa"}]}]}]}]}}"#
                client?.urlProtocol(self, didLoad: Data(metadata.utf8))
            }
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private final class Decisions: @unchecked Sendable {
    private let lock = NSLock()
    private var queries: [[String: String]] = []

    var all: [[String: String]] { lock.withLock { queries } }
    func append(_ query: [String: String]) { lock.withLock { queries.append(query) } }
}

@MainActor
final class PlexPlaybackTrackTests: XCTestCase {
    private var service: PlexVideoService!
    private var audioPreference: Any?
    private var subtitlePreference: Any?
    private let connection = PlexVideoService.ActiveConnection(
        serverUrl: "https://plex.example.test:32400", token: "fixture-token", connectionId: UUID()
    )

    override func setUp() async throws {
        audioPreference = UserDefaults.standard.object(forKey: PlaybackPreferences.preferredAudioKey)
        subtitlePreference = UserDefaults.standard.object(forKey: PlaybackPreferences.preferredSubtitleKey)
        UserDefaults.standard.set("", forKey: PlaybackPreferences.preferredAudioKey)
        UserDefaults.standard.set("", forKey: PlaybackPreferences.preferredSubtitleKey)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlexTrackStubProtocol.self]
        service = PlexVideoService(session: URLSession(configuration: configuration), resolveServer: { server, _ in server.uri })
    }

    override func tearDown() async throws {
        UserDefaults.standard.set(audioPreference, forKey: PlaybackPreferences.preferredAudioKey)
        UserDefaults.standard.set(subtitlePreference, forKey: PlaybackPreferences.preferredSubtitleKey)
        service = nil
        PlexTrackStubProtocol.handler = nil
    }

    func testPreparationSelectsChosenVersionBeforeReturningStreamAndReusesMetadata() async throws {
        let metadata = expectation(description: "Metadata fetched once")
        let selections = expectation(description: "Both selections confirmed")
        selections.expectedFulfillmentCount = 2
        let stopped = expectation(description: "Previous transcode stopped")
        let decided = expectation(description: "Both streams decided")
        decided.expectedFulfillmentCount = 2
        let decisions = Decisions()
        PlexTrackStubProtocol.handler = { request in
            switch request.url?.path {
            case "/identity": break
            case "/library/metadata/episode": metadata.fulfill()
            case "/library/parts/43":
                XCTAssertEqual(request.httpMethod, "PUT")
                let query = try Self.query(try XCTUnwrap(request.url))
                XCTAssertEqual(query["audioStreamID"], "201")
                XCTAssertEqual(query["subtitleStreamID"], "303")
                selections.fulfill()
            case "/video/:/transcode/universal/stop":
                XCTAssertNotNil(try Self.query(XCTUnwrap(request.url))["session"])
                stopped.fulfill()
            case "/video/:/transcode/universal/decision":
                decisions.append(try Self.query(XCTUnwrap(request.url)))
                decided.fulfill()
            default: XCTFail("Unexpected playback request")
            }
            return 200
        }
        let connection = resolvedConnection()
        var streams: [[String: String]] = []
        for _ in 0..<2 {
            let url = try await service.preparePlaybackURL(
                connection: connection, item: episode, quality: .auto, mediaIndex: 1,
                audioStreamID: 201, subtitleStreamID: 303, offsetMillis: 60_000
            )
            XCTAssertEqual(try XCTUnwrap(url).path, "/video/:/transcode/universal/start.m3u8")
            streams.append(try Self.query(XCTUnwrap(url)))
        }
        await fulfillment(of: [metadata, selections, stopped, decided], timeout: 1)
        XCTAssertEqual(streams[0]["mediaIndex"], "1")
        XCTAssertEqual(decisions.all, streams)
    }

    func testViewModelSelectsTracksAndMenuMetadataFromInitialVersion() async throws {
        let selection = expectation(description: "Version-one tracks selected")
        PlexTrackStubProtocol.handler = { request in
            if request.httpMethod == "PUT" {
                XCTAssertEqual(request.url?.path, "/library/parts/43")
                let query = try Self.query(XCTUnwrap(request.url))
                XCTAssertEqual(query["audioStreamID"], "201")
                XCTAssertEqual(query["subtitleStreamID"], "303")
                selection.fulfill()
            }
            return 200
        }
        let viewModel = VideoPlayerViewModel()
        defer { viewModel.dismiss() }
        let provider = PlexVersionProvider(service: service, connection: resolvedConnection())

        await viewModel.present(item: episode, context: .forProvider(provider), mediaIndex: 1)

        XCTAssertNotNil(viewModel.playbackSource)
        XCTAssertEqual(viewModel.selectedAudioTrackID, 201)
        XCTAssertEqual(viewModel.selectedSubtitleTrackID, 303)
        XCTAssertEqual(viewModel.fullMetadata?.mediaPartID, 43)
        XCTAssertEqual(viewModel.fullMetadata?.audioTracks.map(\.id), [201])
        XCTAssertEqual(viewModel.fullMetadata?.subtitleTracks.map(\.id), [303, 304])
        XCTAssertNil(viewModel.fullMetadata?.bifPartID)
        await fulfillment(of: [selection], timeout: 1)
    }

    func testVersionChangeRefreshesTrackMenusAndSelections() async throws {
        PlexTrackStubProtocol.handler = { _ in 200 }
        let provider = PlexVersionProvider(service: service, connection: resolvedConnection())
        let viewModel = VideoPlayerViewModel()
        defer { viewModel.dismiss() }
        await viewModel.present(item: episode, context: .forProvider(provider), mediaIndex: 0)
        XCTAssertEqual(viewModel.selectedAudioTrackID, 101)
        XCTAssertEqual(viewModel.selectedSubtitleTrackID, 203)
        XCTAssertEqual(viewModel.fullMetadata?.bifPartID, 42)

        let changed = await viewModel.applyPlaybackSelection(mediaIndex: 1)

        XCTAssertTrue(changed)
        XCTAssertEqual(viewModel.selectedAudioTrackID, 201)
        XCTAssertEqual(viewModel.selectedSubtitleTrackID, 303)
        XCTAssertEqual(viewModel.fullMetadata?.audioTracks.map(\.id), [201])
        XCTAssertEqual(viewModel.fullMetadata?.subtitleTracks.map(\.id), [303, 304])
        XCTAssertEqual(viewModel.fullMetadata?.mediaPartID, 43)
        XCTAssertNil(viewModel.fullMetadata?.bifPartID)
    }

    func testVersionChangePreservesChosenSubtitleLanguageWithNewStreamID() async throws {
        PlexTrackStubProtocol.handler = { _ in 200 }
        let provider = PlexVersionProvider(service: service, connection: resolvedConnection())
        let viewModel = VideoPlayerViewModel()
        defer { viewModel.dismiss() }
        await viewModel.present(item: episode, context: .forProvider(provider), subtitleTrackID: 204)

        let changed = await viewModel.applyPlaybackSelection(mediaIndex: 1)

        XCTAssertTrue(changed)
        XCTAssertEqual(viewModel.selectedSubtitleTrackID, 304)
    }

    func testVersionChangePreservesExplicitSubtitlesOff() async throws {
        PlexTrackStubProtocol.handler = { _ in 200 }
        let provider = PlexVersionProvider(service: service, connection: resolvedConnection())
        let viewModel = VideoPlayerViewModel()
        defer { viewModel.dismiss() }
        await viewModel.present(item: episode, context: .forProvider(provider), subtitleTrackID: PlexVideoTrack.subtitlesOffID)

        let changed = await viewModel.applyPlaybackSelection(mediaIndex: 1)

        XCTAssertTrue(changed)
        XCTAssertEqual(viewModel.selectedAudioTrackID, 201)
        XCTAssertEqual(viewModel.selectedSubtitleTrackID, PlexVideoTrack.subtitlesOffID)
    }

    func testPreparationRejectsTrackBelongingToAnotherVersionBeforeMutation() async throws {
        PlexTrackStubProtocol.handler = { request in
            XCTAssertNotEqual(request.httpMethod, "PUT")
            return 200
        }
        do {
            _ = try await service.preparePlaybackURL(
                connection: resolvedConnection(), item: episode, quality: .auto, mediaIndex: 1,
                audioStreamID: 101, subtitleStreamID: 203, offsetMillis: 0
            )
            XCTFail("A track from version zero must not be applied to version one")
        } catch PlexError.httpError(let code, _) {
            XCTAssertEqual(code, 400)
        }
    }

    func testTrackSelectionRecoversFromStaleEndpoint() async throws {
        let resolver = PlexEndpointSequence([connection.serverUrl, "https://recovered.example.test:32400"])
        let service = recoveringService(resolver: resolver)
        let requests = Decisions()
        PlexTrackStubProtocol.handler = { request in
            requests.append(["host": request.url?.host ?? "", "path": request.url?.path ?? ""])
            if request.httpMethod == "PUT", request.url?.host == "plex.example.test" {
                throw URLError(.cannotConnectToHost)
            }
            return 200
        }

        let url = try await service.preparePlaybackURL(
            connection: resolvedConnection(), item: episode, quality: .auto, mediaIndex: 0,
            audioStreamID: 101, subtitleStreamID: 203, offsetMillis: 0
        )

        XCTAssertEqual(url?.host, "recovered.example.test")
        XCTAssertEqual(resolver.count, 2)
        XCTAssertTrue(requests.all.contains(["host": "recovered.example.test", "path": "/library/parts/42"]))
    }

    func testDecisionRecoveryReturnsRebasedStartURLWithSameSession() async throws {
        let resolver = PlexEndpointSequence([connection.serverUrl, "https://recovered.example.test:32400"])
        let service = recoveringService(resolver: resolver)
        let decisions = Decisions()
        PlexTrackStubProtocol.handler = { request in
            if request.url?.path == "/video/:/transcode/universal/decision" {
                decisions.append(try Self.query(XCTUnwrap(request.url)))
                if request.url?.host == "plex.example.test" { throw URLError(.networkConnectionLost) }
            }
            return 200
        }

        let source = try await service.preparePlaybackURL(
            connection: resolvedConnection(), item: episode, quality: .auto, mediaIndex: 0,
            audioStreamID: 101, subtitleStreamID: 203, offsetMillis: 0
        )
        let url = try XCTUnwrap(source)

        XCTAssertEqual(url.host, "recovered.example.test")
        XCTAssertEqual(resolver.count, 2)
        XCTAssertEqual(decisions.all.count, 2)
        XCTAssertEqual(decisions.all[0], decisions.all[1])
        XCTAssertEqual(try Self.query(url), decisions.all[1])
    }

    func testStoppingPreviousSessionUsesEndpointRecovery() async throws {
        let resolver = PlexEndpointSequence([connection.serverUrl, "https://recovered.example.test:32400"])
        let service = recoveringService(resolver: resolver)
        PlexTrackStubProtocol.handler = { _ in 200 }
        _ = try await service.preparePlaybackURL(
            connection: resolvedConnection(), item: episode, quality: .auto, mediaIndex: 0,
            audioStreamID: 101, subtitleStreamID: 203, offsetMillis: 0
        )
        let recoveredStop = expectation(description: "Stop retried on current endpoint")
        PlexTrackStubProtocol.handler = { request in
            if request.url?.path == "/video/:/transcode/universal/stop" {
                if request.url?.host == "plex.example.test" { throw URLError(.cannotConnectToHost) }
                recoveredStop.fulfill()
            }
            return 200
        }

        let url = try await service.preparePlaybackURL(
            connection: resolvedConnection(), item: episode, quality: .auto, mediaIndex: 0,
            audioStreamID: 101, subtitleStreamID: 203, offsetMillis: 0
        )

        XCTAssertEqual(url?.host, "recovered.example.test")
        XCTAssertEqual(resolver.count, 2)
        await fulfillment(of: [recoveredStop], timeout: 1)
    }

    func testPreparationDoesNotReturnStreamWhenPlexRejectsDecision() async throws {
        PlexTrackStubProtocol.handler = { request in
            request.url?.path == "/video/:/transcode/universal/decision" ? 400 : 200
        }
        do {
            _ = try await service.preparePlaybackURL(
                connection: resolvedConnection(), item: episode, quality: .auto, mediaIndex: 0,
                audioStreamID: 101, subtitleStreamID: 203, offsetMillis: 0
            )
            XCTFail("Playback must not start on a stream Plex refused to decide")
        } catch PlexError.unknownStatusCode(let code) {
            XCTAssertEqual(code, 400)
        }
    }

    func testPreparationDoesNotReturnStreamWhenPlexRejectsSelection() async throws {
        PlexTrackStubProtocol.handler = { request in request.httpMethod == "PUT" ? 400 : 200 }
        do {
            _ = try await service.preparePlaybackURL(
                connection: resolvedConnection(), item: episode, quality: .auto, mediaIndex: 0,
                audioStreamID: 101, subtitleStreamID: 203, offsetMillis: 0
            )
            XCTFail("Playback must not start with a rejected track")
        } catch PlexError.unknownStatusCode(let code) {
            XCTAssertEqual(code, 400)
        }
    }

    func testKeepaliveTargetsLatestTranscodeSession() async throws {
        let connection = resolvedConnection()
        PlexTrackStubProtocol.handler = { _ in 200 }
        _ = try await service.preparePlaybackURL(
            connection: connection, item: episode, quality: .auto, mediaIndex: 0,
            audioStreamID: 101, subtitleStreamID: 203, offsetMillis: 0
        )
        let latest = try XCTUnwrap(service.playbackURL(connection: connection, item: episode, subtitleStreamID: 204))
        let session = try XCTUnwrap(Self.query(latest)["session"])
        let ping = expectation(description: "Ping current session")
        PlexTrackStubProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/video/:/transcode/universal/ping")
            XCTAssertEqual(try Self.query(XCTUnwrap(request.url))["session"], session)
            ping.fulfill()
            return 200
        }
        await service.pingTranscodeSession(connection: connection)
        await fulfillment(of: [ping], timeout: 1)
    }

    func testSelectsAudioAndSubtitlesOnThePart() async throws {
        PlexTrackStubProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "PUT")
            XCTAssertEqual(request.url?.path, "/library/parts/42")
            let query = try Self.query(try XCTUnwrap(request.url))
            XCTAssertEqual(query["audioStreamID"], "101")
            XCTAssertEqual(query["subtitleStreamID"], "203")
            XCTAssertEqual(query["X-Plex-Token"], "fixture-token")
            return 200
        }
        try await service.selectStreams(connection: resolvedConnection(), partID: 42,
                                        audioStreamID: 101, subtitleStreamID: 203)
    }

    func testSubtitlesOffClearsServerSelectionWithoutChangingAudio() async throws {
        PlexTrackStubProtocol.handler = { request in
            let query = try Self.query(try XCTUnwrap(request.url))
            XCTAssertEqual(query["subtitleStreamID"], "0")
            XCTAssertNil(query["audioStreamID"])
            return 200
        }
        try await service.selectStreams(connection: resolvedConnection(), partID: 42,
                                        audioStreamID: nil, subtitleStreamID: PlexVideoTrack.subtitlesOffID)
    }

    func testRejectedSelectionThrows() async {
        PlexTrackStubProtocol.handler = { _ in 400 }
        do {
            try await service.selectStreams(connection: resolvedConnection(), partID: 42,
                                            audioStreamID: 101, subtitleStreamID: 203)
            XCTFail("A rejected track must not be treated as selected")
        } catch PlexError.unknownStatusCode(let code) {
            XCTAssertEqual(code, 400)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testFailedSelectionPropagatesNetworkError() async {
        PlexTrackStubProtocol.handler = { _ in throw URLError(.timedOut) }
        do {
            try await service.selectStreams(connection: resolvedConnection(), partID: 42,
                                            audioStreamID: nil, subtitleStreamID: 203)
            XCTFail("A failed request must not start playback with the previous track")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .timedOut)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testSelectedSubtitlesAreBurnedIntoHLS() throws {
        let query = try Self.query(playbackURL(subtitleID: 203))
        XCTAssertEqual(query["subtitles"], "burn")
        XCTAssertEqual(query["advancedSubtitles"], "burn")
        XCTAssertEqual(query["directPlay"], "0")
        XCTAssertEqual(query["protocol"], "hls")
        XCTAssertEqual(query["path"], "/library/metadata/episode")
    }

    func testOffCannotFallBackToServerDefaultSubtitles() throws {
        let query = try Self.query(playbackURL(subtitleID: PlexVideoTrack.subtitlesOffID))
        XCTAssertEqual(query["subtitles"], "none")
    }

    func testStreamRebuildUsesFreshTranscodeSessionUnderStableSessionIdentifier() throws {
        let first = try Self.query(playbackURL(subtitleID: 203))
        let second = try Self.query(playbackURL(subtitleID: 204))
        let recovery = try Self.query(playbackURL(subtitleID: 204))
        XCTAssertNotEqual(first["session"], second["session"])
        XCTAssertNotEqual(second["session"], recovery["session"])
        XCTAssertEqual(first["X-Plex-Session-Identifier"], second["X-Plex-Session-Identifier"])
        XCTAssertEqual(second["X-Plex-Session-Identifier"], recovery["X-Plex-Session-Identifier"])
        XCTAssertEqual(first["X-Plex-Client-Identifier"], second["X-Plex-Client-Identifier"])
        XCTAssertNotEqual(second["session"], second["X-Plex-Session-Identifier"])
    }

    func testResumeKeepsFullHLSTimeline() throws {
        let query = try Self.query(playbackURL(subtitleID: 203))
        XCTAssertEqual(query["offset"], "0")
    }

    private func recoveringService(resolver: PlexEndpointSequence) -> PlexVideoService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlexTrackStubProtocol.self]
        return PlexVideoService(session: URLSession(configuration: configuration), resolveServer: { _, _ in resolver.next() })
    }

    private func playbackURL(subtitleID: Int) throws -> URL {
        try XCTUnwrap(service.playbackURL(
            connection: connection, item: episode, audioStreamID: 101,
            subtitleStreamID: subtitleID, offsetMillis: 60_000
        ))
    }

    private var episode: PlexPlayable {
        .episode(PlexEpisode(
            id: "episode", ratingKey: "episode", title: "Track fixture", summary: nil,
            index: 1, parentIndex: 1, durationMillis: 1_200_000, viewOffsetMillis: nil,
            viewCount: nil, thumbPath: nil, artPath: nil, grandparentTitle: nil,
            grandparentRatingKey: nil, grandparentThumbPath: nil, parentTitle: nil,
            parentRatingKey: nil, librarySectionID: nil, partKey: nil, addedAt: nil, versions: []
        ))
    }

    private func resolvedConnection() -> PlexVideoService.ActiveConnection {
        let server = PlexServer(
            id: "fixture", name: "Fixture", uri: connection.serverUrl, owned: true,
            accessToken: connection.token, connections: [PlexConnection(
                uri: connection.serverUrl, local: true, relay: false, protocol: "https",
                address: "plex.example.test", port: 32400
            )]
        )
        return PlexVideoService.ActiveConnection(serverUrl: connection.serverUrl, token: connection.token,
                                                 server: server, connectionId: connection.connectionId)
    }

    nonisolated private static func query(_ url: URL) throws -> [String: String] {
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        return Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }
}

@MainActor
private final class PlexEndpointSequence {
    private let endpoints: [String]
    private(set) var count = 0

    init(_ endpoints: [String]) { self.endpoints = endpoints }

    func next() -> String? {
        defer { count += 1 }
        return endpoints[min(count, endpoints.count - 1)]
    }
}

@MainActor
private final class PlexVersionProvider: MediaProvider {
    let connectionId = UUID()
    private let service: PlexVideoService
    private let connection: PlexVideoService.ActiveConnection

    init(service: PlexVideoService, connection: PlexVideoService.ActiveConnection) {
        self.service = service
        self.connection = connection
    }

    func fetchFullMetadata(ratingKey: String, includeNextEpisode: Bool) async throws -> PlexFullMetadata {
        try await service.fetchFullMetadata(connection: connection, ratingKey: ratingKey)
    }

    func preparePlaybackSource(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int,
                               audioStreamID: Int?, subtitleStreamID: Int?, offsetMillis: Int?) async -> PlaybackSource? {
        do {
            guard let url = try await service.preparePlaybackURL(connection: connection, item: item, quality: quality,
                mediaIndex: mediaIndex, audioStreamID: audioStreamID, subtitleStreamID: subtitleStreamID,
                offsetMillis: offsetMillis) else { return nil }
            return PlaybackSource(url: url, container: "m3u8", isHLS: true)
        } catch {
            XCTFail("Playback preparation failed: \(error)")
            return nil
        }
    }

    func validate() async throws {}
    func fetchLibraries() async throws -> [PlexLibrary] { [] }
    func fetchRecentlyAdded(limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchItems(library: PlexLibrary, sort: PlexLibrarySort, direction: PlexSortDirection,
                    genreKey: String?, offset: Int, limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchSeasons(show: PlexShow) async throws -> [PlexSeason] { [] }
    func fetchEpisodes(season: PlexSeason) async throws -> [PlexEpisode] { [] }
    func search(query: String, limit: Int) async throws -> [PlexHubItem] { [] }
    func imageURL(path: String, width: Int, height: Int) -> URL? { nil }
    func playbackSource(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int,
                        audioStreamID: Int?, subtitleStreamID: Int?, offsetMillis: Int?) -> PlaybackSource? { nil }
    func downloadURL(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int) -> (url: URL, ext: String)? { nil }
}
