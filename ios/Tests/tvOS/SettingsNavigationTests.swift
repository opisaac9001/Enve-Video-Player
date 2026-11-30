import XCTest

@MainActor
final class SettingsNavigationTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.enveplex.EnvePlexTV")
    private let remote = XCUIRemote.shared

    override func setUp() async throws {
        continueAfterFailure = false
        app.launch()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Settings'")).firstMatch.waitForExistence(timeout: 15))
        for _ in 0..<4 { remote.press(.right) }
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["Playback"].waitForExistence(timeout: 5))
        for _ in 0..<4 { remote.press(.left) }
        remote.press(.down)
    }

    private func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
    }

    private func moveDownToAddSource() {
        let addButton = button("Add a source")
        for _ in 0..<18 {
            if addButton.hasFocus { break }
            remote.press(.down)
        }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCTAssertTrue(addButton.hasFocus, app.debugDescription)
    }

    func testScrollDownFromRightmostPlaybackControl() {
        for _ in 0..<3 { remote.press(.right) }
        XCTAssertTrue(button("VLC Engine").hasFocus, app.debugDescription)
        moveDownToAddSource()
    }

    func testScrollDownFromRightmostAccentAndOpenConnectionEditor() {
        for _ in 0..<3 { remote.press(.right) }
        remote.press(.down)
        remote.press(.down)
        for _ in 0..<3 { remote.press(.right) }
        moveDownToAddSource()
        remote.press(.up)
        let edit = button("Edit")
        for _ in 0..<4 {
            if edit.hasFocus { break }
            remote.press(.left)
        }
        XCTAssertTrue(edit.hasFocus, app.debugDescription)
        remote.press(.select)
        XCTAssertTrue(button("Test Connection").waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(button("Save Changes").exists, app.debugDescription)
        for _ in 0..<12 {
            if button("Test Connection").hasFocus || button("Save Changes").hasFocus { break }
            remote.press(.down)
        }
        if button("Save Changes").hasFocus { remote.press(.left) }
        XCTAssertTrue(button("Test Connection").hasFocus, app.debugDescription)
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["Signed in and loaded your libraries."].waitForExistence(timeout: 8), app.debugDescription)
        let result = XCTAttachment(screenshot: app.screenshot())
        result.lifetime = .keepAlways
        add(result)
        remote.press(.right)
        XCTAssertTrue(button("Save Changes").hasFocus, app.debugDescription)
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["Connected Sources"].waitForExistence(timeout: 5))
    }
}
