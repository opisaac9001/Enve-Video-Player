import XCTest

@MainActor
final class PlayerControlsUITests: XCTestCase {
    func testAVKitControlsReturnAfterAutoHide() {
        checkControls(useVLC: false)
    }

    func testAVKitControlsReturnInPortrait() {
        checkControls(useVLC: false, orientation: .portrait)
    }

    func testVLCControlsReturnAfterAutoHide() {
        checkControls(useVLC: true)
    }

    func testVLCControlsReturnInPortrait() {
        checkControls(useVLC: true, orientation: .portrait)
    }

    func testControlsReturnWithSwipeGesturesDisabled() {
        checkControls(useVLC: false, swipeGestures: false)
    }

    private func checkControls(useVLC: Bool, swipeGestures: Bool = true, orientation: UIDeviceOrientation = .landscapeLeft) {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = orientation
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-enveplex.vlcEnabled", "YES", "-enveplex.playerSwipeGesturesEnabled", swipeGestures ? "YES" : "NO"]
        if useVLC { app.launchArguments.append("-useVLC") }
        app.launch()
        let start = app.buttons["Play fixture"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        let close = app.buttons["Close"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10))
        expectHidden(close)

        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 3), "A center tap must restore the controls")
        let surface = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.4))
        surface.tap()
        expectHidden(close, timeout: 2)
        surface.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 3), "A single tap must restore the controls after auto-hide")
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 2))

        surface.tap()
        expectHidden(close, timeout: 2)
        surface.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 3), "The tap surface must also remain usable while paused")
        XCTAssertTrue(app.buttons["Play"].exists)

        let forward = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.4))
        app.buttons["Play"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 2))
        expectHidden(close)
        forward.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 3), "Taps must work on both sides of the player")
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 2))

        let position = app.otherElements["Playback position"]
        let originalTime = elapsed(position)
        forward.doubleTap()
        expectPosition(position, seconds: originalTime + 15)
        XCTAssertTrue(close.exists, "Double-tap seek must not also toggle the controls")
        let backward = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.4))
        backward.doubleTap()
        expectPosition(position, seconds: originalTime)
        XCTAssertTrue(close.exists)

        let dragStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4))
        let dragEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        dragStart.press(forDuration: 0.05, thenDragTo: dragEnd)
        expectPosition(position, seconds: originalTime + (swipeGestures ? 24 : 0))
        XCTAssertTrue(close.exists, "Dragging must not toggle the controls")

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = useVLC ? "VLC controls restored" : "AVKit controls restored"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        close.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 3))
    }

    private func elapsed(_ position: XCUIElement) -> Int {
        let clock = (position.value as? String ?? "").components(separatedBy: " of ")[0]
        return clock.split(separator: ":").reduce(0) { $0 * 60 + (Int($1) ?? 0) }
    }

    private func expectPosition(_ position: XCUIElement, seconds: Int) {
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            MainActor.assumeIsolated { abs(self.elapsed(position) - seconds) <= 2 }
        }, object: position)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 3), .completed)
    }

    private func expectHidden(_ element: XCUIElement, timeout: TimeInterval = 7) {
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: timeout), .completed)
    }
}
