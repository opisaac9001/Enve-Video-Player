import AVFoundation
import TVVLCKit
import UIKit
import XCTest
@testable import EnvePlexTV

@MainActor
final class PlaybackEngineTests: XCTestCase {
    private func waitUntil(_ condition: () -> Bool, timeout: Duration = .seconds(12), file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = ContinuousClock.now + timeout
        while !condition(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(condition(), file: file, line: line)
    }

    private func fixture(_ extensionName: String) throws -> URL {
        try XCTUnwrap(URL(string: "http://127.0.0.1:18096/fixture/tone.\(extensionName)"))
    }

    func testAVPauseResumeAndSeekPreservePlaybackIntent() async throws {
        let engine = TVPlayerEngine(url: try fixture("mp4"), headers: [:], startMs: 0)
        defer { engine.teardown() }
        engine.play()
        try await waitUntil { engine.currentTimeMs > 1000 && engine.durationMs > 0 }
        XCTAssertFalse(engine.player.isMuted)
        for _ in 0..<3 {
            engine.pause()
            XCTAssertFalse(engine.isBuffering)
            let pausedTime = engine.player.currentTime().seconds
            try await Task.sleep(for: .milliseconds(400))
            XCTAssertEqual(engine.player.currentTime().seconds, pausedTime, accuracy: 0.1)
            engine.play()
            try await waitUntil { engine.player.currentTime().seconds > pausedTime + 0.3 }
            XCTAssertFalse(engine.player.isMuted)
        }
        engine.pause()
        engine.seek(toMs: 30_000)
        try await waitUntil { abs(engine.player.currentTime().seconds - 30) < 0.1 }
        XCTAssertEqual(engine.player.rate, 0)
        engine.play()
        engine.seek(toMs: 50_000)
        engine.seek(toMs: 20_000)
        try await waitUntil { engine.currentTimeMs > 20_300 && engine.currentTimeMs < 23_000 && engine.isPlaying }
        engine.seek(toMs: 60_000)
        engine.pause()
        try await waitUntil { abs(engine.player.currentTime().seconds - 60) < 0.1 }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(engine.player.rate, 0)
    }

    func testVLCPauseResumeKeepsAudioTrackAndRate() async throws {
        let engine = TVVLCPlayerEngine(url: try fixture("mkv"), headers: [:], startMs: 0,
                                       preferredAudioID: nil, preferredSubtitleID: PlexVideoTrack.subtitlesOffID)
        let drawable = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 180))
        engine.player.drawable = drawable
        defer { engine.teardown() }
        engine.play()
        try await waitUntil { engine.currentTimeMs > 1000 && !engine.runtimeAudioTracks.isEmpty }
        let audioID = engine.player.currentAudioTrackIndex
        XCTAssertNotEqual(audioID, -1)
        for _ in 0..<3 {
            engine.pause()
            XCTAssertFalse(engine.isBuffering)
            try await waitUntil { engine.player.state == .paused }
            let pausedTime = engine.currentTimeMs
            try await Task.sleep(for: .milliseconds(400))
            engine.play()
            try await waitUntil { engine.currentTimeMs > pausedTime + 300 && engine.player.state == .playing }
            XCTAssertEqual(engine.player.currentAudioTrackIndex, audioID)
            XCTAssertEqual(engine.player.rate, 1)
        }
        engine.setRate(1.5)
        engine.pause()
        try await waitUntil { engine.player.state == .paused }
        engine.seek(toMs: 30_000)
        XCTAssertEqual(engine.currentTimeMs, 30_000)
        XCTAssertFalse(engine.isPlaying)
        engine.play()
        // VLC can retain a buffering state after a paused seek while time advances.
        try await waitUntil { engine.currentTimeMs > 30_500 && engine.isPlaying }
        XCTAssertEqual(engine.player.currentAudioTrackIndex, audioID)
        XCTAssertEqual(engine.player.rate, 1.5)
    }
}
