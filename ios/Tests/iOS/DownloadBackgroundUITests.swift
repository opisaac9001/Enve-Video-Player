import XCTest

@MainActor
final class DownloadBackgroundUITests: XCTestCase {
    func testRelaunchRecoversDownloadsAndTheyFinishWhileAppIsSuspended() async throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-imagineScreen", "downloads"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Fixture background"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts["Ready to watch"].exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Fixture background"].waitForExistence(timeout: 20))
        XCUIDevice.shared.press(.home)
        var completed = false
        for _ in 0..<90 {
            let (data, _) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:57871/state")!)
            let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
            completed = ["background", "relaunch"].allSatisfy { id in
                rows.contains { ($0["path"] as? String) == "/Items/\(id)/Download" && ($0["completed"] as? Bool) == true }
            }
            if completed { break }
            try await Task.sleep(for: .seconds(1))
        }
        XCTAssertTrue(completed, "iOS must finish the transfers while the app is backgrounded")
        XCTAssertNotEqual(app.state, .runningForeground)
        app.activate()
        XCTAssertTrue(app.staticTexts["Ready to watch"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertEqual(app.staticTexts.matching(identifier: "Ready to watch").count, 2)
        XCTAssertFalse(app.staticTexts["Download failed"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Restored downloads completed in the background"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
