import XCTest
@testable import EnvePlex

@MainActor
final class SiloV2ContractTests: XCTestCase {
    private func provider(_ url: String = "https://silo.example.test/silo") -> SiloMediaProvider {
        SiloMediaProvider(connection: ServerConnection(name: "Silo", url: url, type: .silo))
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try provider().decoder.decode(type, from: Data(json.utf8))
    }

    private func object(_ value: some Encodable) throws -> [String: Any] {
        let data = try provider().encoder.encode(value)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    // MARK: - Decoding

    func testTokenPairDecodesStringAccountID() throws {
        let pair = try decode(SiloTokenPair.self, """
        {"access_token":"acc","refresh_token":"ref","expires_in":3600,"user":{"id":"1","username":"laura",
        "email":"laura@example.test","role":"user","permissions":["marker_edit"],"download_allowed":true,
        "password_change_required":false}}
        """)
        XCTAssertEqual(pair.user.id, "1")
        XCTAssertTrue(pair.user.downloadAllowed)
    }

    func testProfilesEnvelope() throws {
        let profiles = try decode(SiloCollection<SiloProfile>.self, """
        {"items":[{"id":"p-owner","name":"Laura","has_pin":true,"is_primary":true,"avatar":""}],"avatar_upload_enabled":false}
        """)
        XCTAssertEqual(profiles.items.first?.id, "p-owner")
        XCTAssertEqual(profiles.items.first?.hasPIN, true)
    }

    func testProblemCode() throws {
        let problem = try decode(SiloProblem.self, """
        {"type":"https://siloserver.org/docs/api/v2/problems/token_refresh_required","title":"Token refresh required",
        "status":401,"detail":"Refresh.","instance":"urn:silo:request:1"}
        """)
        XCTAssertEqual(problem.code, "token_refresh_required")
    }

    func testCatalogBrowseAndOpaqueIDs() throws {
        let page = try decode(SiloCatalogBrowse.self, """
        {"window_cursor":"w","items":[{"content_id":"movie:heat-1995","type":"movie","title":"Heat","genres":[],
        "keywords":[],"status":"matched","position_seconds":12.5}],"page":{"next_cursor":"n","has_more":true},
        "total":3,"total_exact":true}
        """)
        XCTAssertEqual(page.windowCursor, "w")
        XCTAssertEqual(page.page?.nextCursor, "n")
        XCTAssertEqual(page.items.first?.contentId, "movie:heat-1995")
    }

    func testWatchDetailVersionsKeepStringFileIDs() throws {
        let watch = try decode(SiloWatchDetail.self, """
        {"content_id":"movie:heat-1995","type":"movie","title":"Heat","subtitles":[],"versions":[{"file_id":"42",
        "resolution":"1080p","codec_video":"h264","codec_audio":"eac3","hdr":false,"container":"mkv","file_size":1024,
        "duration_seconds":10200,"bitrate":8000000,"added_at":"2026-01-02T03:04:05.000Z","effective_audio_track_index":0,
        "audio_tracks":[{"language":"eng","codec":"eac3","channels":6,"default":true}],"marker_segments":[{"kind":"intro",
        "start_seconds":0,"end_seconds":90}],"trickplay_available":false}],"user_data":{"position_seconds":1325.5,
        "watched_count":0,"unplayed_count":0,"in_progress_count":0,"played":false}}
        """)
        XCTAssertEqual(watch.versions.first?.fileId, "42")
        XCTAssertEqual(SiloMediaProvider.mediaVersion(index: 0, version: try XCTUnwrap(watch.versions.first)).bitrateKbps, 8000)
    }

    func testPlaybackDecisionTimelineMapsOntoSource() throws {
        let decision = try decode(SiloPlaybackDecision.self, """
        {"protocol_version":3,"server_features":[],"outcome":"playable","session_id":"s1","playback_plan":{
        "plan_id":"plan:1","plan_attempt_key":"v3:1","session_id":"s1","delivery":"server_remux_hls",
        "effective_media_file_id":"42","stream":{"url":"https://proxy.example.test/stream/v3/s1/master.m3u8",
        "protocol":"hls","headers":{},"header_refresh":"none"},"timeline":{"source_start_seconds":600,
        "stream_origin_seconds":598,"player_start_seconds":2,"timeline_offset_seconds":598,"can_seek_anywhere":false,
        "seek_restoration":"source_position"},"selected_tracks":{},"subtitle":{"mode":"off","inventory":[]},
        "source":{"media_file_id":"42","duration_seconds":7200}}}
        """)
        let plan = try XCTUnwrap(decision.playbackPlan)
        let source = try XCTUnwrap(provider().playbackSource(for: plan))
        XCTAssertTrue(source.isHLS)
        XCTAssertEqual(source.startPositionMillis, 600_000)
        XCTAssertEqual(source.timelineOffsetMillis, 598_000)
        XCTAssertEqual(source.sourceDurationMillis, 7_200_000)
        XCTAssertTrue(source.requiresServerSeek)
        XCTAssertNil(source.headers["Authorization"], "credentials never leave the saved origin")
        XCTAssertFalse(source.url.absoluteString.contains("token="))
    }

    // MARK: - Encoding

    func testStartBodyCarriesOnlyContractMembers() throws {
        let device = SiloPlaybackDeviceProfile(
            hevc: true, av1: false, hdr: false, vlcEnabled: false, formFactor: "phone",
            osVersion: "17.0", model: "iPhone16,1", appVersion: "1.0", appBuild: "1"
        )
        let json = try object(SiloPlaybackStartBody(
            installationId: "11111111-1111-4111-8111-111111111111",
            fileId: "42",
            profileId: "p-owner",
            playbackAttemptId: "attempt-0001",
            clientFeatures: ["playback_plan_v3"],
            qualityPreference: "auto",
            startPosition: 12.5,
            audioTrackIndex: nil,
            clientCapabilities: device.clientCapabilities,
            clientPlaybackContext: device.playbackContext
        ))
        XCTAssertEqual(Set(json.keys), [
            "protocol_version", "installation_id", "file_id", "profile_id", "playback_attempt_id",
            "client_features", "quality_preference", "subtitle_fidelity_preference", "start_position",
            "client_capabilities", "client_playback_context"
        ])
        XCTAssertEqual(json["file_id"] as? String, "42")
        let context = try XCTUnwrap(json["client_playback_context"] as? [String: Any])
        XCTAssertEqual(context["protocol_version"] as? Int, 3)
        let deliveries = try XCTUnwrap(context["deliveries"] as? [String: Any])
        XCTAssertEqual(Set(deliveries.keys), ["original_http", "hls", "progressive"])
        let capabilities = try XCTUnwrap(json["client_capabilities"] as? [String: Any])
        XCTAssertEqual(capabilities["video_evidence"] as? String, "declared")
        XCTAssertNotNil(capabilities["codecs_video_hardware"])
    }

    func testProgressAndStopBodies() throws {
        let progress = try object(SiloProgressBody(installationId: "i", sequence: 3, position: 10, isPaused: true))
        XCTAssertEqual(Set(progress.keys), ["installation_id", "sequence", "position", "is_paused"])
        let stop = try object(SiloStopBody(installationId: "i", stopId: "s", sequence: 4, position: 10, isPaused: true))
        XCTAssertEqual(Set(stop.keys), ["installation_id", "stop_id", "sequence", "position", "is_paused"])
    }

    func testAudioIndexOmittedWhenServerPickKept() throws {
        let watch = try decode(SiloWatchFileVersion.self, """
        {"file_id":"42","resolution":"1080p","codec_video":"h264","codec_audio":"aac","container":"mp4","file_size":1,
        "duration_seconds":60,"bitrate":1000,"effective_audio_track_index":1,"audio_tracks":[{"default":true},
        {"default":false}],"marker_segments":[]}
        """)
        XCTAssertNil(SiloMediaProvider.requestedAudioIndex(1, version: watch))
        XCTAssertEqual(SiloMediaProvider.requestedAudioIndex(0, version: watch), 0)
        XCTAssertNil(SiloMediaProvider.requestedAudioIndex(5, version: watch))
    }

    func testSortMapping() {
        XCTAssertEqual(SiloMediaProvider.sortQuery(.addedAt, .descending)?.value, "-added_at")
        XCTAssertEqual(SiloMediaProvider.sortQuery(.rating, .ascending)?.value, "rating_imdb")
        XCTAssertNil(SiloMediaProvider.sortQuery(.unviewedLeafCount, .ascending))
    }

    // MARK: - Paging

    func testPagerUsesNextCursorThenSeek() {
        var pager = SiloCatalogPager()
        XCTAssertTrue(pager.positionQuery(key: "k", offset: 0).isEmpty)
        pager.record(key: "k", offset: 0, count: 50, page: SiloPageInfo(hasMore: true, nextCursor: "c50"), windowCursor: "w")
        XCTAssertEqual(pager.positionQuery(key: "k", offset: 50).map(\.value), ["c50"])
        XCTAssertEqual(pager.positionQuery(key: "k", offset: 150).map(\.name), ["cursor", "seek"])
        XCTAssertEqual(pager.positionQuery(key: "k", offset: 150).map(\.value), ["w", "150"])
        pager.reset(key: "k")
        XCTAssertEqual(pager.positionQuery(key: "k", offset: 50).map(\.name), ["seek"])
    }

    // MARK: - Native sign-in

    private var flow: SiloOAuthFlow { SiloOAuthFlow(
        codeVerifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk",
        state: "state1",
        issuer: "https://silo.example.test",
        serverID: "server-1"
    ) }

    private func callback(_ query: String) -> URL {
        URL(string: "org.siloserver.silo:/auth/callback?\(query)")!
    }

    func testPKCEChallengeIsRFC7636() {
        XCTAssertEqual(flow.codeChallenge, "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    func testCallbackAcceptsMatchingRedirect() throws {
        XCTAssertEqual(try flow.authorizationCode(from: callback("code=c1&state=state1&server=server-1&iss=https://silo.example.test")), "c1")
    }

    func testCallbackRejectsForeignOrMalformedRedirects() {
        let rejected = [
            "code=c1&state=state1&server=server-1&iss=https://evil.example.test",
            "code=c1&state=other&server=server-1&iss=https://silo.example.test",
            "code=c1&state=state1&server=server-2&iss=https://silo.example.test",
            "code=c1&state=state1&state=state1&server=server-1&iss=https://silo.example.test",
            "code=c1&code=c2&state=state1&server=server-1&iss=https://silo.example.test",
            "code=c1&error=login_failed&state=state1&server=server-1&iss=https://silo.example.test",
            "code=c1&link=1&state=state1&server=server-1&iss=https://silo.example.test",
            "state=state1&server=server-1&iss=https://silo.example.test"
        ]
        for query in rejected {
            XCTAssertThrowsError(try flow.authorizationCode(from: callback(query)), query)
        }
        let valid = "code=c1&state=state1&server=server-1&iss=https://silo.example.test"
        XCTAssertThrowsError(try flow.authorizationCode(from: URL(string: "org.siloserver.silo://host/auth/callback?\(valid)")!))
        XCTAssertThrowsError(try flow.authorizationCode(from: URL(string: "org.siloserver.silo:/auth/callback?\(valid)#frag")!))
        XCTAssertThrowsError(try flow.authorizationCode(from: URL(string: "org.siloserver.silo:/auth/other?\(valid)")!))
    }

    func testCallbackSurfacesServerReason() {
        XCTAssertThrowsError(try flow.authorizationCode(from: callback("error=not_permitted&state=state1&server=server-1&iss=https://silo.example.test"))) {
            guard case SiloError.signInRejected(let reason) = $0 else { return XCTFail("\($0)") }
            XCTAssertEqual(reason, "not_permitted")
        }
    }

    func testOriginSerialization() {
        XCTAssertEqual(SiloOrigin.serialize("HTTPS://Silo.Example.test:443/silo"), "https://silo.example.test")
        XCTAssertEqual(SiloOrigin.serialize("http://192.168.1.20:8080"), "http://192.168.1.20:8080")
        XCTAssertEqual(SiloOrigin.serialize("http://[::1]:8096"), "http://[::1]:8096")
    }

    func testStartURLKeepsPathPrefix() throws {
        let url = try XCTUnwrap(flow.startURL(serverBase: "https://silo.example.test/silo", nativeStartPath: "/api/v2/auth/oauth/3/native/start"))
        XCTAssertTrue(url.absoluteString.hasPrefix("https://silo.example.test/silo/api/v2/auth/oauth/3/native/start?"))
        XCTAssertTrue(url.absoluteString.contains("code_challenge_method=S256"))
    }
}
