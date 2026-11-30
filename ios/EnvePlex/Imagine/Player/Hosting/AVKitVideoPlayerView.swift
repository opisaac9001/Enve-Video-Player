import SwiftUI
import AVKit

// AVPlayerLayer leaves transport controls to PlayerChrome; PiP uses AVPictureInPictureController.
@MainActor
@Observable
final class AVPlayerEngine: RemoteCommandTarget {
    let player: AVPlayer
    var isPlaying = true
    var currentTimeMs = 0
    var durationMs = 0
    var isBuffering = true
    var isPiPActive = false
    var pipAvailable = false
    var videoGravity: AVLayerVideoGravity = .resizeAspect

    // Embedded media-selection tracks, used when the source has no server-side
    // track list (offline files, Files tab). IDs are option indices; -1 = off.
    var embeddedAudioTracks: [PlayerTrack] = []
    var embeddedSubtitleTracks: [PlayerTrack] = []
    var embeddedAudioID = -1
    var embeddedSubtitleID = -1
    private var audibleGroup: AVMediaSelectionGroup?
    private var legibleGroup: AVMediaSelectionGroup?

    var onProgress: ((Int) -> Void)?
    var onDuration: ((Int) -> Void)?
    var onEnded: (() -> Void)?
    var onPlayingChanged: ((Bool) -> Void)?
    var onStreamDead: (() -> Void)?
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?

    // Now-Playing (lock screen) metadata.
    var nowPlayingTitle = ""
    var nowPlayingArtist: String?
    var nowPlayingArtworkURL: URL?

    private var endObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    private var pollTask: Task<Void, Never>?
    private var pip: AVPictureInPictureController?
    private var pipCoordinator: PiPCoordinator?
    private var isSeeking = false
    private let initialStartMs: Int
    private let timelineOffsetMillis: Int
    private let sourceDurationMillis: Int?
    var onServerSeek: ((Int) -> Void)?
    private var isLayerAttached = false
    private var hasBegunStartup = false
    private var isStartupComplete = false
    private var wantsToPlay = true
    // Set by the host view's onDisappear when teardown is deferred for an active
    // PiP session; the PiP-stop callback consults it to finish the teardown.
    var hasDisappeared = false

    init(url: URL, headers: [String: String], startMs: Int, timelineOffsetMillis: Int = 0, sourceDurationMillis: Int? = nil) {
        self.timelineOffsetMillis = timelineOffsetMillis
        self.sourceDurationMillis = sourceDurationMillis
        let asset = AVURLAsset(url: url, options: headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        player = AVPlayer(playerItem: item)
        initialStartMs = max(timelineOffsetMillis, startMs)
        currentTimeMs = initialStartMs
        durationMs = sourceDurationMillis ?? 0
        SubtitleStyle.apply(to: player.currentItem)
        observeEnd()
        observeInterruptions()
        observeStatus(of: item)
        loadEmbeddedTracks(from: asset)
    }

    private func loadEmbeddedTracks(from asset: AVURLAsset) {
        Task { [weak self] in
            let audible = try? await asset.loadMediaSelectionGroup(for: .audible)
            let legible = try? await asset.loadMediaSelectionGroup(for: .legible)
            guard let self else { return }
            audibleGroup = audible
            legibleGroup = legible
            if let audible {
                embeddedAudioTracks = audible.options.enumerated().map {
                    PlayerTrack(id: $0.offset, name: $0.element.displayName)
                }
                if let current = player.currentItem?.currentMediaSelection.selectedMediaOption(in: audible) {
                    embeddedAudioID = audible.options.firstIndex(of: current) ?? -1
                }
            }
            if let legible {
                embeddedSubtitleTracks = legible.options.enumerated().map {
                    PlayerTrack(id: $0.offset, name: $0.element.displayName)
                }
                if let current = player.currentItem?.currentMediaSelection.selectedMediaOption(in: legible) {
                    embeddedSubtitleID = legible.options.firstIndex(of: current) ?? -1
                }
            }
        }
    }

    func selectEmbeddedAudio(_ id: Int) {
        guard let group = audibleGroup else { return }
        let option = group.options.indices.contains(id) ? group.options[id] : nil
        player.currentItem?.select(option, in: group)
        embeddedAudioID = option == nil ? -1 : id
    }

    func selectEmbeddedSubtitle(_ id: Int) {
        guard let group = legibleGroup else { return }
        let option = group.options.indices.contains(id) ? group.options[id] : nil
        player.currentItem?.select(option, in: group)
        embeddedSubtitleID = option == nil ? -1 : id
    }

    // Backstop for the deferred-teardown path: whenever the engine is finally
    // released the observers must be gone, even if the PiP-stop callback never
    // arrived. Isolated so it can reach the main-actor observer/task handles.
    isolated deinit {
        pollTask?.cancel()
        statusObservation?.invalidate()
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
        if let o = interruptionObserver { NotificationCenter.default.removeObserver(o) }
    }

    func attachLayer(_ layer: AVPlayerLayer) {
        isLayerAttached = true
        handleStatus(player.currentItem?.status ?? .unknown)
        guard pip == nil, AVPictureInPictureController.isPictureInPictureSupported(),
              let controller = AVPictureInPictureController(playerLayer: layer) else { return }
        let coordinator = PiPCoordinator { [weak self] active in
            guard let self else { return }
            self.isPiPActive = active
            // PiP stopped after the host view already went away: run the teardown
            // we deferred on disappear so the poll task and observers don't leak
            // (and the interruption observer can't resume a zombie session).
            if !active && self.hasDisappeared { self.teardown() }
        }
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.delegate = coordinator
        pip = controller
        pipCoordinator = coordinator
        pipAvailable = true
    }

    func activateNowPlaying() {
        NowPlayingCoordinator.shared.setActive(self)
        pushNowPlaying()
    }

    private func pushNowPlaying() {
        NowPlayingCoordinator.shared.updateNowPlaying(NowPlayingInfo(
            title: nowPlayingTitle,
            artist: nowPlayingArtist,
            duration: durationMs > 0 ? Double(durationMs) / 1000 : nil,
            elapsed: Double(currentTimeMs) / 1000,
            rate: isPlaying ? 1 : 0,
            artworkURL: nowPlayingArtworkURL
        ))
    }

    // MARK: RemoteCommandTarget
    func remotePlay() {
        wantsToPlay = true
        isPlaying = true
        if isStartupComplete { player.play() }
    }

    func remotePause() {
        wantsToPlay = false
        isPlaying = false
        player.pause()
    }

    func remoteToggle() { togglePlayPause() }
    func remoteNext() { onNext?() }
    func remotePrevious() { onPrevious?() }
    func remoteSkip(by seconds: TimeInterval) { seek(toMs: currentTimeMs + Int(seconds * 1000)) }
    func remoteSeek(to positionTime: TimeInterval) { seek(toMs: Int(positionTime * 1000)) }

    func togglePlayPause() {
        if isStartupComplete {
            player.timeControlStatus == .paused ? remotePlay() : remotePause()
        } else {
            wantsToPlay ? remotePause() : remotePlay()
        }
    }

    func seek(toMs ms: Int) {
        let target = durationMs > 0 ? min(max(0, ms), durationMs) : max(0, ms)
        if let onServerSeek { onServerSeek(target); return }
        isSeeking = true
        currentTimeMs = target
        onProgress?(target)
        pushNowPlaying()

        // Forward-only tolerance: lands on a nearby keyframe fast instead of a
        // slow exact seek on transcoded HLS, and never undershoots — so a skip
        // past an intro marker can't drop back into the intro.
        player.seek(
            to: CMTime(value: CMTimeValue(max(0, target - timelineOffsetMillis)), timescale: 1000),
            toleranceBefore: .zero,
            toleranceAfter: CMTime(seconds: 2, preferredTimescale: 1000)
        ) { [weak self] finished in
            Task { @MainActor in
                guard let self else { return }
                self.isSeeking = false
                guard finished else { return }
                let actual = max(0, Int(self.player.currentTime().seconds * 1000)) + self.timelineOffsetMillis
                self.currentTimeMs = actual
                self.onProgress?(actual)
                self.pushNowPlaying()
            }
        }
    }

    func setRate(_ rate: Float) {
        if player.timeControlStatus != .paused { player.rate = rate }
    }

    func togglePiP() {
        guard let pip else { return }
        if pip.isPictureInPictureActive { pip.stopPictureInPicture() } else { pip.startPictureInPicture() }
    }

    func teardown() {
        pollTask?.cancel(); pollTask = nil
        statusObservation?.invalidate(); statusObservation = nil
        player.currentItem?.cancelPendingSeeks()
        if let o = endObserver { NotificationCenter.default.removeObserver(o); endObserver = nil }
        if let o = interruptionObserver { NotificationCenter.default.removeObserver(o); interruptionObserver = nil }
        NowPlayingCoordinator.shared.clearNowPlaying(if: self)
        NowPlayingCoordinator.shared.resignIfActive(self)
        player.pause()
        // Release the audio session only on a real close, not a rebuild
        // (auto-advance / recovery / track switch keep isPresented true), and
        // never during PiP — the caller already skips teardown while PiP is up.
        if !VideoPlayerViewModel.shared.isPresented { AudioSession.deactivate() }
    }

    private func observeStatus(of item: AVPlayerItem) {
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            let status = item.status
            Task { @MainActor [weak self] in self?.handleStatus(status) }
        }
    }

    private func handleStatus(_ status: AVPlayerItem.Status) {
        guard isLayerAttached, !hasBegunStartup else { return }
        switch status {
        case .readyToPlay:
            startPlayback()
        case .failed:
            hasBegunStartup = true
            onStreamDead?()
        case .unknown:
            break
        @unknown default:
            break
        }
    }

    private func startPlayback() {
        guard !hasBegunStartup else { return }
        hasBegunStartup = true
        guard initialStartMs > timelineOffsetMillis else {
            finishStartup()
            return
        }

        isSeeking = true
        currentTimeMs = initialStartMs
        player.seek(
            to: CMTime(value: CMTimeValue(max(0, initialStartMs - timelineOffsetMillis)), timescale: 1000),
            toleranceBefore: .zero,
            toleranceAfter: CMTime(seconds: 2, preferredTimescale: 1000)
        ) { [weak self] finished in
            Task { @MainActor in
                guard let self else { return }
                self.isSeeking = false
                guard finished else { return }
                self.finishStartup()
            }
        }
    }

    private func finishStartup() {
        isStartupComplete = true
        isBuffering = false
        if wantsToPlay { player.play() }
        startPolling()
    }

    private func startPolling() {
        pollTask = Task { @MainActor [weak self] in
            var lastReportedSecond = -1
            var stalledTicks = 0
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled, let self else { return }
                let p = self.player
                let tcs = p.timeControlStatus
                self.isPlaying = (tcs != .paused)
                self.isBuffering = (tcs == .waitingToPlayAtSpecifiedRate)
                let ms = max(0, Int(p.currentTime().seconds * 1000)) + self.timelineOffsetMillis
                if !self.isSeeking {
                    self.currentTimeMs = ms
                    if ms / 5000 != lastReportedSecond {
                        lastReportedSecond = ms / 5000
                        self.onProgress?(ms)
                    }
                }
                if let dur = p.currentItem?.duration.seconds, dur.isFinite, dur > 0 {
                    let duration = self.sourceDurationMillis ?? (Int(dur * 1000) + self.timelineOffsetMillis)
                    if duration != self.durationMs {
                        self.durationMs = duration
                        self.onDuration?(duration)
                    }
                }
                ticks += 1
                if ticks % 3 == 0 { self.pushNowPlaying() }   // refresh lock-screen ~1s
                switch tcs {
                case .paused:  self.onPlayingChanged?(false)
                case .playing: self.onPlayingChanged?(true)
                default: break   // buffering — don't toggle the pause keepalive
                }
                if p.currentItem?.status == .failed { self.onStreamDead?(); return }
                if tcs == .waitingToPlayAtSpecifiedRate {
                    stalledTicks += 1
                    if stalledTicks >= 20 { self.onStreamDead?(); return }   // ~6s wedged
                } else {
                    stalledTicks = 0
                }
            }
        }
    }

    private func observeEnd() {
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: player.currentItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onEnded?() }
        }
    }

    // Resume after an interruption (call, Siri) ends, when the system allows it.
    private func observeInterruptions() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let info = note.userInfo
            guard let raw = info?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended,
                  let optsRaw = info?[AVAudioSessionInterruptionOptionKey] as? UInt,
                  AVAudioSession.InterruptionOptions(rawValue: optsRaw).contains(.shouldResume)
            else { return }
            Task { @MainActor in
                guard let self else { return }
                try? AVAudioSession.sharedInstance().setActive(true)
                self.remotePlay()
            }
        }
    }
}

final class PiPCoordinator: NSObject, AVPictureInPictureControllerDelegate {
    private let onChange: @MainActor (Bool) -> Void
    init(onChange: @escaping @MainActor (Bool) -> Void) { self.onChange = onChange }

    // AVKit invokes these on the main thread.
    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { onChange(true) }
    }
    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { onChange(false) }
    }
}

final class PlayerLayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct AVPlayerLayerView: UIViewRepresentable {
    let engine: AVPlayerEngine

    func makeUIView(context: Context) -> PlayerLayerUIView {
        let view = PlayerLayerUIView()
        view.backgroundColor = .black
        view.playerLayer.player = engine.player
        view.playerLayer.videoGravity = engine.videoGravity
        engine.attachLayer(view.playerLayer)
        return view
    }

    func updateUIView(_ uiView: PlayerLayerUIView, context: Context) {
        uiView.playerLayer.videoGravity = engine.videoGravity
    }
}

// AVKit streaming player wearing the shared overlay. Track selection re-requests
// the stream with the chosen track ids (Plex re-transcodes) via the closures the
// sheet provides; markers/chapters/recovery/keepalive flow through too.
struct AVKitVideoPlayerView: View {
    let title: String
    let url: URL
    var headers: [String: String] = [:]
    let startOffsetMillis: Int
    var timelineOffsetMillis: Int = 0
    var sourceDurationMillis: Int? = nil
    var onServerSeek: ((Int) -> Void)? = nil
    let audioTracks: [PlexVideoTrack]
    let subtitleTracks: [PlexVideoTrack]
    let selectedAudioID: Int?
    let selectedSubtitleID: Int
    let introMarker: PlexMarker?
    let creditsMarker: PlexMarker?
    let chapters: [PlexChapter]
    var bifURL: URL? = nil
    var trickplay: PlexTrickplayInfo? = nil
    var nowPlayingArtist: String? = nil
    var artworkURL: URL? = nil
    let onDismiss: () -> Void
    let onProgress: (Int) -> Void
    var onDuration: ((Int) -> Void)? = nil
    var onEnded: (() -> Void)? = nil
    var onPlayingChanged: ((Bool) -> Void)? = nil
    var onStreamDead: (() -> Void)? = nil
    var onNext: (() -> Void)? = nil
    var onPrevious: (() -> Void)? = nil
    var onCapture: (() -> Void)? = nil
    var onSelectAudio: (Int) -> Void
    var onSelectSubtitle: (Int) -> Void

    @State private var engine: AVPlayerEngine?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let engine {
                AVPlayerLayerView(engine: engine)
                    .ignoresSafeArea()

                // Server track lists win when present (Plex re-transcodes with the
                // chosen ids); otherwise fall back to the file's embedded tracks
                // (offline downloads, Files tab) selected via AVMediaSelection.
                let useEmbedded = audioTracks.isEmpty && subtitleTracks.isEmpty
                PlayerChrome(
                    title: title,
                    isPlaying: engine.isPlaying,
                    currentTimeMs: engine.currentTimeMs,
                    durationMs: engine.durationMs,
                    isBuffering: engine.isBuffering,
                    subtitleTracks: useEmbedded
                        ? engine.embeddedSubtitleTracks
                        : subtitleTracks.map { PlayerTrack(id: $0.id, name: $0.displayTitle) },
                    audioTracks: useEmbedded
                        ? engine.embeddedAudioTracks
                        : audioTracks.map { PlayerTrack(id: $0.id, name: $0.displayTitle) },
                    currentSubtitleID: useEmbedded ? engine.embeddedSubtitleID : selectedSubtitleID,
                    currentAudioID: useEmbedded ? engine.embeddedAudioID : (selectedAudioID ?? -1),
                    subtitleOffID: useEmbedded ? -1 : PlexVideoTrack.subtitlesOffID,
                    introMarker: introMarker,
                    creditsMarker: creditsMarker,
                    chapters: chapters,
                    isPiPActive: engine.isPiPActive,
                    bifURL: bifURL,
                    trickplay: trickplay,
                    isAspectFill: engine.videoGravity == .resizeAspectFill,
                    onPlayPause: { engine.togglePlayPause() },
                    onSeek: { engine.seek(toMs: $0) },
                    onSetRate: { engine.setRate($0) },
                    onSelectSubtitle: { useEmbedded ? engine.selectEmbeddedSubtitle($0) : onSelectSubtitle($0) },
                    onSelectAudio: { useEmbedded ? engine.selectEmbeddedAudio($0) : onSelectAudio($0) },
                    onDismiss: onDismiss,
                    onTogglePiP: engine.pipAvailable ? { engine.togglePiP() } : nil,
                    onCapture: onCapture,
                    onSetAspectFill: { engine.videoGravity = $0 ? .resizeAspectFill : .resizeAspect },
                    onPreviousEpisode: onPrevious,
                    onNextEpisode: onNext
                )

                HardwareKeyboardPlaybackCapture(
                    onToggle: { engine.togglePlayPause() },
                    onSeek: { seconds in
                        engine.seek(toMs: engine.currentTimeMs + Int(seconds * 1000))
                    }
                )
                .frame(width: 1, height: 1)
                .accessibilityHidden(true)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            AudioSession.configureForPlayback()
            OrientationLock.lockLandscape()
            let e = AVPlayerEngine(url: url, headers: headers, startMs: startOffsetMillis,
                                   timelineOffsetMillis: timelineOffsetMillis, sourceDurationMillis: sourceDurationMillis)
            e.onServerSeek = onServerSeek
            e.onProgress = onProgress
            e.onDuration = onDuration
            e.onEnded = onEnded
            e.onPlayingChanged = onPlayingChanged
            e.onStreamDead = onStreamDead
            e.onNext = onNext
            e.onPrevious = onPrevious
            e.nowPlayingTitle = title
            e.nowPlayingArtist = nowPlayingArtist
            e.nowPlayingArtworkURL = artworkURL
            e.activateNowPlaying()
            engine = e
        }
        // Episode adjacency arrives with full metadata after the engine is built —
        // refresh the remote-command hooks when the callbacks appear/disappear.
        .onChange(of: onNext != nil) { _, _ in engine?.onNext = onNext }
        .onChange(of: onPrevious != nil) { _, _ in engine?.onPrevious = onPrevious }
        .onDisappear {
            // Keep the player alive across a PiP hand-off; tear down otherwise.
            // When deferring, flag the engine so it tears itself down once PiP
            // stops (or on deinit as a backstop) — otherwise its observers leak.
            if engine?.isPiPActive == true {
                engine?.hasDisappeared = true
            } else {
                engine?.teardown(); engine = nil
            }
            OrientationLock.unlock()
        }
    }
}
