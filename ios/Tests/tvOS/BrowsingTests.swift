import XCTest

@MainActor
final class BrowsingTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.enveplex.EnvePlexTV")
    private let remote = XCUIRemote.shared

    override func setUp() async throws {
        continueAfterFailure = false
        try await configure(["catalog": true, "resume": false, "fail_libraries": false, "long_seasons": false, "many_episodes": false, "related": false])
        app.launch()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 15))
        if heroTitle.waitForExistence(timeout: 3) { return }
        for _ in 0..<4 { remote.press(.right) }
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["Playback"].waitForExistence(timeout: 5))
        for _ in 0..<4 { remote.press(.left) }
        remote.press(.down)
        for _ in 0..<18 {
            if app.buttons["Add a source"].hasFocus { break }
            remote.press(.down)
        }
        XCTAssertTrue(app.buttons["Add a source"].hasFocus, app.debugDescription)
        remote.press(.up)
        let edit = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Edit'")).firstMatch
        for _ in 0..<4 {
            if edit.hasFocus { break }
            remote.press(.left)
        }
        XCTAssertTrue(edit.hasFocus)
        remote.press(.select)
        let save = app.buttons["Save Changes"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        for _ in 0..<12 {
            if save.hasFocus || app.buttons["Test Connection"].hasFocus { break }
            remote.press(.down)
        }
        if app.buttons["Test Connection"].hasFocus { remote.press(.right) }
        XCTAssertTrue(save.hasFocus, app.debugDescription)
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["Connected Sources"].waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        XCTAssertTrue(heroTitle.waitForExistence(timeout: 15), app.debugDescription)
    }

    override func tearDown() async throws {
        try await configure(["fail_libraries": false, "resume": false, "long_seasons": false, "many_episodes": false, "related": false])
    }

    private var heroTitle: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "home.hero.title").firstMatch
    }

    private func configure(_ values: [String: Bool]) async throws {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:18096/fixture/config")!)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: values)
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func enterHeroCards() {
        remote.press(.down)
        remote.press(.down)
        let card = app.buttons["home.card.movie-movie-1"]
        XCTAssertTrue(card.hasFocus, app.debugDescription)
        XCTAssertGreaterThanOrEqual(card.frame.minY, app.buttons["Home"].frame.maxY)
    }

    func testEachDirectionalClickMovesOneTabAndOneHomeCard() {
        XCTAssertTrue(app.buttons["Home"].hasFocus)
        for title in ["Libraries", "Search", "Files", "Settings"] {
            remote.press(.right)
            XCTAssertTrue(app.buttons[title].hasFocus, app.debugDescription)
        }
        for title in ["Files", "Search", "Libraries", "Home"] {
            remote.press(.left)
            XCTAssertTrue(app.buttons[title].hasFocus, app.debugDescription)
        }
        enterHeroCards()
        for index in 2...5 {
            remote.press(.right)
            XCTAssertTrue(app.buttons["home.card.movie-movie-\(index)"].hasFocus, app.debugDescription)
        }
        for index in stride(from: 4, through: 1, by: -1) {
            remote.press(.left)
            XCTAssertTrue(app.buttons["home.card.movie-movie-\(index)"].hasFocus, app.debugDescription)
        }
    }

    func testDownFromFarRightTabMovesToOneHomeRow() {
        for _ in 0..<4 { remote.press(.right) }
        XCTAssertTrue(app.buttons["Settings"].hasFocus)
        remote.press(.down)
        XCTAssertTrue(app.buttons["home.hero.play"].hasFocus || app.buttons["home.hero.details"].hasFocus, app.debugDescription)
        remote.press(.up)
        XCTAssertTrue(["Home", "Libraries", "Search", "Files", "Settings"].contains { app.buttons[$0].hasFocus })
    }

    private func settingsControlHasFocus(_ key: String) -> Bool {
        let control = app.descendants(matching: .any).matching(identifier: "settings.playback.\(key)").firstMatch
        return control.hasFocus || control.descendants(matching: .any).allElementsBoundByIndex.contains { $0.hasFocus }
    }

    func testEachDirectionalClickMovesOneSettingsControl() {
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
    }

    func testRecentlyAddedHeroClearsNavigationAndShowsActions() {
        XCTAssertTrue(heroTitle.label.contains("Northern Lights"), app.debugDescription)
        XCTAssertGreaterThan(heroTitle.frame.minY, app.buttons["Home"].frame.maxY)
        let play = app.buttons["home.hero.play"]
        XCTAssertTrue(play.exists)
        XCTAssertLessThan(play.frame.maxY, 1080)
        capture("Home — Recently Added")
    }

    func testContinueWatchingKeepsSelectedTitleWhenOpeningDetails() async throws {
        try await configure(["resume": true])
        app.terminate()
        app.launch()
        XCTAssertTrue(heroTitle.waitForExistence(timeout: 10))
        enterHeroCards()
        remote.press(.right)
        XCTAssertTrue(app.buttons["home.card.movie-movie-2"].hasFocus)
        XCTAssertTrue(heroTitle.label.contains("The Long Way Home"))
        remote.press(.up)
        XCTAssertTrue(heroTitle.label.contains("The Long Way Home"), app.debugDescription)
        let details = app.buttons["home.hero.details"]
        if !details.hasFocus { remote.press(.right) }
        XCTAssertTrue(details.hasFocus, app.debugDescription)
        remote.press(.select)
        let title = app.staticTexts["detail.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        XCTAssertEqual(title.label, "The Long Way Home")
        capture("Continue Watching — Selected title details")
    }

    func testMovieActionsAndFullSynopsis() {
        remote.press(.down)
        remote.press(.right)
        XCTAssertTrue(app.buttons["home.hero.details"].hasFocus, app.debugDescription)
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 8))
        let play = app.buttons["detail.play"]
        XCTAssertTrue(play.exists)
        XCTAssertLessThan(play.frame.maxY, 1080)
        capture("Movie — Playback and metadata")
        let synopsis = app.buttons["detail.synopsis"]
        for _ in 0..<12 {
            if synopsis.hasFocus { break }
            remote.press(.down)
        }
        XCTAssertTrue(synopsis.hasFocus, app.debugDescription)
        remote.press(.select)
        let fullText = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'The final light returns to the harbor.'")).firstMatch
        XCTAssertTrue(fullText.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<12 {
            if fullText.frame.minY >= 0 && fullText.frame.maxY < 1000 { break }
            remote.press(.down)
        }
        XCTAssertGreaterThanOrEqual(fullText.frame.minY, 0)
        XCTAssertLessThan(fullText.frame.maxY, 1080)
        capture("Movie — Full synopsis")
        remote.press(.menu)
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 5))
        remote.press(.menu)
        XCTAssertTrue(heroTitle.waitForExistence(timeout: 5))
    }

    func testShowChoosesFirstUnwatchedEpisode() {
        enterHeroCards()
        for _ in 0..<6 { remote.press(.right) }
        XCTAssertTrue(app.buttons["home.card.show-show-1"].hasFocus, app.debugDescription)
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["The Signal"].firstMatch.waitForExistence(timeout: 8), app.debugDescription)
        capture("Series — Up Next and seasons")
    }

    func testLibrariesShowsFailureAndCanRetry() async throws {
        try await configure(["fail_libraries": true])
        remote.press(.right)
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["Libraries unavailable"].waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertFalse(app.staticTexts["No movie or TV libraries found. Add a video source in Settings."].exists)
        capture("Libraries — Recoverable server error")
        try await configure(["fail_libraries": false])
        let retry = app.buttons["libraries.retry"]
        remote.press(.down)
        XCTAssertTrue(retry.hasFocus, app.debugDescription)
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["Movies"].firstMatch.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertFalse(retry.exists)
        capture("Libraries — Recovered")
    }
    private func openShow() {
        enterHeroCards()
        for _ in 0..<6 { remote.press(.right) }
        XCTAssertTrue(app.buttons["home.card.show-show-1"].hasFocus)
        remote.press(.select)
        XCTAssertTrue(app.buttons["show.season.1"].waitForExistence(timeout: 8))
        for _ in 0..<8 {
            if app.buttons["show.season.1"].hasFocus { return }
            remote.press(.down)
            if app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'show.episode.' AND hasFocus == true")).count > 0 {
                remote.press(.left)
            }
        }
        XCTAssertTrue(app.buttons["show.season.1"].hasFocus, app.debugDescription)
    }

    func testLastSeasonCanReachOffscreenEpisodeAndReturn() async throws {
        try await configure(["long_seasons": true])
        openShow()
        for _ in 1..<29 { remote.press(.down) }
        let lastSeason = app.buttons["show.season.29"]
        XCTAssertTrue(lastSeason.hasFocus, app.debugDescription)
        remote.press(.select)
        let episode = app.buttons["show.episode.episode-29-1"]
        XCTAssertTrue(app.staticTexts["1 Episode"].waitForExistence(timeout: 8))
        for _ in 0..<2 {
            remote.press(.right)
            let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasFocus == true"), object: episode)
            XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 5), .completed, app.debugDescription)
            XCTAssertGreaterThan(episode.frame.minY, 0)
            XCTAssertLessThan(episode.frame.maxY, 1080)
            remote.press(.left)
            let returned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasFocus == true"), object: lastSeason)
            XCTAssertEqual(XCTWaiter.wait(for: [returned], timeout: 5), .completed, app.debugDescription)
        }
        capture("Long season list — Offscreen column transfers")
    }

    func testLateEpisodeCanReachOffscreenSelectedSeason() async throws {
        try await configure(["many_episodes": true])
        openShow()
        remote.press(.right)
        for _ in 1..<24 { remote.press(.down) }
        let lastEpisode = app.buttons["show.episode.episode-1-24"]
        XCTAssertTrue(lastEpisode.hasFocus, app.debugDescription)
        remote.press(.left)
        let season = app.buttons["show.season.1"]
        let returned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasFocus == true"), object: season)
        XCTAssertEqual(XCTWaiter.wait(for: [returned], timeout: 5), .completed, app.debugDescription)
        remote.press(.right)
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasFocus == true"), object: app.buttons["show.episode.episode-1-1"])
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 5), .completed, app.debugDescription)
    }

    func testMoreLikeThisPrefetchesBeyondVisiblePosters() async throws {
        try await configure(["related": true])
        openShow()
        for _ in 0..<15 {
            if app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'detail.related.' AND hasFocus == true")).count > 0 { break }
            remote.press(.down)
        }
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'detail.related.'"))
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 8), app.debugDescription)
        var prefetched = false
        for _ in 0..<30 {
            let (data, _) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:18096/fixture/images")!)
            let requests = try JSONDecoder().decode([String: Int].self, from: data)
            if requests.keys.contains(where: { $0.contains("movie-18/Images/Primary") }) { prefetched = true; break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(prefetched, "Offscreen recommendation artwork should load before focus reaches it")
        for _ in 1..<18 { remote.press(.right) }
        XCTAssertTrue(app.buttons["detail.related.movie-movie-18"].hasFocus, app.debugDescription)
        capture("More Like This — Last recommendation")
    }

    func testFilesEntryCanBeReachedFromRightmostTab() {
        for _ in 0..<4 { remote.press(.right) }
        remote.press(.left)
        XCTAssertTrue(app.buttons["Files"].hasFocus)
        remote.press(.select)
        remote.press(.down)
        XCTAssertTrue(app.buttons["Add a source"].hasFocus, app.debugDescription)
        remote.press(.menu)
        XCTAssertTrue(app.buttons["Files"].hasFocus, app.debugDescription)
    }

    func testSearchReleasesKeyboardWhenLeavingItsTab() {
        remote.press(.right)
        remote.press(.right)
        XCTAssertTrue(app.buttons["Search"].hasFocus)
        remote.press(.select)
        let field = app.textFields["search.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        if !field.hasFocus { remote.press(.down) }
        XCTAssertTrue(field.hasFocus)
        remote.press(.select)
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        remote.press(.menu)
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        remote.press(.menu)
        let returned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasFocus == true"), object: app.buttons["Search"])
        XCTAssertEqual(XCTWaiter.wait(for: [returned], timeout: 5), .completed, app.debugDescription)
        remote.press(.right)
        remote.press(.select)
        remote.press(.down)
        XCTAssertTrue(app.buttons["Add a source"].hasFocus, app.debugDescription)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
    }

    func testRightmostSearchResultCanMoveUpToSearchField() {
        remote.press(.right)
        remote.press(.right)
        remote.press(.select)
        let field = app.textFields["search.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        if !field.hasFocus { remote.press(.down) }
        XCTAssertTrue(field.hasFocus)
        remote.press(.select)
        app.typeText("north\n")
        let result = app.buttons["search.result.movie-movie-5"]
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        remote.press(.menu)
        remote.press(.menu)
        remote.press(.down)
        remote.press(.down)
        for _ in 0..<5 { remote.press(.left) }
        for _ in 0..<4 { remote.press(.right) }
        XCTAssertTrue(result.hasFocus, app.debugDescription)
        remote.press(.up)
        XCTAssertTrue(field.hasFocus, app.debugDescription)
        capture("Search — Rightmost result to field")
    }

}
