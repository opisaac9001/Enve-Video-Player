import SwiftUI
import AVFoundation

@MainActor
@Observable
final class VideoPlayerViewModel {
    static let shared = VideoPlayerViewModel()

    var currentItem: PlexPlayable?
    var fullMetadata: PlexFullMetadata?
    var isPresented = false
    var context: MediaContext?

    var selectedAudioTrackID: Int?
    var selectedSubtitleTrackID: Int = PlexVideoTrack.subtitlesOffID
    var selectedQuality: PlexVideoQuality = .auto
    var selectedMediaIndex: Int = 0

    var reportedProgressMillis: Int = 0
    private var reportedDurationMillis: Int = 0
    private var progressReportTask: Task<Void, Never>?
    private var provider: MediaProvider?
    private var presentationID = UUID()
    // Reject stale rebuilds after another selection or seek.
    private var sourceRequestID = 0
    // Prevent duplicate stop reports while episode navigation is awaiting the provider.
    private var sessionStopSent = false

    private(set) var resumeOverrideMillis: Int?
    private var isPlaying = true
    private var recoveryAttempts = 0
    var recoveryExhausted = false
    var playbackFailureMessage: String?
    // Only true end-of-file bypasses the manual-stop progress clamp.
    var playbackCompleted = false
    private var keepaliveTask: Task<Void, Never>?

    var nextEpisodePlayable: PlexPlayable? {
        guard let ep = fullMetadata?.nextEpisode else { return nil }
        return .episode(ep)
    }

    var previousEpisodePlayable: PlexPlayable? {
        guard let ep = fullMetadata?.previousEpisode else { return nil }
        return .episode(ep)
    }

    // BIF trickplay URL for scrubber thumbnails, if the source provides one.
    var bifURL: URL? {
        guard let pid = fullMetadata?.bifPartID, let provider else { return nil }
        return provider.thumbnailBIFURL(partID: pid)
    }

    // Poster art for the lock-screen Now Playing display.
    var artworkURL: URL? {
        guard let item = currentItem, let path = item.thumbPath, let provider else { return nil }
        return provider.imageURL(path: path, width: 600, height: 900)
    }

    private(set) var playbackSource: PlaybackSource?
    private var preparingRecovery = false

    var directPlaybackSource: PlaybackSource? {
        guard let item = currentItem,
              let provider,
              let direct = provider.downloadURL(item: item, quality: selectedQuality, mediaIndex: selectedMediaIndex)
        else { return nil }
        return PlaybackSource(url: direct.url, container: direct.ext, isHLS: false)
    }

    func present(
        item: PlexPlayable,
        context: MediaContext,
        mediaIndex: Int? = nil,
        audioTrackID: Int? = nil,
        subtitleTrackID: Int? = nil,
        startFromBeginning: Bool = false
    ) async {
        let presentationID = UUID()
        self.presentationID = presentationID
        var startOffset = startFromBeginning ? 0 : item.resumeMillis
        progressReportTask?.cancel()
        self.provider = context.provider
        self.context = context
        self.currentItem = item
        self.playbackSource = nil
        self.selectedMediaIndex = mediaIndex ?? 0
        self.selectedAudioTrackID = audioTrackID
        self.selectedSubtitleTrackID = subtitleTrackID ?? PlexVideoTrack.subtitlesOffID
        self.selectedQuality = PlexVideoQuality(rawValue: UserDefaults.standard.string(forKey: "enveplex.defaultVideoQuality") ?? "") ?? .auto
        self.reportedProgressMillis = startOffset
        self.reportedDurationMillis = item.durationMillis
        self.fullMetadata = nil
        self.isPresented = true
        self.resumeOverrideMillis = startFromBeginning ? 0 : nil
        self.recoveryAttempts = 0
        self.preparingRecovery = false
        self.sessionStopSent = false
        self.recoveryExhausted = false
        self.playbackFailureMessage = nil
        self.playbackCompleted = false
        self.isPlaying = true
        stopKeepalive()

        guard let provider else { return }

        do {
            let meta = try await provider.fetchFullMetadata(
                ratingKey: item.ratingKey,
                includeNextEpisode: item.isEpisode
            ).selectingVersion(selectedMediaIndex)
            guard self.presentationID == presentationID else { return }
            fullMetadata = meta
            if !startFromBeginning { startOffset = meta.viewOffsetMillis }
            selectedAudioTrackID = audioTrackID ?? PlaybackPreferences.audioSelection(from: meta.audioTracks)
            selectedSubtitleTrackID = subtitleTrackID ?? PlaybackPreferences.subtitleSelection(from: meta.subtitleTracks)
        } catch {
            // proceed without full metadata
        }

        guard self.presentationID == presentationID else { return }
        let source = await provider.preparePlaybackSource(
            item: item,
            quality: selectedQuality,
            mediaIndex: selectedMediaIndex,
            audioStreamID: selectedAudioTrackID,
            subtitleStreamID: selectedSubtitleTrackID,
            offsetMillis: startOffset,
            reason: .start
        )
        guard self.presentationID == presentationID else { return }
        playbackSource = source
        playbackFailureMessage = provider.playbackFailureMessage
        guard let playbackSource else { recoveryExhausted = true; return }
        resumeOverrideMillis = playbackSource.startPositionMillis ?? startOffset
        reportedProgressMillis = resumeOverrideMillis ?? startOffset

        await provider.reportPlaybackStart(
            ratingKey: item.ratingKey,
            offset: reportedProgressMillis
        )
        guard self.presentationID == presentationID else { return }
        startProgressReporting()
    }

    enum NextEpisodeTrigger {
        /// End of file, an expired Up Next countdown, or Play Now on the Up Next prompt.
        case automatic
        /// The chrome's Next button, which can be pressed at any point in the episode.
        case manual
    }

    /// Matches the Up Next prompt window: a manual Next inside the credits counts
    /// as finishing the episode.
    static let creditsWindowMillis = 30_000

    static func nextEpisodeCompletesCurrent(
        trigger: NextEpisodeTrigger,
        positionMillis: Int,
        durationMillis: Int,
        playbackCompleted: Bool
    ) -> Bool {
        if trigger == .automatic || playbackCompleted { return true }
        guard durationMillis > 0 else { return false }
        // A fixed 30s window would cover most of a short clip.
        return durationMillis - positionMillis <= min(creditsWindowMillis, durationMillis / 10)
    }

    func playNext(trigger: NextEpisodeTrigger) async {
        guard let next = nextEpisodePlayable else { return }
        await advance(to: next) { position, duration in
            Self.nextEpisodeCompletesCurrent(
                trigger: trigger,
                positionMillis: position,
                durationMillis: duration,
                playbackCompleted: playbackCompleted
            )
        }
    }

    /// Jump to the previous episode. Unlike playNext this is a manual navigation
    /// mid-episode — stop the session at the live position, never mark watched.
    func playPrevious() async {
        guard let previous = previousEpisodePlayable else { return }
        await advance(to: previous) { _, _ in false }
    }

    /// Stops the current session for the captured item, then presents `target`
    /// unless the player was dismissed or another navigation took over meanwhile.
    private func advance(to target: PlexPlayable, completes: (_ position: Int, _ duration: Int) -> Bool) async {
        guard let ctx = context else { return }
        let token = UUID()
        presentationID = token
        progressReportTask?.cancel()
        stopKeepalive()
        let reportsStop = !sessionStopSent
        sessionStopSent = true
        if reportsStop, let provider, let item = currentItem {
            let duration = max(item.durationMillis, reportedDurationMillis)
            let position = reportedProgressMillis
            let completed = completes(position, duration)
            await provider.reportPlaybackStop(
                ratingKey: item.ratingKey,
                offset: Self.reportableOffset(position: position, duration: duration, completed: completed),
                duration: duration
            )
            if completed { await provider.setWatched(ratingKey: item.ratingKey) }
        }
        guard presentationID == token else { return }
        await present(item: target, context: ctx)
    }

    func reportProgress(offsetMillis: Int) {
        // Forward progress means the (possibly rebuilt) stream is healthy again.
        if offsetMillis > reportedProgressMillis { recoveryAttempts = 0 }
        reportedProgressMillis = offsetMillis
    }

    func reportDuration(durationMillis: Int) {
        if durationMillis > 0 { reportedDurationMillis = durationMillis }
    }

    /// The offset to report on stop. On true completion this is the full
    /// duration; on a manual stop past 90% it clamps to 89% so the server's
    /// near-end heuristic doesn't auto-mark the item watched.
    static func reportableOffset(position: Int, duration: Int, completed: Bool) -> Int {
        let position = max(0, position)
        guard duration > 0 else { return position }
        if completed { return duration }
        let completionFloor = Int(Double(duration) * 0.90)
        return position < completionFloor ? position : max(0, Int(Double(duration) * 0.89))
    }

    // MARK: - Pause keepalive & session recovery

    /// Called by the player as play/pause changes. While paused, pings the server
    /// to keep a transcode session alive (Plex reaps idle sessions).
    func setPlaying(_ playing: Bool) {
        guard isPlaying != playing else { return }
        isPlaying = playing
        if playing { stopKeepalive() } else { startKeepalive() }
    }

    // False means the caller must keep the current player, including superseded recoveries.
    func prepareRecovery() async -> Bool {
        guard !preparingRecovery, currentItem != nil else { return false }
        guard recoveryAttempts < 3 else { recoveryExhausted = true; return false }
        let presentation = presentationID
        preparingRecovery = true
        defer { if presentationID == presentation { preparingRecovery = false } }
        recoveryAttempts += 1
        resumeOverrideMillis = reportedProgressMillis
        return await rebuildSource(reason: .recovery)
    }

    @discardableResult
    func seekOnServer(toMillis position: Int) async -> Bool {
        reportedProgressMillis = max(0, position)
        return await applyPlaybackSelection(reason: .seek)
    }

    func resetRecoveryBudget() {
        recoveryAttempts = 0
        recoveryExhausted = false
    }

    /// A track switch rebuilds the stream at the live position (Plex re-transcodes
    /// with the chosen tracks). Doesn't touch the recovery budget.
    func prepareTrackChange() { resumeOverrideMillis = reportedProgressMillis }

    /// Applies a new audio and/or subtitle selection and re-prepares the stream at
    /// the live position, so providers that bake the track choice into the stream
    /// (Plex/Jellyfin/Silo) reflect it. Callers rebuild the player afterward.
    @discardableResult
    func applyTrackChange(audioID: Int?, subtitleID: Int?) async -> Bool {
        await applyPlaybackSelection(audioID: audioID, subtitleID: subtitleID)
    }

    @discardableResult
    func applyPlaybackSelection(
        mediaIndex: Int? = nil,
        quality: PlexVideoQuality? = nil,
        audioID: Int? = nil,
        subtitleID: Int? = nil,
        reason: PlaybackPreparationReason = .selectionChange
    ) async -> Bool {
        if let mediaIndex, mediaIndex != selectedMediaIndex,
           let metadata = fullMetadata, metadata.mediaTracksByIndex[mediaIndex] != nil {
            let selected = metadata.selectingVersion(mediaIndex)
            func matchingLanguage(of previous: PlexVideoTrack?, in tracks: [PlexVideoTrack]) -> Int? {
                guard let previous else { return nil }
                return tracks.first { track in
                    if let code = previous.languageCode, !code.isEmpty {
                        return track.languageCode?.caseInsensitiveCompare(code) == .orderedSame
                    }
                    guard let language = previous.language, !language.isEmpty else { return false }
                    return track.language?.caseInsensitiveCompare(language) == .orderedSame
                }?.id
            }
            selectedAudioTrackID = matchingLanguage(
                of: metadata.audioTracks.first { $0.id == selectedAudioTrackID }, in: selected.audioTracks
            ) ?? PlaybackPreferences.audioSelection(from: selected.audioTracks)
            if selectedSubtitleTrackID != PlexVideoTrack.subtitlesOffID {
                selectedSubtitleTrackID = matchingLanguage(
                    of: metadata.subtitleTracks.first { $0.id == selectedSubtitleTrackID }, in: selected.subtitleTracks
                ) ?? PlaybackPreferences.subtitleSelection(from: selected.subtitleTracks)
            }
            fullMetadata = selected
        }
        if let mediaIndex { selectedMediaIndex = mediaIndex }
        if let quality { selectedQuality = quality }
        if let audioID { selectedAudioTrackID = audioID }
        if let subtitleID { selectedSubtitleTrackID = subtitleID }
        prepareTrackChange()
        return await rebuildSource(reason: reason)
    }

    /// Re-prepares the stream for the item captured at call time. The result is
    /// dropped if the presentation was dismissed or replaced, or a newer rebuild
    /// started, while the provider was preparing.
    private func rebuildSource(reason: PlaybackPreparationReason) async -> Bool {
        guard let provider, let item = currentItem else { return false }
        let presentation = presentationID
        sourceRequestID += 1
        let request = sourceRequestID
        let source = await provider.preparePlaybackSource(
            item: item,
            quality: selectedQuality,
            mediaIndex: selectedMediaIndex,
            audioStreamID: selectedAudioTrackID,
            subtitleStreamID: selectedSubtitleTrackID,
            offsetMillis: resumeOverrideMillis,
            reason: reason
        )
        guard presentationID == presentation, sourceRequestID == request else { return false }
        playbackSource = source
        if let start = source?.startPositionMillis { resumeOverrideMillis = start }
        playbackFailureMessage = provider.playbackFailureMessage
        if source == nil { recoveryExhausted = true }
        return source != nil
    }

    private func startKeepalive() {
        keepaliveTask?.cancel()
        keepaliveTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled, let provider else { return }
                await provider.pingPlaybackSession()
            }
        }
    }

    private func stopKeepalive() {
        keepaliveTask?.cancel()
        keepaliveTask = nil
    }

    func dismiss() {
        presentationID = UUID()
        progressReportTask?.cancel()
        stopKeepalive()
        resumeOverrideMillis = nil
        isPlaying = true
        if let provider, let item = currentItem {
            let key = item.ratingKey
            let duration = max(item.durationMillis, reportedDurationMillis)
            let completed = playbackCompleted
            let offset = Self.reportableOffset(position: reportedProgressMillis, duration: duration, completed: completed)
            let reportsStop = !sessionStopSent
            Task {
                if reportsStop {
                    await provider.reportPlaybackStop(ratingKey: key, offset: offset, duration: duration)
                    if completed { await provider.setWatched(ratingKey: key) }
                }
                // Posted after the stop lands so listeners refetch fresh server state.
                NotificationCenter.default.post(name: .playbackSessionEnded, object: nil)
            }
        }
        playbackCompleted = false
        isPresented = false
        currentItem = nil
        playbackSource = nil
        fullMetadata = nil
        provider = nil
    }

    private func startProgressReporting() {
        progressReportTask?.cancel()
        progressReportTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled,
                      let provider,
                      let item = currentItem else { return }
                await provider.reportPlaybackProgress(
                    ratingKey: item.ratingKey,
                    offset: reportedProgressMillis,
                    duration: max(item.durationMillis, reportedDurationMillis),
                    paused: !isPlaying
                )
            }
        }
    }
}

private extension PlexPlayable {
    var isEpisode: Bool {
        if case .episode = self { return true }
        return false
    }
}

extension Notification.Name {
    /// Fired after a playback session's stop report reaches the server.
    static let playbackSessionEnded = Notification.Name("enveplex.playbackSessionEnded")
    /// Fired after a manual watched/unwatched toggle lands, so every surface
    /// showing that item's badge refreshes — not just the one that toggled it.
    static let watchedStateChanged = Notification.Name("enveplex.watchedStateChanged")
}
