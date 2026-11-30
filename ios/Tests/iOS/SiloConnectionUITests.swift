import XCTest

final class SiloConnectionUITests: XCTestCase {
    @MainActor
    func testConnectBrowseAndPlay() throws {
        let env = ProcessInfo.processInfo.environment
        guard let username = env["ENVE_VIDEO_SILO_USERNAME"], let password = env["ENVE_VIDEO_SILO_PASSWORD"],
              let base = env["ENVE_VIDEO_SILO_URL"], let url = URLComponents(string: base), let host = url.host else {
            throw XCTSkip("Requires isolated Silo video fixtures")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let existingMovie = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Enve Native Movie")).firstMatch
        if !existingMovie.waitForExistence(timeout: 5) {
            if app.buttons["Add a different source"].waitForExistence(timeout: 5) {
                app.buttons["Add a different source"].tap()
            } else {
                app.buttons["Settings"].firstMatch.tap()
                app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Sources & Servers")).firstMatch.tap()
            }
            let silo = app.buttons["Silo"].firstMatch
            XCTAssertTrue(silo.waitForExistence(timeout: 10))
            silo.tap()
            let server = app.textFields["192.168.1.100:8080"]
            XCTAssertTrue(server.waitForExistence(timeout: 10))
            app.buttons[url.scheme == "https" ? "HTTPS" : "HTTP"].tap()
            server.tap()
            let address = host + (url.port.map { ":\($0)" } ?? "") + url.path
            for character in address { server.typeText(String(character)) }
            let user = app.textFields["Username"]
            user.tap()
            for character in username { user.typeText(String(character)) }
            let secret = app.secureTextFields["Password"]
            secret.tap()
            for character in password { secret.typeText(String(character)) }
            app.swipeUp()
            let connect = app.buttons["Connect"].firstMatch
            XCTAssertTrue(connect.waitForExistence(timeout: 5))
            connect.tap()
        }
        for application in [app, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
            let notNow = application.buttons["Not Now"].firstMatch
            if notNow.waitForExistence(timeout: 3) { notNow.tap() }
        }
        let title = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Enve Native Movie")).firstMatch
        if !title.waitForExistence(timeout: 30) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTFail("Movie fixture did not appear after native sign-in")
        }
        title.tap()
        let play = app.buttons.matching(NSPredicate(format: "label == 'Resume' OR label == 'Play'")).firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        play.tap()
        let source = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Silo — \(host)")).firstMatch
        if source.waitForExistence(timeout: 3) {
            source.tap()
            XCTAssertTrue(play.waitForExistence(timeout: 5))
            play.tap()
        }
        let pause = app.buttons["Pause"]
        if !pause.waitForExistence(timeout: 30) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTFail("Native playback did not start")
        }
        pause.tap()
        app.buttons["Back 15 seconds"].tap()
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Native Silo movie playing"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["Close"].firstMatch.tap()
    }
}
