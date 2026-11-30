import XCTest

@MainActor
final class DeviceNavigationTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.enveplex.EnvePlex")
    private let remote = XCUIRemote.shared

    private func settingsControlHasFocus(_ key: String) -> Bool {
        let control = app.descendants(matching: .any).matching(identifier: "settings.playback.\(key)").firstMatch
        return control.hasFocus || control.descendants(matching: .any).allElementsBoundByIndex.contains { $0.hasFocus }
    }

    func testSingleClicksAcrossTabsAndSettings() {
        continueAfterFailure = false
        app.launch()
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(app.buttons["Home"].hasFocus)
        for title in ["Libraries", "Search", "Files", "Settings"] {
            remote.press(.right)
            XCTAssertTrue(app.buttons[title].hasFocus, app.debugDescription)
        }
        for title in ["Files", "Search", "Libraries", "Home"] {
            remote.press(.left)
            XCTAssertTrue(app.buttons[title].hasFocus, app.debugDescription)
        }
        for _ in 0..<4 { remote.press(.right) }
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["Playback"].waitForExistence(timeout: 5))
        for _ in 0..<4 { remote.press(.left) }
        remote.press(.down)
        for key in ["quality", "audio", "subtitles", "vlc"] {
            XCTAssertTrue(settingsControlHasFocus(key), app.debugDescription)
            if key != "vlc" { remote.press(.right) }
        }
        for key in ["subtitles", "audio", "quality"] {
            remote.press(.left)
            XCTAssertTrue(settingsControlHasFocus(key), app.debugDescription)
        }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Physical Apple TV — one control per click"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
