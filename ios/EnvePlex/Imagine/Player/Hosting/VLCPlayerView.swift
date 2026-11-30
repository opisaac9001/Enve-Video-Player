import SwiftUI
import MobileVLCKit
import AVKit

// Routes lock-screen / remote commands into the VLC view's bindings; VLC has no
// AVKit-style engine object, so this small bridge is the RemoteCommandTarget.
@MainActor
final class VLCRemoteBridge: RemoteCommandTarget {
    var onPlay: (() -> Void)?
    var onPause: (() -> Void)?
    var onToggle: (() -> Void)?
    var onNextTrack: (() -> Void)?
    var onPreviousTrack: (() -> Void)?
    var onSkip: ((TimeInterval) -> Void)?
    var onSeekTo: ((TimeInterval) -> Void)?

    func remotePlay() { onPlay?() }
    func remotePause() { onPause?() }
    func remoteToggle() { onToggle?() }
    func remoteNext() { onNextTrack?() }
    func remotePrevious() { onPreviousTrack?() }
    func remoteSkip(by seconds: TimeInterval) { onSkip?(seconds) }
    func remoteSeek(to positionTime: TimeInterval) { onSeekTo?(positionTime) }
}

/// VLC-backed player. Wears the shared `PlayerChrome` so it's indistinguishable
/// from the AVKit player; this view only owns the VLC engine state and maps the
/// overlay's callbacks onto VLC requests.
struct VLCVideoPlayerView: View {
    let title: String
    let playbackURL: URL
    let headers: [String: String]
    let startOffsetMillis: Int
    /// Library item backing the Enve Notes capture link; nil for plain files.
    let captureItem: PlexPlayable?
    /// Local subtitle files to side-load (offline downloads). VLC exposes them in
    /// the track picker alongside any subtitles embedded in the media.
    let subtitleSidecarURLs: [URL]
    let introMarker: PlexMarker?
    let creditsMarker: PlexMarker?
    let chapters: [PlexChapter]
    let bifURL: URL?
    let trickplay: PlexTrickplayInfo?
    let artworkURL: URL?
    let onDismiss: () -> Void
    let onProgress: (Int) -> Void
    let onDuration: ((Int) -> Void)?
    let onEnded: (() -> Void)?
    let onError: (() -> Void)?
    let onPlayingChanged: ((Bool) -> Void)?
    let onNext: (() -> Void)?
    let onPrevious: (() -> Void)?
    @Environment(\.openURL) private var openURL

    init(
        title: String,
        playbackURL: URL,
        headers: [String: String] = [:],
        startOffsetMillis: Int,
        captureItem: PlexPlayable? = nil,
        subtitleSidecarURLs: [URL] = [],
        introMarker: PlexMarker? = nil,
        creditsMarker: PlexMarker? = nil,
        chapters: [PlexChapter] = [],
        bifURL: URL? = nil,
        trickplay: PlexTrickplayInfo? = nil,
        artworkURL: URL? = nil,
        onDismiss: @escaping () -> Void,
        onProgress: @escaping (Int) -> Void,
        onDuration: ((Int) -> Void)? = nil,
        onEnded: (() -> Void)? = nil,
        onError: (() -> Void)? = nil,
        onPlayingChanged: ((Bool) -> Void)? = nil,
        onNext: (() -> Void)? = nil,
        onPrevious: (() -> Void)? = nil
    ) {
        self.title = title
        self.playbackURL = playbackURL
        self.headers = headers
        self.startOffsetMillis = startOffsetMillis
        self.captureItem = captureItem
        self.subtitleSidecarURLs = subtitleSidecarURLs
        self.introMarker = introMarker
        self.creditsMarker = creditsMarker
        self.chapters = chapters
        self.bifURL = bifURL
        self.trickplay = trickplay
        self.artworkURL = artworkURL
        self.onDismiss = onDismiss
        self.onProgress = onProgress
        self.onDuration = onDuration
        self.onEnded = onEnded
        self.onError = onError
        self.onPlayingChanged = onPlayingChanged
        self.onNext = onNext
        self.onPrevious = onPrevious
    }

    @State private var isPlaying = true
    @State private var currentTimeMs = 0
    @State private var durationMs = 0
    @State private var didReachEnd = false
    @State private var didError = false
    @State private var seekRequest: Int?
    @State private var rateRequest: Float?
    @State private var subtitleRequest: Int32?
    @State private var audioRequest: Int32?
    @State private var subtitleOffsetMillis = 0
    @State private var subtitleOffsetRequest: Int?
    @State private var isBuffering = false
    @State private var availableSubtitleTracks: [VLCTrack] = []
    @State private var availableAudioTracks: [VLCTrack] = []
    @State private var currentSubtitleID: Int32 = -1
    @State private var currentAudioID: Int32 = -1
    @State private var videoSize: CGSize = .zero
    @State private var isAspectFill = false
    @State private var bridge = VLCRemoteBridge()
    @State private var lastNowPlayingSecond = -1

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()

                VLCDrawableRepresentable(
                    url: playbackURL,
                    headers: headers,
                    sidecarSubtitleURLs: subtitleSidecarURLs,
                    isPlaying: $isPlaying,
                    currentTimeMs: $currentTimeMs,
                    durationMs: $durationMs,
                    didReachEnd: $didReachEnd,
                    didError: $didError,
                    isBuffering: $isBuffering,
                    availableSubtitleTracks: $availableSubtitleTracks,
                    availableAudioTracks: $availableAudioTracks,
                    currentSubtitleID: $currentSubtitleID,
                    currentAudioID: $currentAudioID,
                    videoSize: $videoSize,
                    seekRequestMs: seekRequest,
                    rateRequest: rateRequest,
                    subtitleRequest: subtitleRequest,
                    audioRequest: audioRequest,
                    subtitleDelayRequestMs: subtitleOffsetRequest
                )
                .scaleEffect(isAspectFill ? fillScale(screen: geo.size) : 1)
                .animation(.easeInOut(duration: 0.2), value: isAspectFill)
                .ignoresSafeArea()

                PlayerChrome(
                    title: title,
                    isPlaying: isPlaying,
                    currentTimeMs: currentTimeMs,
                    durationMs: durationMs,
                    isBuffering: isBuffering,
                    subtitleTracks: availableSubtitleTracks.map { PlayerTrack(id: Int($0.id), name: $0.name) },
                    audioTracks: availableAudioTracks.map { PlayerTrack(id: Int($0.id), name: $0.name) },
                    currentSubtitleID: Int(currentSubtitleID),
                    currentAudioID: Int(currentAudioID),
                    subtitleOffID: -1,
                    introMarker: introMarker,
                    creditsMarker: creditsMarker,
                    chapters: chapters,
                    bifURL: bifURL,
                    trickplay: trickplay,
                    subtitleOffsetMillis: subtitleOffsetMillis,
                    isAspectFill: isAspectFill,
                    onPlayPause: { isPlaying.toggle() },
                    onSeek: { requestSeek($0) },
                    onSetRate: { r in rateRequest = r },
                    onSelectSubtitle: { id in subtitleRequest = Int32(id); currentSubtitleID = Int32(id) },
                    onSelectAudio: { id in audioRequest = Int32(id); currentAudioID = Int32(id) },
                    onDismiss: onDismiss,
                    onCapture: captureItem.map { item in
                        { openURL(EnveNotesCaptureLink.url(item: item, timestampMillis: currentTimeMs)) }
                    },
                    onAdjustSubtitleOffset: { delta in
                        let next = min(max(subtitleOffsetMillis + delta, -10_000), 10_000)
                        subtitleOffsetMillis = next
                        subtitleOffsetRequest = next
                    },
                    onResetSubtitleOffset: {
                        subtitleOffsetMillis = 0
                        subtitleOffsetRequest = 0
                    },
                    onSetAspectFill: { isAspectFill = $0 },
                    onPreviousEpisode: onPrevious,
                    onNextEpisode: onNext
                )

                HardwareKeyboardPlaybackCapture(
                    onToggle: { isPlaying.toggle() },
                    onSeek: { seconds in
                        requestSeek(currentTimeMs + Int(seconds * 1000))
                    }
                )
                .frame(width: 1, height: 1)
                .accessibilityHidden(true)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            AudioSession.configureForPlayback()
            if startOffsetMillis > 1_000 { seekRequest = startOffsetMillis }
            OrientationLock.lockLandscape()
            armRemoteBridge()
        }
        .onChange(of: didReachEnd) { _, ended in
            guard ended else { return }
            if let onEnded { onEnded() } else { onDismiss() }
        }
        .onChange(of: didError) { _, errored in
            if errored { onError?() }
        }
        .onChange(of: currentTimeMs) { _, ms in
            onProgress(ms)
            if ms / 1000 != lastNowPlayingSecond {
                lastNowPlayingSecond = ms / 1000
                pushNowPlaying()
            }
        }
        .onChange(of: durationMs) { _, duration in
            if duration > 0 { onDuration?(duration) }
        }
        .onChange(of: isPlaying) { _, playing in
            onPlayingChanged?(playing)
            pushNowPlaying()
        }
        // Episode adjacency arrives with full metadata after the bridge is armed.
        .onChange(of: onNext != nil) { _, _ in bridge.onNextTrack = onNext }
        .onChange(of: onPrevious != nil) { _, _ in bridge.onPreviousTrack = onPrevious }
        .onDisappear {
            OrientationLock.unlock()
            NowPlayingCoordinator.shared.clearNowPlaying(if: bridge)
            NowPlayingCoordinator.shared.resignIfActive(bridge)
        }
    }

    private func requestSeek(_ ms: Int) {
        let target = durationMs > 0 ? min(max(0, ms), durationMs) : max(0, ms)
        currentTimeMs = target
        onProgress(target)
        seekRequest = target
    }

    private func armRemoteBridge() {
        bridge.onPlay = { isPlaying = true }
        bridge.onPause = { isPlaying = false }
        bridge.onToggle = { isPlaying.toggle() }
        bridge.onNextTrack = onNext
        bridge.onPreviousTrack = onPrevious
        bridge.onSkip = { s in requestSeek(currentTimeMs + Int(s * 1000)) }
        bridge.onSeekTo = { t in requestSeek(Int(t * 1000)) }
        NowPlayingCoordinator.shared.setActive(bridge)
        pushNowPlaying()
    }

    private func pushNowPlaying() {
        NowPlayingCoordinator.shared.updateNowPlaying(NowPlayingInfo(
            title: title,
            artist: nil,
            duration: durationMs > 0 ? Double(durationMs) / 1000 : nil,
            elapsed: Double(currentTimeMs) / 1000,
            rate: isPlaying ? 1 : 0,
            artworkURL: artworkURL
        ))
    }

    // VLC renders aspect-fit inside its drawable; scaling the drawable by the
    // screen/video aspect-ratio mismatch turns fit into fill.
    private func fillScale(screen: CGSize) -> CGFloat {
        guard videoSize.width > 0, videoSize.height > 0, screen.width > 0, screen.height > 0 else { return 1 }
        let screenAR = screen.width / screen.height
        let videoAR = videoSize.width / videoSize.height
        return max(videoAR / screenAR, screenAR / videoAR)
    }
}

// MARK: - Track model

struct VLCTrack: Hashable, Identifiable {
    let id: Int32
    let name: String
}

// MARK: - VLC UIView wrapper

final class VLCDrawableView: UIView {
    let player = VLCMediaPlayer()
}

struct VLCDrawableRepresentable: UIViewRepresentable {
    let url: URL
    var headers: [String: String] = [:]
    var sidecarSubtitleURLs: [URL] = []
    @Binding var isPlaying: Bool
    @Binding var currentTimeMs: Int
    @Binding var durationMs: Int
    @Binding var didReachEnd: Bool
    @Binding var didError: Bool
    @Binding var isBuffering: Bool
    @Binding var availableSubtitleTracks: [VLCTrack]
    @Binding var availableAudioTracks: [VLCTrack]
    @Binding var currentSubtitleID: Int32
    @Binding var currentAudioID: Int32
    @Binding var videoSize: CGSize
    let seekRequestMs: Int?
    let rateRequest: Float?
    let subtitleRequest: Int32?
    let audioRequest: Int32?
    let subtitleDelayRequestMs: Int?

    func makeUIView(context: Context) -> VLCDrawableView {
        let view = VLCDrawableView()
        view.backgroundColor = .black
        // VLC attaches a tap recognizer to its drawable's parent; keep it off SwiftUI's host.
        view.isUserInteractionEnabled = false
        let videoSurface = UIView(frame: view.bounds)
        videoSurface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(videoSurface)
        let media = VLCMedia(url: url)
        var options: [String: Any] = [
            "network-caching": 3000,
            "http-reconnect": true
        ]
        if let authorization = headers.first(where: { $0.key.caseInsensitiveCompare("Authorization") == .orderedSame })?.value,
           authorization.lowercased().hasPrefix("basic "),
           let data = Data(base64Encoded: String(authorization.dropFirst(6))),
           let credentials = String(data: data, encoding: .utf8),
           let separator = credentials.firstIndex(of: ":") {
            options["http-user"] = String(credentials[..<separator])
            options["http-pwd"] = String(credentials[credentials.index(after: separator)...])
        }
        media.addOptions(options)
        view.player.media = media
        view.player.delegate = context.coordinator
        view.player.drawable = videoSurface
        // Side-load downloaded sidecar subtitles; VLC then lists them in the picker
        // next to any embedded tracks. `enforce: false` leaves selection to the user.
        for slave in sidecarSubtitleURLs {
            view.player.addPlaybackSlave(slave, type: .subtitle, enforce: false)
        }
        if isPlaying { view.player.play() }
        return view
    }

    func updateUIView(_ uiView: VLCDrawableView, context: Context) {
        let player = uiView.player
        if isPlaying, !player.isPlaying { player.play() }
        else if !isPlaying, player.isPlaying { player.pause() }

        if let target = seekRequestMs, target != context.coordinator.lastSeekRequest {
            context.coordinator.lastSeekRequest = target
            player.time = VLCTime(int: Int32(target))
        }

        if let r = rateRequest, r != context.coordinator.lastRateRequest {
            context.coordinator.lastRateRequest = r
            player.rate = r
        }

        if let s = subtitleRequest, s != context.coordinator.lastSubtitleRequest {
            context.coordinator.lastSubtitleRequest = s
            player.currentVideoSubTitleIndex = s
        }

        if let a = audioRequest, a != context.coordinator.lastAudioRequest {
            context.coordinator.lastAudioRequest = a
            player.currentAudioTrackIndex = a
        }

        if let delayMs = subtitleDelayRequestMs, delayMs != context.coordinator.lastSubtitleDelayRequestMs {
            context.coordinator.lastSubtitleDelayRequestMs = delayMs
            player.currentVideoSubTitleDelay = delayMs * 1_000
        }
    }

    static func dismantleUIView(_ uiView: VLCDrawableView, coordinator: Coordinator) {
        uiView.player.stop()
        uiView.player.delegate = nil
        // Release the audio session on a real close, not a track-switch rebuild.
        MainActor.assumeIsolated {
            if !VideoPlayerViewModel.shared.isPresented { AudioSession.deactivate() }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, VLCMediaPlayerDelegate {
        var parent: VLCDrawableRepresentable
        var lastSeekRequest: Int?
        var lastRateRequest: Float?
        var lastSubtitleRequest: Int32?
        var lastAudioRequest: Int32?
        var lastSubtitleDelayRequestMs: Int?

        init(parent: VLCDrawableRepresentable) {
            self.parent = parent
        }

        nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
            guard let player = aNotification.object as? VLCMediaPlayer else { return }
            let t = Int(player.time.intValue)
            let d = Int(player.media?.length.intValue ?? 0)
            let subTracks = readSubtitleTracks(player)
            let audioTracks = readAudioTracks(player)
            let currentSub = player.currentVideoSubTitleIndex
            let currentAudio = player.currentAudioTrackIndex
            let size = player.videoSize
            Task { @MainActor in
                self.parent.currentTimeMs = t
                if d > 0 { self.parent.durationMs = d }
                self.parent.isBuffering = false
                if size != .zero, self.parent.videoSize != size {
                    self.parent.videoSize = size
                }
                if self.parent.availableSubtitleTracks != subTracks {
                    self.parent.availableSubtitleTracks = subTracks
                }
                if self.parent.availableAudioTracks != audioTracks {
                    self.parent.availableAudioTracks = audioTracks
                }
                self.parent.currentSubtitleID = currentSub
                self.parent.currentAudioID = currentAudio
            }
        }

        nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
            guard let player = aNotification.object as? VLCMediaPlayer else { return }
            let state = player.state
            let d = Int(player.media?.length.intValue ?? 0)
            let subTracks = readSubtitleTracks(player)
            let audioTracks = readAudioTracks(player)
            Task { @MainActor in
                if d > 0 { self.parent.durationMs = d }
                if !subTracks.isEmpty, self.parent.availableSubtitleTracks != subTracks {
                    self.parent.availableSubtitleTracks = subTracks
                }
                if !audioTracks.isEmpty, self.parent.availableAudioTracks != audioTracks {
                    self.parent.availableAudioTracks = audioTracks
                }
                switch state {
                case .ended:
                    // Only a true end-of-stream completes; VLC delivers .ended
                    // first at real EOF, and didReachEnd latches under this guard.
                    if !self.parent.didReachEnd { self.parent.didReachEnd = true }
                case .buffering, .opening:
                    self.parent.isBuffering = true
                case .playing:
                    self.parent.isBuffering = false
                    if !self.parent.isPlaying { self.parent.isPlaying = true }
                case .paused:
                    if self.parent.isPlaying { self.parent.isPlaying = false }
                case .stopped:
                    // A mid-stream stop is an interruption, not completion — don't
                    // set didReachEnd or it would falsely auto-advance/dismiss.
                    self.parent.isBuffering = false
                case .error:
                    // Surface a playback failure so the user gets an error + retry
                    // instead of a silent black screen.
                    self.parent.isBuffering = false
                    self.parent.didError = true
                default:
                    break
                }
            }
        }

        private nonisolated func readSubtitleTracks(_ player: VLCMediaPlayer) -> [VLCTrack] {
            zip(
                player.videoSubTitlesIndexes.compactMap { ($0 as? NSNumber)?.int32Value },
                player.videoSubTitlesNames.compactMap { $0 as? String }
            )
            .filter { $0.0 != -1 }
            .map { VLCTrack(id: $0.0, name: $0.1) }
        }

        private nonisolated func readAudioTracks(_ player: VLCMediaPlayer) -> [VLCTrack] {
            zip(
                player.audioTrackIndexes.compactMap { ($0 as? NSNumber)?.int32Value },
                player.audioTrackNames.compactMap { $0 as? String }
            )
            .filter { $0.0 != -1 }
            .map { VLCTrack(id: $0.0, name: $0.1) }
        }
    }
}
