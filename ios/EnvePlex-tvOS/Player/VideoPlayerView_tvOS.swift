import SwiftUI
import AVFoundation
import TVVLCKit
import UIKit

// Full-screen tvOS player with Enve-owned chrome. Track/version changes re-request
// the stream because Plex/Jellyfin/Silo bake those choices into the playback URL.
struct VideoPlayerView_tvOS: View {
    @State private var playerVM = VideoPlayerViewModel.shared
    @AppStorage("enveplex.vlcEnabled") private var vlcEnabled = true
    @State private var reloadToken = 0

    private static let avkitContainers: Set<String> = ["mp4", "m4v", "mov", "hls", "m3u8"]

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let source = playerVM.playbackSource {
                player(for: resolvedPlaybackSource(from: source))
                // Rebuild on episode change (auto-advance) and on track change.
                .id("\(playerVM.currentItem?.id ?? "none")#\(reloadToken)")
                .ignoresSafeArea()
            } else {
                ProgressView("Preparing playback…")
                    .tint(.white)
            }
        }
    }

    @ViewBuilder
    private func player(for source: PlaybackSource) -> some View {
        let title = playerVM.currentItem?.displayTitle ?? "Playback"
        let startMs = playerVM.resumeOverrideMillis ?? (playerVM.currentItem?.resumeMillis ?? 0)
        let audioTracks = playerVM.fullMetadata?.audioTracks ?? []
        let subtitleTracks = playerVM.fullMetadata?.subtitleTracks ?? []
        let versions = playerVM.fullMetadata?.versions ?? []
        let chapters = playerVM.fullMetadata?.chapters ?? []
        let markers = playerVM.fullMetadata?.markers ?? []

        if useVLC(for: source) {
            EnveTVVLCVideoPlayer(
                title: title,
                url: source.url,
                headers: source.headers,
                startMs: startMs,
                audioTracks: audioTracks,
                subtitleTracks: subtitleTracks,
                mediaVersions: versions,
                chapters: chapters,
                markers: markers,
                nextEpisodeTitle: playerVM.nextEpisodePlayable?.displayTitle,
                onPlayNext: { Task { await playerVM.playNext(trigger: .manual) } },
                bifURL: playerVM.bifURL,
                currentMediaIndex: playerVM.selectedMediaIndex,
                currentQuality: playerVM.selectedQuality,
                currentAudioID: playerVM.selectedAudioTrackID,
                currentSubtitleID: playerVM.selectedSubtitleTrackID,
                onProgress: { ms in playerVM.reportProgress(offsetMillis: ms) },
                onEnded: { handleEnded() },
                onExit: { exit() },
                onPlayingChanged: { playing in playerVM.setPlaying(playing) },
                onSelectAudio: { id in changeTrack(audioID: id, subtitleID: nil) },
                onSelectSubtitle: { id in changeTrack(audioID: nil, subtitleID: id) },
                onSelectVersion: { index in changePlayback(mediaIndex: index) },
                onSelectQuality: { quality in changePlayback(quality: quality) }
            )
        } else {
            EnveTVVideoPlayer(
                title: title,
                url: source.url,
                headers: source.headers,
                startMs: startMs,
                audioTracks: audioTracks,
                subtitleTracks: subtitleTracks,
                mediaVersions: versions,
                chapters: chapters,
                markers: markers,
                nextEpisodeTitle: playerVM.nextEpisodePlayable?.displayTitle,
                onPlayNext: { Task { await playerVM.playNext(trigger: .manual) } },
                bifURL: playerVM.bifURL,
                currentMediaIndex: playerVM.selectedMediaIndex,
                currentQuality: playerVM.selectedQuality,
                currentAudioID: playerVM.selectedAudioTrackID,
                currentSubtitleID: playerVM.selectedSubtitleTrackID,
                onProgress: { ms in playerVM.reportProgress(offsetMillis: ms) },
                onEnded: { handleEnded() },
                onExit: { exit() },
                onPlayingChanged: { playing in playerVM.setPlaying(playing) },
                onSelectAudio: { id in changeTrack(audioID: id, subtitleID: nil) },
                onSelectSubtitle: { id in changeTrack(audioID: nil, subtitleID: id) },
                onSelectVersion: { index in changePlayback(mediaIndex: index) },
                onSelectQuality: { quality in changePlayback(quality: quality) }
            )
        }
    }

    private func useVLC(for source: PlaybackSource) -> Bool {
        guard vlcEnabled, !source.isHLS else { return false }
        guard let container = source.container?.lowercased(), !container.isEmpty else { return true }
        return !Self.avkitContainers.contains(container)
    }

    private func resolvedPlaybackSource(from source: PlaybackSource) -> PlaybackSource {
        if useVLC(for: source) { return source }
        guard vlcEnabled,
              source.isHLS,
              let direct = playerVM.directPlaybackSource,
              useVLC(for: direct)
        else { return source }
        return direct
    }

    private func handleEnded() {
        if playerVM.nextEpisodePlayable != nil {
            Task { await playerVM.playNext(trigger: .automatic) }
        } else {
            exit()
        }
    }

    private func changeTrack(audioID: Int?, subtitleID: Int?) {
        Task {
            guard await playerVM.applyTrackChange(audioID: audioID, subtitleID: subtitleID) else { return }
            reloadToken += 1
        }
    }

    private func changePlayback(mediaIndex: Int? = nil, quality: PlexVideoQuality? = nil) {
        Task {
            guard await playerVM.applyPlaybackSelection(mediaIndex: mediaIndex, quality: quality) else { return }
            reloadToken += 1
        }
    }

    private func exit() {
        playerVM.dismiss()
    }
}

private struct EnveTVVideoPlayer: View {
    let title: String
    let url: URL
    var headers: [String: String] = [:]
    let startMs: Int
    var audioTracks: [PlexVideoTrack] = []
    var subtitleTracks: [PlexVideoTrack] = []
    var mediaVersions: [PlexMediaVersion] = []
    var chapters: [PlexChapter] = []
    var markers: [PlexMarker] = []
    var nextEpisodeTitle: String? = nil
    var onPlayNext: () -> Void = {}
    var bifURL: URL? = nil
    var currentMediaIndex: Int = 0
    var currentQuality: PlexVideoQuality = .auto
    var currentAudioID: Int? = nil
    var currentSubtitleID: Int = PlexVideoTrack.subtitlesOffID
    let onProgress: (Int) -> Void
    let onEnded: () -> Void
    let onExit: () -> Void
    var onPlayingChanged: (Bool) -> Void = { _ in }
    var onSelectAudio: (Int) -> Void = { _ in }
    var onSelectSubtitle: (Int) -> Void = { _ in }
    var onSelectVersion: (Int) -> Void = { _ in }
    var onSelectQuality: (PlexVideoQuality) -> Void = { _ in }

    @State private var engine: TVPlayerEngine?
    @State private var showChrome = true
    @State private var showOptions = false
    @State private var suppressNextExit = false
    @State private var upNextDismissed = false
    @State private var hideChromeTask: Task<Void, Never>?
    @State private var hiddenSeekRepeater = PlayerSeekRepeatTracker()
    @State private var hiddenHeldSeekDirection: PlayerSeekDirection?
    @State private var hiddenHeldSeekTask: Task<Void, Never>?
    @FocusState private var upNextFocused: Bool
    @State private var lastHiddenSeekKeyPressDate = Date.distantPast
    @FocusState private var wakeSurfaceFocused: Bool

    // Up Next appears once playback enters the credits marker (or the last 20s
    // when the item has no credits marker) and there is a next episode queued.
    private var upNextActive: Bool {
        guard nextEpisodeTitle != nil, !upNextDismissed, !showOptions, let engine, engine.durationMs > 0 else { return false }
        if markers.contains(where: { $0.kind == .credits && engine.currentTimeMs >= $0.startMillis }) { return true }
        return engine.durationMs - engine.currentTimeMs < 20_000
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let engine {
                TVPlayerLayerView(engine: engine)
                    .ignoresSafeArea()

                if !showChrome, !showOptions, !upNextActive {
                    PlayerWakeSurface(
                        onSelect: {
                            engine.togglePlayPause()
                            revealChrome()
                        }
                    )
                        .focused($wakeSurfaceFocused)
                        .onAppear { wakeSurfaceFocused = true }
                }

                EnveTVPlayerChrome(
                    title: title,
                    engine: engine,
                    mediaVersions: mediaVersions,
                    qualityOptions: PlexVideoQuality.allCases,
                    audioTracks: audioTracks,
                    subtitleTracks: subtitleTracks,
                    selectedMediaIndex: currentMediaIndex,
                    selectedQuality: currentQuality,
                    selectedAudioID: currentAudioID,
                    selectedSubtitleID: currentSubtitleID,
                    chapters: chapters,
                    markers: markers,
                    hasNextEpisode: nextEpisodeTitle != nil,
                    bifURL: bifURL,
                    playbackRates: TVPlayerEngine.playbackRates,
                    isVisible: showChrome || showOptions,
                    showOptions: $showOptions,
                    onSelectVersion: onSelectVersion,
                    onSelectQuality: onSelectQuality,
                    onSelectAudio: onSelectAudio,
                    onSelectSubtitle: onSelectSubtitle,
                    onPlayNext: onPlayNext,
                    onDismiss: onExit,
                    onInteraction: revealChrome
                )

                if upNextActive {
                    UpNextCard_tvOS(
                        title: nextEpisodeTitle ?? "",
                        secondsRemaining: max(0, (engine.durationMs - engine.currentTimeMs) / 1000),
                        isFocused: $upNextFocused,
                        onPlayNow: onPlayNext
                    )
                    .zIndex(5)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                PlayerDirectionalPressLayer(
                    isEnabled: !showOptions && (!showChrome || hiddenHeldSeekTask != nil),
                    onBegan: { direction in handleHiddenDirectionalPressBegan(direction, engine: engine) },
                    onEnded: { _ in stopHiddenHeldSeek() }
                )
                .frame(width: 0, height: 0)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: upNextActive)
        .onChange(of: upNextActive) { _, active in
            if active { upNextFocused = true }
        }
        .onAppear {
            let engine = TVPlayerEngine(url: url, headers: headers, startMs: startMs)
            engine.onProgress = onProgress
            engine.onEnded = onEnded
            engine.onPlayingChanged = onPlayingChanged
            self.engine = engine
            engine.play()
            revealChrome()
        }
        .onDisappear {
            hideChromeTask?.cancel()
            stopHiddenHeldSeek()
            engine?.teardown()
            engine = nil
        }
        .onMoveCommand { direction in
            guard !showChrome, !showOptions, let engine else { return }
            guard !shouldIgnoreHiddenMoveCommandAfterKeyPress() else { return }
            handleHiddenPlayerMove(direction, engine: engine)
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat, .up]) { press in
            handleHiddenSeekKeyPress(press, engine: engine)
        }
        .onKeyPress(.return) {
            guard !showChrome, !showOptions, !upNextActive else { return .ignored }
            engine?.togglePlayPause()
            revealChrome()
            return .handled
        }
        .onPlayPauseCommand {
            engine?.togglePlayPause()
            revealChrome()
        }
        .onTapGesture { revealChrome() }
        .onChange(of: engine?.isPlaying ?? false) { _, playing in
            revealChrome()
            if playing {
                scheduleChromeHide()
            } else {
                hideChromeTask?.cancel()
            }
        }
        .onChange(of: showOptions) { oldValue, newValue in
            if oldValue, !newValue { suppressExitBriefly() }
        }
        .onExitCommand {
            if upNextActive {
                upNextDismissed = true
            } else if showOptions {
                suppressExitBriefly()
                showOptions = false
                revealChrome()
            } else if suppressNextExit {
                suppressNextExit = false
                if showChrome {
                    hideChrome()
                } else {
                    revealChrome()
                }
            } else if showChrome {
                hideChrome()
            } else {
                onExit()
            }
        }
    }

    private func revealChrome() {
        showChrome = true
        wakeSurfaceFocused = false
        hideChromeTask?.cancel()
        guard engine?.isPlaying == true else { return }
        scheduleChromeHide()
    }

    private func hideChrome() {
        showChrome = false
        showOptions = false
        hideChromeTask?.cancel()
        wakeSurfaceFocused = true
        DispatchQueue.main.async { wakeSurfaceFocused = true }
    }

    private func handleHiddenPlayerMove(_ direction: MoveCommandDirection, engine: TVPlayerEngine) {
        switch direction {
        case .left:
            engine.jump(by: -hiddenSeekRepeater.step(for: .left))
        case .right:
            engine.jump(by: hiddenSeekRepeater.step(for: .right))
        default:
            hiddenSeekRepeater.reset()
            break
        }
        revealChrome()
    }

    private func handleHiddenSeekKeyPress(_ press: KeyPress, engine: TVPlayerEngine?) -> KeyPress.Result {
        if press.phase == .up {
            guard hiddenHeldSeekTask != nil else { return .ignored }
            stopHiddenHeldSeek()
            return .handled
        }
        guard !showOptions, let engine, !showChrome || hiddenHeldSeekTask != nil else { return .ignored }
        guard let direction = seekDirection(for: press.key) else { return .ignored }
        lastHiddenSeekKeyPressDate = Date()
        if press.phase == .down {
            beginHiddenHeldSeek(direction, engine: engine)
        }
        return .handled
    }

    private func handleHiddenDirectionalPressBegan(_ direction: PlayerSeekDirection, engine: TVPlayerEngine?) {
        guard !showOptions, let engine, !showChrome || hiddenHeldSeekTask != nil else { return }
        lastHiddenSeekKeyPressDate = Date()
        beginHiddenHeldSeek(direction, engine: engine)
    }

    private func beginHiddenHeldSeek(_ direction: PlayerSeekDirection, engine: TVPlayerEngine) {
        if hiddenHeldSeekDirection == direction, hiddenHeldSeekTask != nil { return }
        stopHiddenHeldSeek(resetRepeater: false)
        hiddenHeldSeekDirection = direction
        engine.jump(by: direction == .left ? -hiddenSeekRepeater.step(for: .left) : hiddenSeekRepeater.step(for: .right))
        revealChrome()
        hiddenHeldSeekTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            while !Task.isCancelled {
                engine.jump(by: direction == .left ? -hiddenSeekRepeater.step(for: .left) : hiddenSeekRepeater.step(for: .right))
                revealChrome()
                try? await Task.sleep(for: .milliseconds(220))
            }
        }
    }

    private func stopHiddenHeldSeek(resetRepeater: Bool = true) {
        hiddenHeldSeekTask?.cancel()
        hiddenHeldSeekTask = nil
        hiddenHeldSeekDirection = nil
        if resetRepeater { hiddenSeekRepeater.reset() }
    }

    private func shouldIgnoreHiddenMoveCommandAfterKeyPress() -> Bool {
        Date().timeIntervalSince(lastHiddenSeekKeyPressDate) < 0.12
    }

    private func scheduleChromeHide() {
        hideChromeTask?.cancel()
        hideChromeTask = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if !showOptions, engine?.isPlaying == true {
                    showChrome = false
                    wakeSurfaceFocused = true
                }
            }
        }
    }

    private func suppressExitBriefly() {
        suppressNextExit = true
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            await MainActor.run { suppressNextExit = false }
        }
    }
}

private struct EnveTVVLCVideoPlayer: View {
    let title: String
    let url: URL
    var headers: [String: String] = [:]
    let startMs: Int
    var audioTracks: [PlexVideoTrack] = []
    var subtitleTracks: [PlexVideoTrack] = []
    var mediaVersions: [PlexMediaVersion] = []
    var chapters: [PlexChapter] = []
    var markers: [PlexMarker] = []
    var nextEpisodeTitle: String? = nil
    var onPlayNext: () -> Void = {}
    var bifURL: URL? = nil
    var currentMediaIndex: Int = 0
    var currentQuality: PlexVideoQuality = .auto
    var currentAudioID: Int? = nil
    var currentSubtitleID: Int = PlexVideoTrack.subtitlesOffID
    let onProgress: (Int) -> Void
    let onEnded: () -> Void
    let onExit: () -> Void
    var onPlayingChanged: (Bool) -> Void = { _ in }
    var onSelectAudio: (Int) -> Void = { _ in }
    var onSelectSubtitle: (Int) -> Void = { _ in }
    var onSelectVersion: (Int) -> Void = { _ in }
    var onSelectQuality: (PlexVideoQuality) -> Void = { _ in }

    @State private var engine: TVVLCPlayerEngine?
    @State private var showChrome = true
    @State private var showOptions = false
    @State private var suppressNextExit = false
    @State private var upNextDismissed = false
    @State private var hideChromeTask: Task<Void, Never>?
    @State private var hiddenSeekRepeater = PlayerSeekRepeatTracker()
    @State private var hiddenHeldSeekDirection: PlayerSeekDirection?
    @State private var hiddenHeldSeekTask: Task<Void, Never>?
    @FocusState private var upNextFocused: Bool
    @State private var lastHiddenSeekKeyPressDate = Date.distantPast
    @FocusState private var wakeSurfaceFocused: Bool

    private var upNextActive: Bool {
        guard nextEpisodeTitle != nil, !upNextDismissed, !showOptions, let engine, engine.durationMs > 0 else { return false }
        if markers.contains(where: { $0.kind == .credits && engine.currentTimeMs >= $0.startMillis }) { return true }
        return engine.durationMs - engine.currentTimeMs < 20_000
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let engine {
                TVVLCDrawableView(engine: engine)
                    .ignoresSafeArea()

                if !showChrome, !showOptions, !upNextActive {
                    PlayerWakeSurface(
                        onSelect: {
                            engine.togglePlayPause()
                            revealChrome()
                        }
                    )
                        .focused($wakeSurfaceFocused)
                        .onAppear { wakeSurfaceFocused = true }
                }

                EnveTVPlayerChrome(
                    title: title,
                    engine: engine,
                    mediaVersions: mediaVersions,
                    qualityOptions: PlexVideoQuality.allCases,
                    audioTracks: audioTracks,
                    subtitleTracks: subtitleTracks,
                    selectedMediaIndex: currentMediaIndex,
                    selectedQuality: currentQuality,
                    selectedAudioID: currentAudioID,
                    selectedSubtitleID: currentSubtitleID,
                    chapters: chapters,
                    markers: markers,
                    hasNextEpisode: nextEpisodeTitle != nil,
                    bifURL: bifURL,
                    playbackRates: TVVLCPlayerEngine.playbackRates,
                    isVisible: showChrome || showOptions,
                    showOptions: $showOptions,
                    onSelectVersion: onSelectVersion,
                    onSelectQuality: onSelectQuality,
                    onSelectAudio: onSelectAudio,
                    onSelectSubtitle: onSelectSubtitle,
                    onPlayNext: onPlayNext,
                    onDismiss: onExit,
                    onInteraction: revealChrome
                )

                if upNextActive {
                    UpNextCard_tvOS(
                        title: nextEpisodeTitle ?? "",
                        secondsRemaining: max(0, (engine.durationMs - engine.currentTimeMs) / 1000),
                        isFocused: $upNextFocused,
                        onPlayNow: onPlayNext
                    )
                    .zIndex(5)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                PlayerDirectionalPressLayer(
                    isEnabled: !showOptions && (!showChrome || hiddenHeldSeekTask != nil),
                    onBegan: { direction in handleHiddenDirectionalPressBegan(direction, engine: engine) },
                    onEnded: { _ in stopHiddenHeldSeek() }
                )
                .frame(width: 0, height: 0)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: upNextActive)
        .onChange(of: upNextActive) { _, active in
            if active { upNextFocused = true }
        }
        .onAppear {
            let engine = TVVLCPlayerEngine(
                url: url,
                headers: headers,
                startMs: startMs,
                preferredAudioID: currentAudioID,
                preferredSubtitleID: currentSubtitleID
            )
            engine.onProgress = onProgress
            engine.onEnded = onEnded
            engine.onPlayingChanged = onPlayingChanged
            self.engine = engine
            engine.play()
            revealChrome()
        }
        .onDisappear {
            hideChromeTask?.cancel()
            stopHiddenHeldSeek()
            engine?.teardown()
            engine = nil
        }
        .onMoveCommand { direction in
            guard !showChrome, !showOptions, let engine else { return }
            guard !shouldIgnoreHiddenMoveCommandAfterKeyPress() else { return }
            handleHiddenPlayerMove(direction, engine: engine)
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat, .up]) { press in
            handleHiddenSeekKeyPress(press, engine: engine)
        }
        .onKeyPress(.return) {
            guard !showChrome, !showOptions, !upNextActive else { return .ignored }
            engine?.togglePlayPause()
            revealChrome()
            return .handled
        }
        .onPlayPauseCommand {
            engine?.togglePlayPause()
            revealChrome()
        }
        .onTapGesture { revealChrome() }
        .onChange(of: engine?.isPlaying ?? false) { _, playing in
            revealChrome()
            if playing {
                scheduleChromeHide()
            } else {
                hideChromeTask?.cancel()
            }
        }
        .onChange(of: showOptions) { oldValue, newValue in
            if oldValue, !newValue { suppressExitBriefly() }
        }
        .onExitCommand {
            if upNextActive {
                upNextDismissed = true
            } else if showOptions {
                suppressExitBriefly()
                showOptions = false
                revealChrome()
            } else if suppressNextExit {
                suppressNextExit = false
                if showChrome {
                    hideChrome()
                } else {
                    revealChrome()
                }
            } else if showChrome {
                hideChrome()
            } else {
                onExit()
            }
        }
    }

    private func revealChrome() {
        showChrome = true
        wakeSurfaceFocused = false
        hideChromeTask?.cancel()
        guard engine?.isPlaying == true else { return }
        scheduleChromeHide()
    }

    private func hideChrome() {
        showChrome = false
        showOptions = false
        hideChromeTask?.cancel()
        wakeSurfaceFocused = true
        DispatchQueue.main.async { wakeSurfaceFocused = true }
    }

    private func handleHiddenPlayerMove(_ direction: MoveCommandDirection, engine: TVVLCPlayerEngine) {
        switch direction {
        case .left:
            engine.jump(by: -hiddenSeekRepeater.step(for: .left))
        case .right:
            engine.jump(by: hiddenSeekRepeater.step(for: .right))
        default:
            hiddenSeekRepeater.reset()
            break
        }
        revealChrome()
    }

    private func handleHiddenSeekKeyPress(_ press: KeyPress, engine: TVVLCPlayerEngine?) -> KeyPress.Result {
        if press.phase == .up {
            guard hiddenHeldSeekTask != nil else { return .ignored }
            stopHiddenHeldSeek()
            return .handled
        }
        guard !showOptions, let engine, !showChrome || hiddenHeldSeekTask != nil else { return .ignored }
        guard let direction = seekDirection(for: press.key) else { return .ignored }
        lastHiddenSeekKeyPressDate = Date()
        if press.phase == .down {
            beginHiddenHeldSeek(direction, engine: engine)
        }
        return .handled
    }

    private func handleHiddenDirectionalPressBegan(_ direction: PlayerSeekDirection, engine: TVVLCPlayerEngine?) {
        guard !showOptions, let engine, !showChrome || hiddenHeldSeekTask != nil else { return }
        lastHiddenSeekKeyPressDate = Date()
        beginHiddenHeldSeek(direction, engine: engine)
    }

    private func beginHiddenHeldSeek(_ direction: PlayerSeekDirection, engine: TVVLCPlayerEngine) {
        if hiddenHeldSeekDirection == direction, hiddenHeldSeekTask != nil { return }
        stopHiddenHeldSeek(resetRepeater: false)
        hiddenHeldSeekDirection = direction
        engine.jump(by: direction == .left ? -hiddenSeekRepeater.step(for: .left) : hiddenSeekRepeater.step(for: .right))
        revealChrome()
        hiddenHeldSeekTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            while !Task.isCancelled {
                engine.jump(by: direction == .left ? -hiddenSeekRepeater.step(for: .left) : hiddenSeekRepeater.step(for: .right))
                revealChrome()
                try? await Task.sleep(for: .milliseconds(220))
            }
        }
    }

    private func stopHiddenHeldSeek(resetRepeater: Bool = true) {
        hiddenHeldSeekTask?.cancel()
        hiddenHeldSeekTask = nil
        hiddenHeldSeekDirection = nil
        if resetRepeater { hiddenSeekRepeater.reset() }
    }

    private func shouldIgnoreHiddenMoveCommandAfterKeyPress() -> Bool {
        Date().timeIntervalSince(lastHiddenSeekKeyPressDate) < 0.12
    }

    private func scheduleChromeHide() {
        hideChromeTask?.cancel()
        hideChromeTask = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if !showOptions, engine?.isPlaying == true {
                    showChrome = false
                    wakeSurfaceFocused = true
                }
            }
        }
    }

    private func suppressExitBriefly() {
        suppressNextExit = true
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            await MainActor.run { suppressNextExit = false }
        }
    }
}

// Full-screen player for a raw PlaybackSource (Files tab — WebDAV/TorBox/
// Premiumize). No library item, so no progress reporting or track metadata;
// VLC still exposes its runtime tracks through the chrome.
struct FilePlayerView_tvOS: View {
    let source: PlaybackSource
    let title: String
    let onDismiss: () -> Void

    @AppStorage("enveplex.vlcEnabled") private var vlcEnabled = true

    private static let avkitContainers: Set<String> = ["mp4", "m4v", "mov", "hls", "m3u8"]

    private var useVLC: Bool {
        guard vlcEnabled, !source.isHLS else { return false }
        guard let container = source.container?.lowercased(), !container.isEmpty else { return true }
        return !Self.avkitContainers.contains(container)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if useVLC {
                EnveTVVLCVideoPlayer(
                    title: title,
                    url: source.url,
                    headers: source.headers,
                    startMs: 0,
                    onProgress: { _ in },
                    onEnded: onDismiss,
                    onExit: onDismiss
                )
            } else {
                EnveTVVideoPlayer(
                    title: title,
                    url: source.url,
                    headers: source.headers,
                    startMs: 0,
                    onProgress: { _ in },
                    onEnded: onDismiss,
                    onExit: onDismiss
                )
            }
        }
        .ignoresSafeArea()
    }
}

#if DEBUG
struct DebugVideoPlayerHarness_tvOS: View {
    private let sampleURL = URL(string: ProcessInfo.processInfo.environment["ENVE_DEBUG_PLAYER_URL"]
        ?? "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8")!
    @State private var selectedAudioID = 1
    @State private var selectedSubtitleID = PlexVideoTrack.subtitlesOffID
    @State private var selectedQuality = PlexVideoQuality.auto

    var body: some View {
        if ProcessInfo.processInfo.arguments.contains("-EnveDebugVLC") {
            EnveTVVLCVideoPlayer(
                title: "VLC Player Test",
                url: sampleURL,
                startMs: 0,
                onProgress: { _ in },
                onEnded: {},
                onExit: {}
            )
        } else {
            avPlayer
        }
    }

    private var avPlayer: some View {
        EnveTVVideoPlayer(
            title: "Player UX Test",
            url: sampleURL,
            startMs: 0,
            audioTracks: [
                PlexVideoTrack(
                    id: 1,
                    kind: .audio,
                    isDefault: true,
                    isSelected: true,
                    language: "English",
                    languageCode: "eng",
                    displayTitle: "English",
                    codec: "AAC",
                    isForced: false
                )
            ],
            subtitleTracks: [
                PlexVideoTrack(
                    id: 2,
                    kind: .subtitle,
                    isDefault: false,
                    isSelected: false,
                    language: "English",
                    languageCode: "eng",
                    displayTitle: "English",
                    codec: "VTT",
                    isForced: false
                )
            ],
            markers: [
                PlexMarker(kind: .intro, startMillis: 0, endMillis: 60_000)
            ],
            currentQuality: selectedQuality,
            currentAudioID: selectedAudioID,
            currentSubtitleID: selectedSubtitleID,
            onProgress: { _ in },
            onEnded: {},
            onExit: {},
            onSelectAudio: { selectedAudioID = $0 },
            onSelectSubtitle: { selectedSubtitleID = $0 },
            onSelectQuality: { selectedQuality = $0 }
        )
    }
}
#endif

@MainActor
protocol TVPlaybackEngine: AnyObject {
    var currentTimeMs: Int { get set }
    var durationMs: Int { get set }
    var isPlaying: Bool { get set }
    var isBuffering: Bool { get set }
    var rate: Float { get set }
    var errorMessage: String? { get set }
    var runtimeAudioTracks: [PlexVideoTrack] { get set }
    var runtimeSubtitleTracks: [PlexVideoTrack] { get set }
    var runtimeSelectedAudioID: Int? { get set }
    var runtimeSelectedSubtitleID: Int { get set }

    static var playbackRates: [Float] { get }

    func play()
    func pause()
    func togglePlayPause()
    func jump(by seconds: Int)
    func seek(toMs ms: Int)
    func setRate(_ newRate: Float)
    func selectRuntimeAudio(id: Int)
    func selectRuntimeSubtitle(id: Int)
}

extension TVPlaybackEngine {
    func selectRuntimeAudio(id: Int) {}
    func selectRuntimeSubtitle(id: Int) {}
}

@MainActor
@Observable
final class TVPlayerEngine: TVPlaybackEngine {
    let player: AVPlayer
    var currentTimeMs = 0
    var durationMs = 0
    var isPlaying = false
    var isBuffering = false
    var rate: Float = 1
    var errorMessage: String?
    var runtimeAudioTracks: [PlexVideoTrack] = []
    var runtimeSubtitleTracks: [PlexVideoTrack] = []
    var runtimeSelectedAudioID: Int?
    var runtimeSelectedSubtitleID = PlexVideoTrack.subtitlesOffID

    var onProgress: ((Int) -> Void)?
    var onEnded: (() -> Void)?
    var onPlayingChanged: ((Bool) -> Void)?

    static let playbackRates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObserver: NSKeyValueObservation?
    private var itemStatusObserver: NSKeyValueObservation?
    private var stalledObserver: NSObjectProtocol?
    private var lastReportedSecond = -1
    private var wantsToPlay = false
    private var seekGeneration = 0
    private var isSeeking = false

    init(url: URL, headers: [String: String], startMs: Int) {
        let asset = AVURLAsset(url: url, options: headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        player = AVPlayer(playerItem: item)
        player.defaultRate = rate
        attach()
        if startMs > 0 { seek(toMs: startMs) }
    }

    func play() {
        wantsToPlay = true
        if isSeeking {
            isBuffering = true
            return
        }
        player.play()
    }

    func pause() {
        wantsToPlay = false
        isBuffering = false
        player.pause()
        setPlaying(false)
    }

    func togglePlayPause() {
        wantsToPlay ? pause() : play()
    }

    func seek(toMs ms: Int) {
        let clamped = max(0, min(ms, durationMs > 0 ? durationMs : ms))
        currentTimeMs = clamped
        seekGeneration += 1
        let generation = seekGeneration
        isSeeking = true
        isBuffering = wantsToPlay
        player.pause()
        player.seek(to: CMTime(value: CMTimeValue(clamped), timescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            Task { @MainActor in
                guard let self, generation == self.seekGeneration else { return }
                self.isSeeking = false
                self.isBuffering = false
                if finished, self.wantsToPlay { self.player.play() }
            }
        }
        onProgress?(clamped)
    }

    func jump(by seconds: Int) {
        seek(toMs: currentTimeMs + seconds * 1000)
    }

    func setRate(_ newRate: Float) {
        rate = newRate
        player.defaultRate = newRate
        if isPlaying { player.rate = newRate }
    }

    func teardown() {
        wantsToPlay = false
        seekGeneration += 1
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let stalledObserver { NotificationCenter.default.removeObserver(stalledObserver) }
        statusObserver?.invalidate()
        itemStatusObserver?.invalidate()
        timeObserver = nil
        endObserver = nil
        stalledObserver = nil
        statusObserver = nil
        itemStatusObserver = nil
        player.pause()
    }

    private func attach() {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor in self?.tick(time) }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: player.currentItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onEnded?() }
        }

        itemStatusObserver = player.currentItem?.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                if item.status == .failed {
                    self?.errorMessage = item.error?.localizedDescription ?? "The stream could not be loaded."
                }
            }
        }

        stalledObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: player.currentItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isBuffering = self?.wantsToPlay == true
            }
        }

        statusObserver = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            Task { @MainActor in
                guard let self else { return }
                self.setPlaying(player.timeControlStatus == .playing)
                self.isBuffering = self.wantsToPlay
                    && (self.isSeeking || player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
            }
        }
    }

    private func setPlaying(_ playing: Bool) {
        guard isPlaying != playing else { return }
        isPlaying = playing
        onPlayingChanged?(playing)
    }

    private func tick(_ time: CMTime) {
        guard !isSeeking, time.seconds.isFinite else { return }
        currentTimeMs = max(0, Int(time.seconds * 1000))
        if let duration = player.currentItem?.duration.seconds, duration.isFinite {
            durationMs = max(0, Int(duration * 1000))
        }

        let second = currentTimeMs / 1000
        if second != lastReportedSecond, second % 5 == 0 {
            lastReportedSecond = second
            onProgress?(currentTimeMs)
        }
    }
}

@MainActor
@Observable
final class TVVLCPlayerEngine: NSObject, TVPlaybackEngine, VLCMediaPlayerDelegate {
    let player = VLCMediaPlayer()
    var currentTimeMs = 0
    var durationMs = 0
    var isPlaying = false
    var isBuffering = true
    var rate: Float = 1
    var errorMessage: String?
    var runtimeAudioTracks: [PlexVideoTrack] = []
    var runtimeSubtitleTracks: [PlexVideoTrack] = []
    var runtimeSelectedAudioID: Int?
    var runtimeSelectedSubtitleID = PlexVideoTrack.subtitlesOffID

    var onProgress: ((Int) -> Void)?
    var onEnded: (() -> Void)?
    var onPlayingChanged: ((Bool) -> Void)?

    static let playbackRates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    private let startMs: Int
    private let preferredAudioID: Int?
    private let preferredSubtitleID: Int
    private var didSeekToStart = false
    private var didApplyInitialAudio = false
    private var didApplyInitialSubtitle = false
    private var wantsToPlay = false
    private var lastProgressAt = Date()
    private var bufferingTask: Task<Void, Never>?
    private var isTearingDown = false
    private var pendingSeekMs: Int?
    private var seekStartedAt = Date.distantPast
    private var lastReportedSecond = -1

    init(
        url: URL,
        headers: [String: String],
        startMs: Int,
        preferredAudioID: Int?,
        preferredSubtitleID: Int
    ) {
        self.startMs = startMs
        self.preferredAudioID = preferredAudioID
        self.preferredSubtitleID = preferredSubtitleID
        super.init()

        let media = VLCMedia(url: url)
        media.addOptions([
            "network-caching": 3000,
            "http-reconnect": true
        ])
        for (key, value) in headers {
            media.addOption(":http-header=\(key): \(value)")
        }
        player.media = media
        player.delegate = self
        bufferingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { return }
                if self.wantsToPlay, self.errorMessage == nil,
                   Date().timeIntervalSince(self.lastProgressAt) >= 2 {
                    self.isBuffering = true
                }
            }
        }
    }

    func play() {
        wantsToPlay = true
        lastProgressAt = Date()
        isBuffering = player.state == .opening || player.state == .buffering
        player.play()
        if player.rate != rate { player.rate = rate }
        setPlaying(true)
    }

    func pause() {
        wantsToPlay = false
        isBuffering = false
        player.pause()
        setPlaying(false)
    }

    func togglePlayPause() {
        isPlaying ? pause() : play()
    }

    func seek(toMs ms: Int) {
        let clamped = max(0, min(ms, durationMs > 0 ? durationMs : ms))
        currentTimeMs = clamped
        pendingSeekMs = clamped
        seekStartedAt = Date()
        lastProgressAt = Date()
        player.time = VLCTime(int: Int32(clamped))
        onProgress?(clamped)
    }

    func jump(by seconds: Int) {
        seek(toMs: currentTimeMs + seconds * 1000)
    }

    func setRate(_ newRate: Float) {
        rate = newRate
        player.rate = newRate
    }

    func selectRuntimeAudio(id: Int) {
        runtimeSelectedAudioID = id
        player.currentAudioTrackIndex = Int32(id)
    }

    func selectRuntimeSubtitle(id: Int) {
        runtimeSelectedSubtitleID = id
        player.currentVideoSubTitleIndex = id == PlexVideoTrack.subtitlesOffID ? -1 : Int32(id)
    }

    func teardown() {
        wantsToPlay = false
        bufferingTask?.cancel()
        bufferingTask = nil
        isTearingDown = true
        player.stop()
        player.delegate = nil
    }

    nonisolated func mediaPlayerTimeChanged(_ notification: Notification) {
        guard let player = notification.object as? VLCMediaPlayer else { return }
        let current = Int(player.time.intValue)
        let duration = Int(player.media?.length.intValue ?? 0)
        let audioTracks = readAudioTracks(player)
        let subtitleTracks = readSubtitleTracks(player)
        let currentAudio = Int(player.currentAudioTrackIndex)
        let currentSubtitle = Int(player.currentVideoSubTitleIndex)
        Task { @MainActor in
            if let target = self.pendingSeekMs {
                // VLC can emit timestamps queued before the seek.
                let elapsed = Date().timeIntervalSince(self.seekStartedAt)
                let forwardTolerance = 1500 + Int(elapsed * 1000 * Double(self.rate))
                guard (current >= target - 1500 && current <= target + forwardTolerance) || elapsed >= 5 else { return }
                self.pendingSeekMs = nil
            }
            if current != self.currentTimeMs {
                self.lastProgressAt = Date()
                self.isBuffering = false
            }
            self.currentTimeMs = max(0, current)
            if duration > 0 { self.durationMs = duration }
            self.updateRuntimeTracks(
                audioTracks: audioTracks,
                subtitleTracks: subtitleTracks,
                currentAudio: currentAudio,
                currentSubtitle: currentSubtitle
            )
            self.seekToStartIfNeeded()
            let second = self.currentTimeMs / 1000
            if second != self.lastReportedSecond, second % 5 == 0 {
                self.lastReportedSecond = second
                self.onProgress?(self.currentTimeMs)
            }
        }
    }

    nonisolated func mediaPlayerStateChanged(_ notification: Notification) {
        guard let player = notification.object as? VLCMediaPlayer else { return }
        let state = player.state
        let duration = Int(player.media?.length.intValue ?? 0)
        let audioTracks = readAudioTracks(player)
        let subtitleTracks = readSubtitleTracks(player)
        let currentAudio = Int(player.currentAudioTrackIndex)
        let currentSubtitle = Int(player.currentVideoSubTitleIndex)
        Task { @MainActor in
            if duration > 0 { self.durationMs = duration }
            self.updateRuntimeTracks(
                audioTracks: audioTracks,
                subtitleTracks: subtitleTracks,
                currentAudio: currentAudio,
                currentSubtitle: currentSubtitle
            )
            switch state {
            case .opening, .buffering:
                self.isBuffering = self.wantsToPlay
            case .playing:
                self.lastProgressAt = Date()
                self.isBuffering = false
                self.errorMessage = nil
                self.seekToStartIfNeeded()
                self.setPlaying(true)
            case .paused:
                self.isBuffering = false
                self.setPlaying(false)
            case .stopped, .ended:
                self.wantsToPlay = false
                self.isBuffering = false
                self.setPlaying(false)
                if !self.isTearingDown {
                    self.onEnded?()
                }
            case .error:
                self.isBuffering = false
                self.setPlaying(false)
                self.errorMessage = "VLC could not decode or load this stream."
            default:
                break
            }
        }
    }

    private func seekToStartIfNeeded() {
        guard !didSeekToStart, startMs > 1_000, player.isSeekable else { return }
        didSeekToStart = true
        seek(toMs: startMs)
    }

    private func setPlaying(_ playing: Bool) {
        guard isPlaying != playing else { return }
        isPlaying = playing
        onPlayingChanged?(playing)
    }

    private func updateRuntimeTracks(
        audioTracks: [PlexVideoTrack],
        subtitleTracks: [PlexVideoTrack],
        currentAudio: Int,
        currentSubtitle: Int
    ) {
        if !audioTracks.isEmpty, runtimeAudioTracks != audioTracks {
            runtimeAudioTracks = audioTracks
        }
        if runtimeSubtitleTracks != subtitleTracks {
            runtimeSubtitleTracks = subtitleTracks
        }
        if currentAudio != -1 {
            runtimeSelectedAudioID = currentAudio
        }
        runtimeSelectedSubtitleID = currentSubtitle == -1 ? PlexVideoTrack.subtitlesOffID : currentSubtitle
        applyInitialRuntimeSelectionsIfNeeded()
    }

    private func applyInitialRuntimeSelectionsIfNeeded() {
        if !didApplyInitialAudio {
            if let preferredAudioID {
                if runtimeAudioTracks.contains(where: { $0.id == preferredAudioID }) {
                    didApplyInitialAudio = true
                    selectRuntimeAudio(id: preferredAudioID)
                }
            } else {
                didApplyInitialAudio = true
            }
        }

        if !didApplyInitialSubtitle {
            if preferredSubtitleID == PlexVideoTrack.subtitlesOffID {
                didApplyInitialSubtitle = true
                selectRuntimeSubtitle(id: PlexVideoTrack.subtitlesOffID)
            } else if runtimeSubtitleTracks.contains(where: { $0.id == preferredSubtitleID }) {
                didApplyInitialSubtitle = true
                selectRuntimeSubtitle(id: preferredSubtitleID)
            }
        }
    }

    private nonisolated func readAudioTracks(_ player: VLCMediaPlayer) -> [PlexVideoTrack] {
        zip(
            player.audioTrackIndexes.compactMap { ($0 as? NSNumber)?.intValue },
            player.audioTrackNames.compactMap { $0 as? String }
        )
        .filter { $0.0 != -1 }
        .map { id, name in
            PlexVideoTrack(
                id: id,
                kind: .audio,
                isDefault: false,
                isSelected: false,
                language: nil,
                languageCode: nil,
                displayTitle: cleanVLCTrackName(name, fallback: "Audio \(id)"),
                codec: nil,
                isForced: false
            )
        }
    }

    private nonisolated func readSubtitleTracks(_ player: VLCMediaPlayer) -> [PlexVideoTrack] {
        zip(
            player.videoSubTitlesIndexes.compactMap { ($0 as? NSNumber)?.intValue },
            player.videoSubTitlesNames.compactMap { $0 as? String }
        )
        .filter { $0.0 != -1 }
        .map { id, name in
            PlexVideoTrack(
                id: id,
                kind: .subtitle,
                isDefault: false,
                isSelected: false,
                language: nil,
                languageCode: nil,
                displayTitle: cleanVLCTrackName(name, fallback: "Subtitle \(id)"),
                codec: nil,
                isForced: false
            )
        }
    }

    private nonisolated func cleanVLCTrackName(_ name: String, fallback: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return fallback }
        return trimmed
            .replacingOccurrences(of: "Track ", with: "", options: [.anchored, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private final class TVVLCDrawableUIView: UIView {}

private struct TVVLCDrawableView: UIViewRepresentable {
    let engine: TVVLCPlayerEngine

    func makeUIView(context: Context) -> TVVLCDrawableUIView {
        let view = TVVLCDrawableUIView()
        view.backgroundColor = .black
        engine.player.drawable = view
        return view
    }

    func updateUIView(_ uiView: TVVLCDrawableUIView, context: Context) {
        if engine.player.drawable as? TVVLCDrawableUIView !== uiView {
            engine.player.drawable = uiView
        }
    }

    static func dismantleUIView(_ uiView: TVVLCDrawableUIView, coordinator: ()) {}
}

private struct PlayerDirectionalPressLayer: UIViewRepresentable {
    var isEnabled = true
    var onPan: ((UIGestureRecognizer.State, CGFloat, CGFloat) -> Void)? = nil
    let onBegan: (PlayerSeekDirection) -> Void
    let onEnded: (PlayerSeekDirection) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.isEnabled = isEnabled
        context.coordinator.onPan = onPan
        context.coordinator.onBegan = onBegan
        context.coordinator.onEnded = onEnded
        DispatchQueue.main.async {
            context.coordinator.installIfNeeded(in: uiView.window)
        }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.isDismantled = true
        coordinator.uninstall()
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isDismantled = false
        var isEnabled = true
        var onPan: ((UIGestureRecognizer.State, CGFloat, CGFloat) -> Void)?
        var onBegan: (PlayerSeekDirection) -> Void = { _ in }
        var onEnded: (PlayerSeekDirection) -> Void = { _ in }

        private weak var installedWindow: UIView?
        private var leftRecognizer: UILongPressGestureRecognizer?
        private var rightRecognizer: UILongPressGestureRecognizer?
        private var panRecognizer: UIPanGestureRecognizer?

        func installIfNeeded(in window: UIView?) {
            guard !isDismantled, installedWindow !== window else { return }
            uninstall()
            guard let window else { return }

            let left = recognizer(pressType: .leftArrow, action: #selector(handleLeftPress(_:)))
            let right = recognizer(pressType: .rightArrow, action: #selector(handleRightPress(_:)))
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
            pan.delegate = self
            pan.cancelsTouchesInView = true
            window.addGestureRecognizer(pan)
            panRecognizer = pan
            window.addGestureRecognizer(left)
            window.addGestureRecognizer(right)
            installedWindow = window
            leftRecognizer = left
            rightRecognizer = right
        }

        func uninstall() {
            if let leftRecognizer {
                installedWindow?.removeGestureRecognizer(leftRecognizer)
            }
            if let rightRecognizer {
                installedWindow?.removeGestureRecognizer(rightRecognizer)
            }
            if let panRecognizer { installedWindow?.removeGestureRecognizer(panRecognizer) }
            panRecognizer = nil
            installedWindow = nil
            leftRecognizer = nil
            rightRecognizer = nil
        }

        private func recognizer(pressType: UIPress.PressType, action: Selector) -> UILongPressGestureRecognizer {
            let recognizer = UILongPressGestureRecognizer(target: self, action: action)
            recognizer.allowedPressTypes = [NSNumber(value: pressType.rawValue)]
            recognizer.allowedTouchTypes = []
            recognizer.delegate = self
            recognizer.minimumPressDuration = 0
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            return recognizer
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard isEnabled else { return false }
            if let pan = gestureRecognizer as? UIPanGestureRecognizer {
                let velocity = pan.velocity(in: installedWindow)
                return onPan != nil && abs(velocity.x) > abs(velocity.y)
            }
            return true
        }

        @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard let window = installedWindow else { return }
            onPan?(recognizer.state, recognizer.translation(in: window).x, window.bounds.width)
        }

        @objc private func handleLeftPress(_ recognizer: UILongPressGestureRecognizer) {
            handle(recognizer, direction: .left)
        }

        @objc private func handleRightPress(_ recognizer: UILongPressGestureRecognizer) {
            handle(recognizer, direction: .right)
        }

        private func handle(_ recognizer: UILongPressGestureRecognizer, direction: PlayerSeekDirection) {
            switch recognizer.state {
            case .began:
                onBegan(direction)
            case .ended, .cancelled, .failed:
                onEnded(direction)
            default:
                break
            }
        }
    }
}

private struct PlayerWakeSurface: View {
    let onSelect: () -> Void

    var body: some View {
        Rectangle()
            .fill(.black.opacity(0.001))
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .focusable(true)
            .onTapGesture(perform: onSelect)
            .onKeyPress(.return) {
                onSelect()
                return .handled
            }
    }
}

private final class TVPlayerLayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

private struct TVPlayerLayerView: UIViewRepresentable {
    let engine: TVPlayerEngine

    func makeUIView(context: Context) -> TVPlayerLayerUIView {
        let view = TVPlayerLayerUIView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = engine.player
        return view
    }

    func updateUIView(_ uiView: TVPlayerLayerUIView, context: Context) {
        uiView.playerLayer.player = engine.player
    }
}

// MARK: - Visible chrome (fresh Apple-TV/Plex-style shell)
//
// Design model distilled from Apple TV's native player, Plex, Infuse, and
// Jellyfin/Swiftfin: content stays primary under a light scrim; a bottom-anchored
// transport cluster with the scrubber as the always-default focus; small subtle
// glyph controls; and a dedicated tabbed sheet for Subtitles / Audio / Quality /
// Speed / Version so dual-audio + subtitle switching (anime) is two presses away.

private enum OptionsTab: Hashable {
    case subtitles, audio, quality, speed, version, chapters

    var title: String {
        switch self {
        case .subtitles: return "Subtitles"
        case .audio: return "Audio"
        case .quality: return "Quality"
        case .speed: return "Speed"
        case .version: return "Version"
        case .chapters: return "Chapters"
        }
    }
}

private enum PlayerSeekDirection: Sendable {
    case left, right
}

private func seekDirection(for key: KeyEquivalent) -> PlayerSeekDirection? {
    switch key {
    case .leftArrow: return .left
    case .rightArrow: return .right
    default: return nil
    }
}

private struct PlayerSeekRepeatTracker {
    private var lastDirection: PlayerSeekDirection?
    private var lastSeekDate = Date.distantPast
    private var repeatCount = 0

    mutating func step(for direction: PlayerSeekDirection) -> Int {
        let now = Date()
        if direction == lastDirection, now.timeIntervalSince(lastSeekDate) < 0.55 {
            repeatCount += 1
        } else {
            repeatCount = 0
        }
        lastDirection = direction
        lastSeekDate = now

        switch repeatCount {
        case 0...1: return 10
        case 2...4: return 30
        default: return 60
        }
    }

    mutating func reset() {
        lastDirection = nil
        repeatCount = 0
        lastSeekDate = .distantPast
    }
}

private struct EnveTVPlayerChrome<Engine: TVPlaybackEngine>: View {
    let title: String
    let engine: Engine
    let mediaVersions: [PlexMediaVersion]
    let qualityOptions: [PlexVideoQuality]
    let audioTracks: [PlexVideoTrack]
    let subtitleTracks: [PlexVideoTrack]
    let selectedMediaIndex: Int
    let selectedQuality: PlexVideoQuality
    let selectedAudioID: Int?
    let selectedSubtitleID: Int
    let chapters: [PlexChapter]
    let markers: [PlexMarker]
    let hasNextEpisode: Bool
    let bifURL: URL?
    let playbackRates: [Float]
    let isVisible: Bool
    @Binding var showOptions: Bool
    let onSelectVersion: (Int) -> Void
    let onSelectQuality: (PlexVideoQuality) -> Void
    let onSelectAudio: (Int) -> Void
    let onSelectSubtitle: (Int) -> Void
    let onPlayNext: () -> Void
    let onDismiss: () -> Void
    let onInteraction: () -> Void

    @FocusState private var focusedControl: Control?
    @State private var optionsTab: OptionsTab = .subtitles
    @State private var seekRepeater = PlayerSeekRepeatTracker()
    @State private var heldSeekDirection: PlayerSeekDirection?
    @State private var heldSeekTask: Task<Void, Never>?
    @State private var lastSeekKeyPressDate = Date.distantPast
    @State private var bif: BIFThumbnailLoader?
    @State private var scrubOriginMs: Int?
    @State private var scrubPreviewMs: Int?
    @State private var resumeAfterScrub = false

    private enum Control: Hashable { case skipBack, play, skipForward, skipIntro, next, options, slider }

    var body: some View {
        ZStack {
            PlayerDirectionalPressLayer(
                isEnabled: isVisible && !showOptions && focusedControl == .slider,
                onPan: handleScrubPan,
                onBegan: handleDirectionalPressBegan,
                onEnded: { _ in stopHeldSeek() }
            )
            .frame(width: 0, height: 0)

            if isVisible && !showOptions {
                scrim

                VStack(alignment: .leading, spacing: 0) {
                    titleBlock
                    Spacer()
                    transportCluster
                }
                .padding(.horizontal, 80)
                .padding(.top, 56)
                .padding(.bottom, 52)
                .transition(.opacity)
            }

            statusOverlay
                .allowsHitTesting(false)

            if showOptions {
                TVPlaybackOptionsPanel(
                    initialTab: optionsTab,
                    title: title,
                    mediaVersions: mediaVersions,
                    qualityOptions: qualityOptions,
                    audioTracks: effectiveAudioTracks,
                    subtitleTracks: effectiveSubtitleTracks,
                    selectedMediaIndex: selectedMediaIndex,
                    selectedQuality: selectedQuality,
                    selectedAudioID: effectiveSelectedAudioID,
                    selectedSubtitleID: effectiveSelectedSubtitleID,
                    playbackRates: playbackRates,
                    selectedRate: engine.rate,
                    chapters: chapters,
                    currentTimeMs: engine.currentTimeMs,
                    onSelectVersion: onSelectVersion,
                    onSelectQuality: onSelectQuality,
                    onSelectAudio: { id in
                        if usesRuntimeAudioTracks { engine.selectRuntimeAudio(id: id) } else { onSelectAudio(id) }
                        onInteraction()
                    },
                    onSelectSubtitle: { id in
                        if usesRuntimeSubtitleTracks { engine.selectRuntimeSubtitle(id: id) } else { onSelectSubtitle(id) }
                        onInteraction()
                    },
                    onSelectRate: { rate in engine.setRate(rate); onInteraction() },
                    onSelectChapter: { ms in engine.seek(toMs: ms); showOptions = false; onInteraction() },
                    onDismiss: { showOptions = false; onInteraction() }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.22), value: isVisible)
        .animation(.easeInOut(duration: 0.24), value: showOptions)
        .onAppear {
            focusSlider()
            if bif == nil, let bifURL {
                let loader = BIFThumbnailLoader(url: bifURL)
                loader.loadIfNeeded()
                bif = loader
            }
        }
        .onChange(of: isVisible) { _, visible in if visible { focusSlider() } }
        .onChange(of: showOptions) { _, open in if !open { focusSlider() } }
        .onMoveCommand { direction in
            guard isVisible, !showOptions else { return }
            onInteraction()
            switch direction {
            case .up:
                if focusedControl == .slider { focusedControl = .play }
            case .down:
                focusedControl = .slider
            case .left:
                if focusedControl == .slider {
                    guard !shouldIgnoreMoveCommandAfterKeyPress() else { return }
                    seek(.left)
                }
            case .right:
                if focusedControl == .slider {
                    guard !shouldIgnoreMoveCommandAfterKeyPress() else { return }
                    seek(.right)
                }
            @unknown default:
                break
            }
        }
        .onKeyPress(.return) {
            guard isVisible, !showOptions else { return .ignored }
            activate()
            return .handled
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat, .up]) { press in
            handleSeekKeyPress(press)
        }
        .onDisappear {
            stopHeldSeek()
            scrubOriginMs = nil
            scrubPreviewMs = nil
            resumeAfterScrub = false
        }
        .defaultFocus($focusedControl, .slider)
        .focusSection()
    }

    // MARK: Pieces

    private var scrim: some View {
        LinearGradient(
            colors: [.black.opacity(0.3), .clear, .clear, .black.opacity(0.6)],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(statusLine)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
        }
    }

    private var transportCluster: some View {
        VStack(spacing: 24) {
            ZStack {
                HStack(spacing: 26) {
                    glyph("gobackward.15", .skipBack, size: 50) { engine.jump(by: -15) }
                    glyph(engine.isPlaying ? "pause.fill" : "play.fill", .play, size: 62) { engine.togglePlayPause() }
                    glyph("goforward.15", .skipForward, size: 50) { engine.jump(by: 15) }
                    if hasNextEpisode {
                        glyph("forward.end.fill", .next, size: 50) { onPlayNext() }
                    }
                    if let skip = activeSkipMarker {
                        skipMarkerButton(skip.marker, label: skip.label)
                    }
                }
                HStack {
                    Spacer()
                    glyph("captions.bubble", .options, size: 50) { openOptions(.subtitles) }
                }
            }

            HStack(spacing: 20) {
                Text(formatTime(scrubPreviewMs ?? engine.currentTimeMs))
                    .frame(width: 124, alignment: .leading)
                    .monospacedDigit()

                Button {
                    engine.togglePlayPause()
                    onInteraction()
                } label: {
                    TVScrubberBar(
                        currentMs: scrubPreviewMs ?? engine.currentTimeMs,
                        durationMs: engine.durationMs,
                        isFocused: focusedControl == .slider,
                        chapters: chapters,
                        preview: (focusedControl == .slider) ? bif?.thumbnail(atMs: scrubPreviewMs ?? engine.currentTimeMs) : nil
                    )
                    .frame(height: 34)
                }
                .buttonStyle(.bare)
                .focused($focusedControl, equals: .slider)
                .accessibilityIdentifier("player.timeline")
                .accessibilityLabel("Playback timeline")
                .accessibilityValue("\(formatTime(scrubPreviewMs ?? engine.currentTimeMs)) of \(formatTime(engine.durationMs))")

                Text("-" + formatTime(max(0, engine.durationMs - (scrubPreviewMs ?? engine.currentTimeMs))))
                    .frame(width: 124, alignment: .trailing)
                    .monospacedDigit()
            }
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(.white.opacity(0.92))
        }
    }

    private func glyph(_ systemImage: String, _ control: Control, size: CGFloat, action: @escaping () -> Void) -> some View {
        let label = switch control {
        case .skipBack: "Go back 15 seconds"
        case .play: engine.isPlaying ? "Pause" : "Play"
        case .skipForward: "Go forward 15 seconds"
        case .next: "Next episode"
        case .options: "Playback options"
        case .skipIntro: "Skip intro"
        case .slider: "Playback timeline"
        }
        return Button {
            activateOrPerform(control, action: action)
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.44, weight: .semibold))
                .frame(width: size, height: size)
                .foregroundStyle(.white.opacity(focusedControl == control ? 1 : 0.7))
                .background { Circle().fill(.white.opacity(focusedControl == control ? 0.16 : 0)) }
                .scaleEffect(focusedControl == control ? 1.15 : 1)
                .animation(.easeOut(duration: 0.14), value: focusedControl)
        }
        .buttonStyle(.bare)
        .focused($focusedControl, equals: control)
        .accessibilityIdentifier(control == .play ? "player.playPause" : "player.\(control)")
        .accessibilityLabel(label)
    }

    private func skipMarkerButton(_ marker: PlexMarker, label: String) -> some View {
        Button {
            activateOrPerform(.skipIntro) {
                engine.seek(toMs: marker.endMillis)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 18, weight: .semibold))
                Text(label)
                    .font(.system(size: 22, weight: .semibold))
            }
            .foregroundStyle(.white.opacity(focusedControl == .skipIntro ? 1 : 0.82))
            .padding(.horizontal, 22)
            .frame(height: 52)
            .background {
                Capsule().fill(.white.opacity(focusedControl == .skipIntro ? 0.18 : 0.08))
            }
            .scaleEffect(focusedControl == .skipIntro ? 1.08 : 1)
            .animation(.easeOut(duration: 0.14), value: focusedControl)
        }
        .buttonStyle(.bare)
        .focused($focusedControl, equals: .skipIntro)
    }

    @ViewBuilder
    private var statusOverlay: some View {
        if let error = engine.errorMessage {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(.yellow)
                Text("This stream could not start")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                Text(error)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Text("Open the options sheet to try another quality, version, audio, or subtitle track.")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.top, 2)
            }
            .padding(.horizontal, 44)
            .padding(.vertical, 32)
            .frame(maxWidth: 720)
            .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 24))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else if engine.isBuffering {
            VStack(spacing: 12) {
                ProgressView().tint(.white).scaleEffect(1.3)
                Text("Buffering…")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .padding(28)
            .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 20))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("player.buffering")
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    // MARK: Behavior

    // Reassert after tvOS performs its geometric default-focus pass.
    private func focusSlider() {
        focusedControl = .slider
        DispatchQueue.main.async { focusedControl = .slider }
    }

    private func openOptions(_ tab: OptionsTab) {
        optionsTab = tab
        showOptions = true
        onInteraction()
    }

    private func activate() {
        onInteraction()
        switch focusedControl {
        case .play, .slider, nil:
            engine.togglePlayPause()
        case .skipBack:
            engine.jump(by: -15)
        case .skipForward:
            engine.jump(by: 15)
        case .next:
            onPlayNext()
        case .skipIntro:
            if let skip = activeSkipMarker {
                engine.seek(toMs: skip.marker.endMillis)
            }
        case .options:
            openOptions(.subtitles)
        }
    }

    private func activateOrPerform(_ control: Control, action: () -> Void) {
        guard focusedControl == control else {
            activate()
            return
        }
        action()
        onInteraction()
    }

    private func handleScrubPan(_ state: UIGestureRecognizer.State, _ translation: CGFloat, _ width: CGFloat) {
        switch state {
        case .began:
            guard engine.durationMs > 0 else { return }
            stopHeldSeek()
            scrubOriginMs = engine.currentTimeMs
            scrubPreviewMs = engine.currentTimeMs
            resumeAfterScrub = engine.isPlaying
            engine.pause()
            onInteraction()
        case .changed, .ended:
            guard let origin = scrubOriginMs, width > 0 else { return }
            let offset = Int(translation / width * CGFloat(engine.durationMs))
            scrubPreviewMs = max(0, min(engine.durationMs, origin + offset))
            if state == .ended { finishScrubbing(commit: true) } else { onInteraction() }
        case .cancelled, .failed:
            finishScrubbing(commit: false)
        default:
            break
        }
    }

    private func finishScrubbing(commit: Bool) {
        guard scrubOriginMs != nil else { return }
        if commit, let target = scrubPreviewMs { engine.seek(toMs: target) }
        scrubOriginMs = nil
        scrubPreviewMs = nil
        if resumeAfterScrub { engine.play() }
        resumeAfterScrub = false
        onInteraction()
    }

    private func seek(_ direction: PlayerSeekDirection) {
        onInteraction()
        let step = seekRepeater.step(for: direction)
        engine.jump(by: direction == .left ? -step : step)
    }

    private func handleSeekKeyPress(_ press: KeyPress) -> KeyPress.Result {
        if press.phase == .up {
            guard heldSeekTask != nil else { return .ignored }
            stopHeldSeek()
            return .handled
        }
        guard isVisible, focusedControl == .slider, !showOptions else { return .ignored }
        guard let direction = seekDirection(for: press.key) else { return .ignored }
        lastSeekKeyPressDate = Date()
        if press.phase == .down {
            beginHeldSeek(direction)
        }
        return .handled
    }

    private func handleDirectionalPressBegan(_ direction: PlayerSeekDirection) {
        guard isVisible, focusedControl == .slider, !showOptions else { return }
        lastSeekKeyPressDate = Date()
        beginHeldSeek(direction)
    }

    private func beginHeldSeek(_ direction: PlayerSeekDirection) {
        if heldSeekDirection == direction, heldSeekTask != nil { return }
        stopHeldSeek(resetRepeater: false)
        heldSeekDirection = direction
        seek(direction)
        heldSeekTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            while !Task.isCancelled {
                seek(direction)
                try? await Task.sleep(for: .milliseconds(220))
            }
        }
    }

    private func stopHeldSeek(resetRepeater: Bool = true) {
        heldSeekTask?.cancel()
        heldSeekTask = nil
        heldSeekDirection = nil
        if resetRepeater { seekRepeater.reset() }
    }

    private func shouldIgnoreMoveCommandAfterKeyPress() -> Bool {
        Date().timeIntervalSince(lastSeekKeyPressDate) < 0.12
    }

    // MARK: Runtime (VLC) track plumbing

    private var usesRuntimeAudioTracks: Bool { !engine.runtimeAudioTracks.isEmpty }
    private var usesRuntimeSubtitleTracks: Bool { !engine.runtimeSubtitleTracks.isEmpty }
    private var effectiveAudioTracks: [PlexVideoTrack] { usesRuntimeAudioTracks ? engine.runtimeAudioTracks : audioTracks }
    private var effectiveSubtitleTracks: [PlexVideoTrack] { usesRuntimeSubtitleTracks ? engine.runtimeSubtitleTracks : subtitleTracks }
    private var effectiveSelectedAudioID: Int? { usesRuntimeAudioTracks ? engine.runtimeSelectedAudioID : selectedAudioID }
    private var effectiveSelectedSubtitleID: Int { usesRuntimeSubtitleTracks ? engine.runtimeSelectedSubtitleID : selectedSubtitleID }
    // Intro and commercial markers always offer a skip; credits only when there is
    // no next episode (the Up Next card owns the credits window otherwise).
    private var activeSkipMarker: (marker: PlexMarker, label: String)? {
        guard let marker = markers.first(where: {
            engine.currentTimeMs >= $0.startMillis &&
            engine.currentTimeMs < $0.endMillis &&
            ($0.kind == .intro || $0.kind == .commercial || ($0.kind == .credits && !hasNextEpisode))
        }) else { return nil }
        let label: String
        switch marker.kind {
        case .intro: label = "Skip Intro"
        case .credits: label = "Skip Credits"
        case .commercial: label = "Skip"
        }
        return (marker, label)
    }

    private var statusLine: String {
        let audio = effectiveAudioTracks.first(where: { $0.id == effectiveSelectedAudioID })?.displayTitle ?? "Default audio"
        let subtitles = effectiveSelectedSubtitleID == PlexVideoTrack.subtitlesOffID
            ? "Subtitles off"
            : (effectiveSubtitleTracks.first(where: { $0.id == effectiveSelectedSubtitleID })?.displayTitle ?? "Subtitles")
        let speed = engine.rate == 1 ? nil : "\(formatRate(engine.rate))×"
        return ([selectedQuality.shortLabel, audio, subtitles] + [speed].compactMap { $0 }).joined(separator: "  ·  ")
    }

    private func formatTime(_ ms: Int) -> String {
        let totalSeconds = max(0, ms / 1000)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return "\(hours):\(String(format: "%02d", minutes)):\(String(format: "%02d", seconds))"
        }
        return "\(minutes):\(String(format: "%02d", seconds))"
    }

    private func formatRate(_ rate: Float) -> String {
        rate.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(rate))
            : String(rate).replacingOccurrences(of: ".0", with: "")
    }
}

// MARK: - Scrubber

private struct TVScrubberBar: View {
    let currentMs: Int
    let durationMs: Int
    let isFocused: Bool
    let chapters: [PlexChapter]
    var preview: UIImage? = nil

    private let previewWidth: CGFloat = 260
    private let previewHeight: CGFloat = 146

    private var progress: CGFloat {
        guard durationMs > 0 else { return 0 }
        return min(1, max(0, CGFloat(currentMs) / CGFloat(durationMs)))
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let trackHeight: CGFloat = isFocused ? 10 : 7
            let thumbDiameter: CGFloat = isFocused ? 26 : 0
            let centerY = proxy.size.height / 2
            let progressX = width * progress
            let filled = max(0, progressX)
            let previewX = min(max(progressX, previewWidth / 2), width - previewWidth / 2)

            ZStack {
                Capsule()
                    .fill(.white.opacity(0.24))
                    .frame(height: trackHeight)
                    .position(x: width / 2, y: centerY)

                Capsule()
                    .fill(.white.opacity(isFocused ? 1 : 0.85))
                    .frame(width: filled, height: trackHeight)
                    .position(x: filled / 2, y: centerY)

                ForEach(chapters) { chapter in
                    if durationMs > 0 {
                        Rectangle()
                            .fill(.black.opacity(0.45))
                            .frame(width: 2, height: trackHeight + 8)
                            .position(
                                x: width * CGFloat(chapter.startMillis) / CGFloat(durationMs),
                                y: centerY
                            )
                    }
                }

                if isFocused {
                    Circle()
                        .fill(.white)
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .shadow(color: .black.opacity(0.4), radius: 6, y: 1)
                        .position(x: progressX, y: centerY)
                }

                if let preview {
                    Image(uiImage: preview)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: previewWidth, height: previewHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(.white.opacity(0.6), lineWidth: 2)
                        }
                        .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
                        .position(x: previewX, y: centerY - previewHeight / 2 - 34)
                }
            }
            .shadow(color: .white.opacity(isFocused ? 0.12 : 0), radius: 8)
            .animation(.easeInOut(duration: 0.16), value: isFocused)
            .animation(.linear(duration: 0.12), value: currentMs)
        }
    }
}

// MARK: - Options sheet (deliberate native-style control: tabbed bottom sheet)

private struct TVPlaybackOptionsPanel: View {
    let initialTab: OptionsTab
    let title: String
    let mediaVersions: [PlexMediaVersion]
    let qualityOptions: [PlexVideoQuality]
    let audioTracks: [PlexVideoTrack]
    let subtitleTracks: [PlexVideoTrack]
    let selectedMediaIndex: Int
    let selectedQuality: PlexVideoQuality
    let selectedAudioID: Int?
    let selectedSubtitleID: Int
    let playbackRates: [Float]
    let selectedRate: Float
    let chapters: [PlexChapter]
    let currentTimeMs: Int
    let onSelectVersion: (Int) -> Void
    let onSelectQuality: (PlexVideoQuality) -> Void
    let onSelectAudio: (Int) -> Void
    let onSelectSubtitle: (Int) -> Void
    let onSelectRate: (Float) -> Void
    let onSelectChapter: (Int) -> Void
    let onDismiss: () -> Void

    @State private var tab: OptionsTab
    @FocusState private var focusedTab: OptionsTab?

    init(
        initialTab: OptionsTab,
        title: String,
        mediaVersions: [PlexMediaVersion],
        qualityOptions: [PlexVideoQuality],
        audioTracks: [PlexVideoTrack],
        subtitleTracks: [PlexVideoTrack],
        selectedMediaIndex: Int,
        selectedQuality: PlexVideoQuality,
        selectedAudioID: Int?,
        selectedSubtitleID: Int,
        playbackRates: [Float],
        selectedRate: Float,
        chapters: [PlexChapter],
        currentTimeMs: Int,
        onSelectVersion: @escaping (Int) -> Void,
        onSelectQuality: @escaping (PlexVideoQuality) -> Void,
        onSelectAudio: @escaping (Int) -> Void,
        onSelectSubtitle: @escaping (Int) -> Void,
        onSelectRate: @escaping (Float) -> Void,
        onSelectChapter: @escaping (Int) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.initialTab = initialTab
        self.title = title
        self.mediaVersions = mediaVersions
        self.qualityOptions = qualityOptions
        self.audioTracks = audioTracks
        self.subtitleTracks = subtitleTracks
        self.selectedMediaIndex = selectedMediaIndex
        self.selectedQuality = selectedQuality
        self.selectedAudioID = selectedAudioID
        self.selectedSubtitleID = selectedSubtitleID
        self.playbackRates = playbackRates
        self.selectedRate = selectedRate
        self.chapters = chapters
        self.currentTimeMs = currentTimeMs
        self.onSelectVersion = onSelectVersion
        self.onSelectQuality = onSelectQuality
        self.onSelectAudio = onSelectAudio
        self.onSelectSubtitle = onSelectSubtitle
        self.onSelectRate = onSelectRate
        self.onSelectChapter = onSelectChapter
        self.onDismiss = onDismiss
        _tab = State(initialValue: initialTab)
    }

    private var tabs: [OptionsTab] {
        var result: [OptionsTab] = [.subtitles, .audio, .quality, .speed]
        if mediaVersions.count > 1 { result.append(.version) }
        if !chapters.isEmpty { result.append(.chapters) }
        return result
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 12) {
                    ForEach(tabs, id: \.self) { item in
                        Button { tab = item } label: {
                            Text(item.title)
                                .font(.system(size: 22, weight: .semibold))
                                .padding(.horizontal, 24)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(SheetTabButtonStyle(isSelected: tab == item))
                        .focused($focusedTab, equals: item)
                    }
                    Spacer(minLength: 16)
                    Text(title)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 16) {
                        rows
                    }
                    .padding(.vertical, 8)
                    .padding(.trailing, 60)
                }
                .frame(height: 150)
            }
            .padding(.horizontal, 70)
            .padding(.top, 40)
            .padding(.bottom, 56)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial)
            .overlay(alignment: .top) {
                Rectangle().fill(.white.opacity(0.1)).frame(height: 1)
            }
        }
        .ignoresSafeArea()
        .onAppear { focusedTab = tab }
        .onChange(of: focusedTab) { _, item in if let item { tab = item } }
        .onExitCommand(perform: onDismiss)
    }

    @ViewBuilder
    private var rows: some View {
        switch tab {
        case .subtitles:
            optionChip("Off", subtitle: "No subtitles", selected: selectedSubtitleID == PlexVideoTrack.subtitlesOffID) {
                onSelectSubtitle(PlexVideoTrack.subtitlesOffID)
            }
            ForEach(subtitleTracks) { track in
                optionChip(track.displayTitle, subtitle: track.isForced ? "Forced" : (track.language ?? track.codec?.uppercased() ?? "Subtitle"), selected: selectedSubtitleID == track.id) {
                    onSelectSubtitle(track.id)
                }
            }
        case .audio:
            if audioTracks.isEmpty {
                infoChip("Default audio")
            } else {
                ForEach(audioTracks) { track in
                    optionChip(track.displayTitle, subtitle: track.codec?.uppercased() ?? track.language ?? "Audio", selected: selectedAudioID == track.id) {
                        onSelectAudio(track.id)
                    }
                }
            }
        case .quality:
            ForEach(qualityOptions) { quality in
                optionChip(quality.label, subtitle: quality == .auto ? "Server decides" : "Transcode ceiling", selected: selectedQuality == quality) {
                    onSelectQuality(quality)
                }
            }
        case .speed:
            ForEach(playbackRates, id: \.self) { rate in
                optionChip(rate == 1 ? "Normal" : "\(formatRate(rate))×", subtitle: "Playback speed", selected: selectedRate == rate) {
                    onSelectRate(rate)
                }
            }
        case .version:
            ForEach(mediaVersions) { version in
                optionChip(version.displayLabel, subtitle: "Source \(version.mediaIndex + 1)", selected: selectedMediaIndex == version.mediaIndex) {
                    onSelectVersion(version.mediaIndex)
                }
            }
        case .chapters:
            ForEach(chapters) { chapter in
                optionChip(
                    chapter.title.isEmpty ? "Chapter \(chapter.index)" : chapter.title,
                    subtitle: chapterTimeLabel(chapter.startMillis),
                    selected: isCurrentChapter(chapter)
                ) {
                    onSelectChapter(chapter.startMillis)
                }
            }
        }
    }

    private func isCurrentChapter(_ chapter: PlexChapter) -> Bool {
        let sorted = chapters.sorted { $0.startMillis < $1.startMillis }
        guard let idx = sorted.firstIndex(where: { $0.id == chapter.id }) else { return false }
        let next = idx + 1 < sorted.count ? sorted[idx + 1].startMillis : Int.max
        return currentTimeMs >= chapter.startMillis && currentTimeMs < next
    }

    private func chapterTimeLabel(_ ms: Int) -> String {
        let total = max(0, ms / 1000)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    private func optionChip(_ title: String, subtitle: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text(title)
                        .font(.system(size: 22, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(.white)
                    }
                }
                Text(subtitle)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .frame(width: 280, height: 92, alignment: .leading)
            .background(selected ? Color.white.opacity(0.16) : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.playerOption)
    }

    private func infoChip(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 20, weight: .medium))
            .foregroundStyle(.white.opacity(0.6))
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .frame(height: 92, alignment: .leading)
    }

    private func formatRate(_ rate: Float) -> String {
        rate.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(rate))
            : String(rate).replacingOccurrences(of: ".0", with: "")
    }
}

// MARK: - Up Next

// Bottom-trailing card shown during the credits window when a next episode is
// queued. Select plays it immediately; Menu dismisses; letting the episode run
// out auto-advances (the wrappers' onEnded → playNext path).
private struct UpNextCard_tvOS: View {
    let title: String
    let secondsRemaining: Int
    var isFocused: FocusState<Bool>.Binding
    let onPlayNow: () -> Void

    var body: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                card
            }
        }
        .padding(.horizontal, 80)
        .padding(.bottom, 64)
        .allowsHitTesting(true)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("UP NEXT")
                .font(.system(size: 17, weight: .semibold))
                .tracking(2.2)
                .foregroundStyle(.white.opacity(0.55))
            Text(title)
                .font(.system(size: 27, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .frame(maxWidth: 520, alignment: .leading)

            Button(action: onPlayNow) {
                HStack(spacing: 10) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 18, weight: .semibold))
                    Text(secondsRemaining > 0 ? "Play Now · \(secondsRemaining)s" : "Play Now")
                        .font(.system(size: 22, weight: .semibold))
                        .monospacedDigit()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 26)
                .frame(height: 54)
            }
            .buttonStyle(UpNextButtonStyle())
            .focused(isFocused)
        }
        .padding(28)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(.white.opacity(0.14), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
    }
}

private struct UpNextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        UpNextButtonBody(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct UpNextButtonBody: View {
    let label: ButtonStyleConfiguration.Label
    let isPressed: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        label
            .background {
                Capsule().fill(.white.opacity(isFocused ? 0.28 : 0.10))
            }
            .overlay {
                Capsule().stroke(.white.opacity(isFocused ? 0.9 : 0.2), lineWidth: isFocused ? 3 : 1)
            }
            .scaleEffect(isFocused ? 1.06 : (isPressed ? 0.98 : 1))
            .animation(.easeOut(duration: 0.14), value: isFocused)
    }
}

// MARK: - Button styles

// No-op style: renders only the label so tvOS adds no system focus highlight/pill.
// The chrome controls draw their own subtle focus.
private struct BarePlayerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.85 : 1)
    }
}

extension ButtonStyle where Self == BarePlayerButtonStyle {
    static var bare: BarePlayerButtonStyle { BarePlayerButtonStyle() }
}

// Subtle focus for sheet option chips: ring + slight scale + lift (no bright pill).
private struct PlayerOptionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PlayerOptionButtonBody(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct PlayerOptionButtonBody: View {
    let label: ButtonStyleConfiguration.Label
    let isPressed: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        label
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(.white.opacity(isFocused ? 0.85 : 0), lineWidth: 3)
            }
            .scaleEffect(isFocused ? 1.04 : (isPressed ? 0.99 : 1))
            .shadow(color: .black.opacity(isFocused ? 0.4 : 0), radius: 16, y: 8)
            .animation(.easeOut(duration: 0.14), value: isFocused)
            .animation(.easeOut(duration: 0.1), value: isPressed)
    }
}

extension ButtonStyle where Self == PlayerOptionButtonStyle {
    static var playerOption: PlayerOptionButtonStyle { PlayerOptionButtonStyle() }
}

// Deliberate sheet-tab pill: selected reads as a solid pill (native sheet control).
private struct SheetTabButtonStyle: ButtonStyle {
    let isSelected: Bool
    func makeBody(configuration: Configuration) -> some View {
        SheetTabButtonBody(label: configuration.label, isSelected: isSelected, isPressed: configuration.isPressed)
    }
}

private struct SheetTabButtonBody: View {
    let label: ButtonStyleConfiguration.Label
    let isSelected: Bool
    let isPressed: Bool
    @Environment(\.isFocused) private var isFocused

    private var fill: Color {
        if isSelected { return .white }
        return .white.opacity(isFocused ? 0.2 : 0.08)
    }

    var body: some View {
        label
            .foregroundStyle(isSelected ? .black : .white)
            .background(Capsule().fill(fill))
            .overlay { Capsule().stroke(.white.opacity(isFocused && !isSelected ? 0.6 : 0), lineWidth: 2) }
            .scaleEffect(isFocused ? 1.05 : (isPressed ? 0.98 : 1))
            .animation(.easeOut(duration: 0.14), value: isFocused)
            .animation(.easeOut(duration: 0.14), value: isSelected)
    }
}
