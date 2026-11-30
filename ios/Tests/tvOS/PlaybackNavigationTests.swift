import XCTest

@MainActor
final class PlaybackNavigationTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.enveplex.EnvePlexTV")
    private let remote = XCUIRemote.shared
    private var timeline: XCUIElement { app.buttons["player.timeline"] }

    private func waitUntil(_ condition: @escaping () -> Bool, timeout: TimeInterval = 12) {
        let predicate = NSPredicate { _, _ in MainActor.assumeIsolated { condition() } }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: timeout), .completed, app.debugDescription)
    }

    private var position: Int {
        let label = (timeline.value as? String ?? "").components(separatedBy: " of ").first ?? ""
        let parts = label.split(separator: ":").compactMap { Int($0) }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    private func exercisePlayer(vlc: Bool) {
        continueAfterFailure = false
        app.launchArguments = vlc ? ["-EnveDebugPlayer", "-EnveDebugVLC"] : ["-EnveDebugPlayer"]
        app.launchEnvironment["ENVE_DEBUG_PLAYER_URL"] = "http://127.0.0.1:18096/fixture/tone.\(vlc ? "mkv" : "mp4")"
        app.launch()
        XCTAssertTrue(timeline.waitForExistence(timeout: 15))
        waitUntil { self.position >= 1 }
        remote.press(.playPause)
        waitUntil { self.app.buttons["player.playPause"].label == "Play" }
        waitUntil { self.timeline.hasFocus }
        let pausedPosition = position
        remote.press(.right)
        waitUntil { self.position >= pausedPosition + 9 }
        XCTAssertLessThanOrEqual(abs(position - pausedPosition - 10), 1)
        let soughtPosition = position
        remote.press(.left)
        waitUntil { self.position <= soughtPosition - 9 }
        XCTAssertLessThanOrEqual(abs(position - soughtPosition + 10), 1)
        XCTAssertEqual(app.buttons["player.playPause"].label, "Play")
        remote.press(.playPause)
        waitUntil { self.app.buttons["player.playPause"].label == "Pause" }
        let resumedPosition = position
        waitUntil { self.position > resumedPosition }
        remote.press(.playPause)
        waitUntil { self.app.buttons["player.playPause"].label == "Play" }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = vlc ? "VLC — paused after seek and resume" : "AVPlayer — paused after seek and resume"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.terminate()
    }


    override func tearDown() async throws {
        try await holdPlayback(false)
        app.terminate()
    }

    private func holdPlayback(_ hold: Bool) async throws {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:18096/fixture/config")!)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: ["hold_playback": hold])
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
    }

    private func exerciseBuffering(vlc: Bool) async throws {
        continueAfterFailure = false
        try await holdPlayback(true)
        app.launchArguments = vlc ? ["-EnveDebugPlayer", "-EnveDebugVLC"] : ["-EnveDebugPlayer"]
        app.launchEnvironment["ENVE_DEBUG_PLAYER_URL"] = "http://127.0.0.1:18096/fixture/hls/tone.m3u8"
        app.launch()
        XCTAssertTrue(timeline.waitForExistence(timeout: 15))
        waitUntil { self.position >= 1 }
        let buffering = app.descendants(matching: .any).matching(identifier: "player.buffering").firstMatch
        waitUntil { !buffering.exists }
        XCTAssertTrue(buffering.waitForExistence(timeout: 25), app.debugDescription)
        remote.press(.up)
        waitUntil { self.timeline.exists }
        XCTAssertGreaterThanOrEqual(position, 5)
        remote.press(.menu)
        waitUntil { !self.timeline.exists }
        XCTAssertTrue(buffering.exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "\(vlc ? "VLC" : "AVPlayer") — buffering with controls hidden"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        remote.press(.playPause)
        waitUntil { self.app.buttons["player.playPause"].label == "Play" }
        XCTAssertFalse(buffering.exists)
        remote.press(.playPause)
        XCTAssertTrue(buffering.waitForExistence(timeout: 6))
        try await holdPlayback(false)
        waitUntil { !buffering.exists }
        remote.press(.up)
        waitUntil { self.timeline.exists }
        let recoveredPosition = position
        waitUntil { self.position > recoveredPosition }
        remote.press(.playPause)
        waitUntil { self.app.buttons["player.playPause"].label == "Play" }
        XCTAssertFalse(buffering.exists)
    }

    func testAVBufferingIndicatorDuringNetworkStall() async throws { try await exerciseBuffering(vlc: false) }
    func testVLCBufferingIndicatorDuringNetworkStall() async throws { try await exerciseBuffering(vlc: true) }

    private func exerciseTransportNavigation(vlc: Bool) {
        continueAfterFailure = false
        app.launchArguments = vlc ? ["-EnveDebugPlayer", "-EnveDebugVLC"] : ["-EnveDebugPlayer"]
        app.launchEnvironment["ENVE_DEBUG_PLAYER_URL"] = "http://127.0.0.1:18096/fixture/tone.\(vlc ? "mkv" : "mp4")"
        app.launch()
        XCTAssertTrue(timeline.waitForExistence(timeout: 15))
        waitUntil { self.position >= 1 }
        remote.press(.playPause)
        waitUntil { self.app.buttons["player.playPause"].label == "Play" }
        remote.press(.up)
        XCTAssertTrue(app.buttons["player.playPause"].hasFocus, app.debugDescription)
        for (direction, identifier) in [(XCUIRemote.Button.right, "player.skipForward"),
                                         (.left, "player.playPause"), (.left, "player.skipBack"),
                                         (.right, "player.playPause")] {
            remote.press(direction)
            XCTAssertTrue(app.buttons[identifier].hasFocus, app.debugDescription)
        }
        remote.press(.down)
        XCTAssertTrue(timeline.hasFocus)
    }

    func testAVTransportClicksMoveOneControl() { exerciseTransportNavigation(vlc: false) }
    func testVLCTransportClicksMoveOneControl() { exerciseTransportNavigation(vlc: true) }

    func testAVRemoteScrubberAndPauseResume() { exercisePlayer(vlc: false) }
    func testVLCRemoteScrubberAndPauseResume() { exercisePlayer(vlc: true) }
}
