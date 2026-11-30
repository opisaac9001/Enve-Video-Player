import XCTest
@testable import EnvePlex

@MainActor
final class NextEpisodeProgressTests: XCTestCase {
    private static let duration = 1_200_000

    private var viewModel: VideoPlayerViewModel!
    private var provider: RecordingProvider!

    override func setUp() async throws {
        provider = RecordingProvider()
        viewModel = VideoPlayerViewModel()
        await viewModel.present(item: .episode(provider.first), context: .forProvider(provider))
        XCTAssertNotNil(viewModel.nextEpisodePlayable)
        provider.stops.removeAll()
        provider.preparations.removeAll()
    }

    override func tearDown() async throws {
        viewModel.dismiss()
        viewModel = nil
        provider = nil
    }

    private func advance(at position: Int, trigger: VideoPlayerViewModel.NextEpisodeTrigger) async {
        viewModel.reportProgress(offsetMillis: position)
        await viewModel.playNext(trigger: trigger)
        XCTAssertEqual(viewModel.currentItem?.ratingKey, provider.second.ratingKey)
    }

    func testEarlyManualNextPreservesOffsetAndDoesNotMarkWatched() async {
        await advance(at: 300_000, trigger: .manual)
        XCTAssertEqual(provider.stops.first?.ratingKey, "ep1")
        XCTAssertEqual(provider.stops.first?.offset, 300_000)
        XCTAssertTrue(provider.watched.isEmpty)
    }

    func testManualNextPastNinetyPercentClampsBelowServerWatchedThreshold() async {
        await advance(at: 1_140_000, trigger: .manual)
        XCTAssertEqual(provider.stops.first?.offset, 1_068_000)
        XCTAssertTrue(provider.watched.isEmpty)
    }

    func testManualNextInsideCreditsWindowCompletesEpisode() async {
        await advance(at: 1_180_000, trigger: .manual)
        XCTAssertEqual(provider.stops.first?.offset, Self.duration)
        XCTAssertEqual(provider.watched, ["ep1"])
    }

    func testManualNextAfterEndOfFileCompletesEpisode() async {
        viewModel.playbackCompleted = true
        await advance(at: 600_000, trigger: .manual)
        XCTAssertEqual(provider.stops.first?.offset, Self.duration)
        XCTAssertEqual(provider.watched, ["ep1"])
    }

    func testAutomaticAdvanceReportsFullDurationAndMarksWatched() async {
        await advance(at: 1_175_000, trigger: .automatic)
        XCTAssertEqual(provider.stops.first?.offset, Self.duration)
        XCTAssertEqual(provider.watched, ["ep1"])
    }

    func testCompletionDecision() {
        typealias VM = VideoPlayerViewModel
        XCTAssertTrue(VM.nextEpisodeCompletesCurrent(trigger: .automatic, positionMillis: 0, durationMillis: 0, playbackCompleted: false))
        XCTAssertFalse(VM.nextEpisodeCompletesCurrent(trigger: .manual, positionMillis: 0, durationMillis: 0, playbackCompleted: false))
        XCTAssertFalse(VM.nextEpisodeCompletesCurrent(trigger: .manual, positionMillis: 1_169_999, durationMillis: Self.duration, playbackCompleted: false))
        XCTAssertTrue(VM.nextEpisodeCompletesCurrent(trigger: .manual, positionMillis: 1_170_000, durationMillis: Self.duration, playbackCompleted: false))
        XCTAssertTrue(VM.nextEpisodeCompletesCurrent(trigger: .manual, positionMillis: 10, durationMillis: Self.duration, playbackCompleted: true))
    }

    func testShortClipManualNextOnlyCompletesInsideLastTenPercent() {
        typealias VM = VideoPlayerViewModel
        XCTAssertFalse(VM.nextEpisodeCompletesCurrent(trigger: .manual, positionMillis: 30_000, durationMillis: 60_000, playbackCompleted: false))
        XCTAssertFalse(VM.nextEpisodeCompletesCurrent(trigger: .manual, positionMillis: 53_999, durationMillis: 60_000, playbackCompleted: false))
        XCTAssertTrue(VM.nextEpisodeCompletesCurrent(trigger: .manual, positionMillis: 54_000, durationMillis: 60_000, playbackCompleted: false))
        XCTAssertFalse(VM.nextEpisodeCompletesCurrent(trigger: .manual, positionMillis: 1_000, durationMillis: 5_000, playbackCompleted: false))
        XCTAssertTrue(VM.nextEpisodeCompletesCurrent(trigger: .manual, positionMillis: 4_500, durationMillis: 5_000, playbackCompleted: false))
    }

    func testDismissDuringNextStopsCapturedItemOnceAndDoesNotPresentNext() async {
        viewModel.reportProgress(offsetMillis: 300_000)
        provider.holdsStops = true
        let advancing = Task { await viewModel.playNext(trigger: .manual) }
        await provider.waitForHeldStops(1)
        viewModel.dismiss()
        provider.holdsStops = false
        provider.releaseStop(at: 0)
        await advancing.value
        for _ in 0..<10 { await Task.yield() }
        XCTAssertNil(viewModel.currentItem)
        XCTAssertFalse(viewModel.isPresented)
        XCTAssertEqual(provider.stops.map(\.ratingKey), ["ep1"])
        XCTAssertEqual(provider.stops.first?.offset, 300_000)
        XCTAssertTrue(provider.preparations.isEmpty)
    }

    func testRepeatedNextReportsCurrentItemOnceAndPresentsNextOnce() async {
        viewModel.reportProgress(offsetMillis: 300_000)
        provider.holdsStops = true
        let first = Task { await viewModel.playNext(trigger: .manual) }
        await provider.waitForHeldStops(1)
        await viewModel.playNext(trigger: .manual)
        provider.holdsStops = false
        provider.releaseStop(at: 0)
        await first.value
        XCTAssertEqual(viewModel.currentItem?.ratingKey, "ep2")
        XCTAssertEqual(provider.stops.map(\.ratingKey), ["ep1"])
        XCTAssertEqual(provider.preparations.filter { $0.ratingKey == "ep2" }.count, 1)
    }

    func testOlderSeekRebuildFinishingLastDoesNotReplaceNewerSource() async {
        provider.holdsPreparations = true
        let older = Task { await viewModel.seekOnServer(toMillis: 100_000) }
        await provider.waitForHeldPreparations(1)
        let newer = Task { await viewModel.seekOnServer(toMillis: 200_000) }
        await provider.waitForHeldPreparations(2)
        provider.releasePreparation(at: 1)
        let newerApplied = await newer.value
        provider.releasePreparation(at: 0)
        let olderApplied = await older.value
        XCTAssertTrue(newerApplied)
        XCTAssertFalse(olderApplied)
        XCTAssertEqual(viewModel.playbackSource?.url.lastPathComponent, "ep1-200000.mp4")
        XCTAssertEqual(viewModel.resumeOverrideMillis, 200_000)
    }

    func testRecoveryFinishingAfterDismissIsDropped() async {
        provider.holdsPreparations = true
        let recovery = Task { await viewModel.prepareRecovery() }
        await provider.waitForHeldPreparations(1)
        viewModel.dismiss()
        provider.releasePreparation(at: 0)
        let applied = await recovery.value
        XCTAssertFalse(applied)
        XCTAssertNil(viewModel.playbackSource)
        XCTAssertFalse(viewModel.recoveryExhausted)
    }

    func testTrackChangeFinishingAfterNextEpisodeKeepsNewEpisodeSource() async {
        provider.holdsPreparations = true
        let trackChange = Task { await viewModel.applyTrackChange(audioID: 7, subtitleID: nil) }
        await provider.waitForHeldPreparations(1)
        provider.holdsPreparations = false
        await viewModel.playNext(trigger: .manual)
        provider.releasePreparation(at: 0)
        let applied = await trackChange.value
        XCTAssertFalse(applied)
        XCTAssertEqual(viewModel.currentItem?.ratingKey, "ep2")
        XCTAssertEqual(viewModel.playbackSource?.url.lastPathComponent.hasPrefix("ep2-"), true)
        XCTAssertEqual(provider.stops.map(\.ratingKey), ["ep1"])
    }
}

@MainActor
final class MovieVersionSelectionTests: XCTestCase {
    private func version(_ mediaIndex: Int) -> PlexMediaVersion {
        PlexMediaVersion(mediaIndex: mediaIndex, id: mediaIndex, videoResolution: nil, bitrateKbps: nil, container: nil,
                         videoCodec: nil, audioCodec: nil, partSizeBytes: nil, durationMillis: nil)
    }

    func testSelectedVersionPositionMapsToItsMediaIndex() {
        let versions = [version(0), version(3)]
        XCTAssertEqual(MovieDetailScreen.mediaIndex(forVersionAt: 1, in: versions), 3)
        XCTAssertEqual(MovieDetailScreen.mediaIndex(forVersionAt: 0, in: versions), 0)
        XCTAssertEqual(MovieDetailScreen.mediaIndex(forVersionAt: 5, in: versions), 0)
        XCTAssertEqual(MovieDetailScreen.mediaIndex(forVersionAt: 1, in: nil), 0)
    }

    func testDetailPlayCallbackCarriesSelectedVersionIntoPlaybackAndRecovery() async throws {
        let provider = RecordingProvider()
        let viewModel = VideoPlayerViewModel()
        var played: (PlexPlayable, Int)?
        let screen = MovieDetailScreen(movie: RecordingProvider.movie(), context: .forProvider(provider)) { played = ($0, $1) }
        screen.onPlay(.movie(RecordingProvider.movie()), MovieDetailScreen.mediaIndex(forVersionAt: 1, in: [version(0), version(2)]))
        let (item, mediaIndex) = try XCTUnwrap(played)
        await viewModel.present(item: item, context: .forProvider(provider), mediaIndex: mediaIndex)
        XCTAssertEqual(viewModel.selectedMediaIndex, 2)
        XCTAssertEqual(provider.preparations.last?.mediaIndex, 2)
        let recovered = await viewModel.prepareRecovery()
        XCTAssertTrue(recovered)
        XCTAssertEqual(provider.preparations.last?.mediaIndex, 2)
        XCTAssertEqual(provider.preparations.last?.reason, .recovery)
        viewModel.dismiss()
    }
}

@MainActor
final class DownloadControlActionTests: XCTestCase {
    private func download(_ status: PlexDownload.Status) -> PlexDownload {
        PlexDownload(sourceKey: "source", ratingKey: "source|movie", mediaRatingKey: "movie", displayTitle: "Fixture",
                     thumbPath: nil, status: status, progress: status == .completed ? 1 : 0.5, localFileName: nil,
                     addedAt: Date(), durationMillis: 60_000, isMovie: true)
    }

    func testCompletedDownloadRequiresConfirmedRemoval() {
        XCTAssertEqual(DownloadControlAction(existing: download(.completed)), .confirmRemoval(downloadID: "source|movie"))
    }

    func testInFlightDownloadCancelsImmediately() {
        XCTAssertEqual(DownloadControlAction(existing: download(.downloading)), .cancel(downloadID: "source|movie"))
        XCTAssertEqual(DownloadControlAction(existing: download(.pending)), .cancel(downloadID: "source|movie"))
    }

    func testMissingOrFailedDownloadEnqueues() {
        XCTAssertEqual(DownloadControlAction(existing: nil), .enqueue)
        XCTAssertEqual(DownloadControlAction(existing: download(.failed)), .enqueue)
    }
}

@MainActor
private final class RecordingProvider: MediaProvider {
    let connectionId = UUID()
    let first: PlexEpisode
    let second: PlexEpisode
    var stops: [(ratingKey: String, offset: Int)] = []
    var watched: [String] = []
    var preparations: [(ratingKey: String, mediaIndex: Int, reason: PlaybackPreparationReason)] = []
    var holdsPreparations = false
    var holdsStops = false
    private var heldPreparations: [CheckedContinuation<Void, Never>?] = []
    private var heldStops: [CheckedContinuation<Void, Never>?] = []

    init() {
        first = Self.episode("ep1", index: 1)
        second = Self.episode("ep2", index: 2)
    }

    static func movie() -> PlexMovie {
        PlexMovie(id: "movie", ratingKey: "movie", title: "Fixture movie", year: nil, summary: nil,
                  contentRating: nil, studio: nil, audienceRating: nil, criticRating: nil, durationMillis: 1_200_000,
                  viewOffsetMillis: nil, viewCount: nil, thumbPath: nil, artPath: nil, partKey: nil,
                  addedAt: nil, genres: [], directors: [], writers: [], cast: [], originallyAvailableAt: nil,
                  versions: [], librarySectionID: nil)
    }

    func waitForHeldPreparations(_ count: Int) async {
        while heldPreparations.count < count { await Task.yield() }
    }

    func waitForHeldStops(_ count: Int) async {
        while heldStops.count < count { await Task.yield() }
    }

    func releasePreparation(at index: Int) {
        heldPreparations[index]?.resume()
        heldPreparations[index] = nil
    }

    func releaseStop(at index: Int) {
        heldStops[index]?.resume()
        heldStops[index] = nil
    }

    func preparePlaybackSource(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int, audioStreamID: Int?,
                               subtitleStreamID: Int?, offsetMillis: Int?, reason: PlaybackPreparationReason) async -> PlaybackSource? {
        preparations.append((ratingKey: item.ratingKey, mediaIndex: mediaIndex, reason: reason))
        if holdsPreparations { await withCheckedContinuation { heldPreparations.append($0) } }
        return PlaybackSource(url: URL(string: "http://127.0.0.1:1/\(item.ratingKey)-\(offsetMillis ?? 0).mp4")!, container: "mp4")
    }

    static func episode(_ key: String, index: Int) -> PlexEpisode {
        PlexEpisode(id: key, ratingKey: key, title: "Episode \(index)", summary: nil, index: index, parentIndex: 1,
                    durationMillis: 1_200_000, viewOffsetMillis: nil, viewCount: nil, thumbPath: nil, artPath: nil,
                    grandparentTitle: "Fixture Show", grandparentRatingKey: "show", grandparentThumbPath: nil,
                    parentTitle: "Season 1", parentRatingKey: "season", librarySectionID: nil, partKey: nil,
                    addedAt: nil, versions: [])
    }

    func fetchFullMetadata(ratingKey: String, includeNextEpisode: Bool) async throws -> PlexFullMetadata {
        PlexFullMetadata(ratingKey: ratingKey, mediaPartID: nil, audioTracks: [], subtitleTracks: [], markers: [],
                         chapters: [], viewCount: 0, viewOffsetMillis: 0, durationMillis: 1_200_000,
                         nextEpisode: ratingKey == first.ratingKey ? second : nil, genres: [], directors: [],
                         writers: [], cast: [], studio: nil, contentRating: nil, audienceRating: nil,
                         criticRating: nil, versions: [], bifPartID: nil)
    }
    func playbackSource(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int, audioStreamID: Int?, subtitleStreamID: Int?, offsetMillis: Int?) -> PlaybackSource? {
        PlaybackSource(url: URL(string: "http://127.0.0.1:1/\(item.ratingKey).mp4")!, container: "mp4")
    }
    func reportPlaybackStop(ratingKey: String, offset: Int, duration: Int) async {
        stops.append((ratingKey: ratingKey, offset: offset))
        if holdsStops { await withCheckedContinuation { heldStops.append($0) } }
    }
    func setWatched(ratingKey: String) async { watched.append(ratingKey) }

    func validate() async throws {}
    func fetchLibraries() async throws -> [PlexLibrary] { [] }
    func fetchOnDeck(limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchRecentlyAdded(limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchRecentlyWatched(limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchItems(library: PlexLibrary, sort: PlexLibrarySort, direction: PlexSortDirection, genreKey: String?, offset: Int, limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchGenres(library: PlexLibrary) async throws -> [PlexGenre] { [] }
    func fetchCollections(limit: Int) async throws -> [MediaCollection] { [] }
    func fetchCollectionItems(collectionId: String, offset: Int, limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchSeasons(show: PlexShow) async throws -> [PlexSeason] { [] }
    func fetchEpisodes(season: PlexSeason) async throws -> [PlexEpisode] { [] }
    func search(query: String, limit: Int) async throws -> [PlexHubItem] { [] }
    func fetchRelated(ratingKey: String, limit: Int) async throws -> [PlexHubItem] { [] }
    func imageURL(path: String, width: Int, height: Int) -> URL? { nil }
    func downloadURL(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int) -> (url: URL, ext: String)? { nil }
    func reportPlaybackStart(ratingKey: String, offset: Int) async {}
    func reportPlaybackProgress(ratingKey: String, offset: Int, duration: Int, paused: Bool) async {}
    func setUnwatched(ratingKey: String) async {}
}
