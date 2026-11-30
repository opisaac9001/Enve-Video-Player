import SwiftUI
import AVKit

// Player selection: HLS or AVKit-friendly containers go through AVPlayer;
// anything else routes to VLC when the user has it enabled.
struct VideoPlayerSheet: View {
    let item: PlexPlayable
    @State private var playerVM = VideoPlayerViewModel.shared
    @AppStorage("enveplex.vlcEnabled") private var vlcEnabled = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    // Next-episode prompt state
    @State private var showNextEpisodePrompt = false
    @State private var nextCountdownTask: Task<Void, Never>?
    @State private var countdown = 10
    // Latched by Cancel so the prompt doesn't re-appear on the next progress tick.
    @State private var nextPromptDeclined = false

    // Bumping this rebuilds the player view to start a fresh transcode session at
    // the live position after the server reaps an idle (paused) session.
    @State private var reloadToken = 0
    @State private var backgroundedAt: Date?

    // Drives the Live Activity's play/pause glyph; both engines report it.
    @State private var isPlaying = true

    private static let avkitContainers: Set<String> = ["mp4", "m4v", "mov", "hls", "m3u8"]

    // Tracks the playing item across auto-advance; `item` is only the episode
    // the sheet was opened with.
    private var activeItem: PlexPlayable { playerVM.currentItem ?? item }

    private func useVLC(for source: PlaybackSource) -> Bool {
        guard vlcEnabled, !source.isHLS else { return false }
        guard let container = source.container?.lowercased(), !container.isEmpty else { return true }
        return !Self.avkitContainers.contains(container)
    }

    var body: some View {
        ZStack {
            Group {
                if let source = playerVM.playbackSource {
                    if useVLC(for: source) {
                        vlcPlayer(source: source)
                    } else {
                        avkitPlayer(source: source)
                    }
                } else {
                    preparingView
                }
            }
            // Both player wrappers only configure their backend on appear, so a new
            // episode (or a session-recovery rebuild) must recreate the player view.
            .id("\(activeItem.id)#\(reloadToken)")

            // Both engines wear the custom overlay now, so the prompt lives here.
            if showNextEpisodePrompt, let next = playerVM.nextEpisodePlayable {
                NextEpisodeOverlay(
                    nextTitle: next.displayTitle,
                    countdown: countdown,
                    onPlayNow: {
                        cancelNextEpisode()
                        Task { await advanceToNext(trigger: .automatic) }
                    },
                    onDismiss: {
                        nextPromptDeclined = true
                        cancelNextEpisode()
                    }
                )
            }

            if playerVM.recoveryExhausted {
                ZStack {
                    Color.black.opacity(0.92).ignoresSafeArea()
                    VStack(spacing: 16) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.system(size: 44))
                            .foregroundStyle(.white.opacity(0.85))
                        Text("Can't Reach Server")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                        Text(playerVM.playbackFailureMessage ?? "Playback was interrupted and couldn't be restored. Check that your server is online.")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.7))
                            .multilineTextAlignment(.center)
                        HStack(spacing: 12) {
                            Button {
                                playerVM.resetRecoveryBudget()
                                recoverPlayback()
                            } label: {
                                Label("Retry", systemImage: "arrow.clockwise").padding(.horizontal, 8)
                            }
                            .buttonStyle(.borderedProminent)
                            Button {
                                NowShowingActivityManager.shared.end()
                                playerVM.dismiss()
                                dismiss()
                            } label: {
                                Text("Close").padding(.horizontal, 8)
                            }
                            .buttonStyle(.bordered)
                            .tint(.white)
                        }
                        .padding(.top, 4)
                    }
                    .padding(40)
                }
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .task(id: activeItem.id) {
            isPlaying = true
            nextPromptDeclined = false
            startActivity()
        }
        .onDisappear { NowShowingActivityManager.shared.end() }
        .onChange(of: playerVM.currentItem) { _, newItem in
            // Item changed (next episode loaded) — reset prompt state
            if newItem != nil {
                showNextEpisodePrompt = false
                cancelNextEpisode()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                backgroundedAt = Date()
            case .active:
                // Returning to the foreground is a fresh interaction — restore the
                // recovery budget so a new dead-session can always be rebuilt.
                playerVM.resetRecoveryBudget()
                // A transcode session is almost certainly reaped after a long
                // background; rebuild proactively so resume is instant instead of
                // waiting on the stall watchdog. Direct streams (non-HLS) survive.
                if let since = backgroundedAt, Date().timeIntervalSince(since) > 45,
                   playerVM.playbackSource?.isHLS == true {
                    recoverPlayback()
                }
                backgroundedAt = nil
            default:
                break
            }
        }
    }

    @ViewBuilder
    private func vlcPlayer(source: PlaybackSource) -> some View {
        VLCVideoPlayerView(
            title: activeItem.displayTitle,
            playbackURL: source.url,
            headers: source.headers,
            startOffsetMillis: playerVM.resumeOverrideMillis ?? activeItem.resumeMillis,
            captureItem: activeItem,
            introMarker: playerVM.fullMetadata?.markers.first { $0.kind == .intro },
            creditsMarker: playerVM.fullMetadata?.markers.first { $0.kind == .credits },
            chapters: playerVM.fullMetadata?.chapters ?? [],
            bifURL: playerVM.bifURL,
            trickplay: playerVM.fullMetadata?.trickplay,
            artworkURL: playerVM.artworkURL,
            onDismiss: { cancelNextEpisode(); NowShowingActivityManager.shared.end(); playerVM.dismiss(); dismiss() },
            onProgress: { ms in playerVM.reportProgress(offsetMillis: ms); updateActivity(offsetMs: ms); checkNearEnd(offsetMs: ms) },
            onDuration: { playerVM.reportDuration(durationMillis: $0) },
            onEnded: { handleEnded() },
            onError: { recoverPlayback() },
            onPlayingChanged: { playing in playerVM.setPlaying(playing); isPlaying = playing },
            onNext: playerVM.nextEpisodePlayable != nil ? { advanceManuallyToNext() } : nil,
            onPrevious: playerVM.previousEpisodePlayable != nil ? { Task { await advanceToPrevious() } } : nil
        )
    }

    @ViewBuilder
    private func avkitPlayer(source: PlaybackSource) -> some View {
        AVKitVideoPlayerView(
            title: activeItem.displayTitle,
            url: source.url,
            headers: source.headers,
            startOffsetMillis: playerVM.resumeOverrideMillis ?? activeItem.resumeMillis,
            timelineOffsetMillis: source.timelineOffsetMillis,
            sourceDurationMillis: source.sourceDurationMillis,
            onServerSeek: source.requiresServerSeek ? { position in
                Task {
                    guard await playerVM.seekOnServer(toMillis: position) else { return }
                    reloadToken += 1
                }
            } : nil,
            audioTracks: playerVM.fullMetadata?.audioTracks ?? [],
            subtitleTracks: playerVM.fullMetadata?.subtitleTracks ?? [],
            selectedAudioID: playerVM.selectedAudioTrackID,
            selectedSubtitleID: playerVM.selectedSubtitleTrackID,
            introMarker: playerVM.fullMetadata?.markers.first { $0.kind == .intro },
            creditsMarker: playerVM.fullMetadata?.markers.first { $0.kind == .credits },
            chapters: playerVM.fullMetadata?.chapters ?? [],
            bifURL: playerVM.bifURL,
            trickplay: playerVM.fullMetadata?.trickplay,
            artworkURL: playerVM.artworkURL,
            onDismiss: { cancelNextEpisode(); NowShowingActivityManager.shared.end(); playerVM.dismiss(); dismiss() },
            onProgress: { ms in playerVM.reportProgress(offsetMillis: ms); updateActivity(offsetMs: ms); checkNearEnd(offsetMs: ms) },
            onDuration: { playerVM.reportDuration(durationMillis: $0) },
            onEnded: { handleEnded() },
            onPlayingChanged: { playing in playerVM.setPlaying(playing); isPlaying = playing },
            onStreamDead: { recoverPlayback() },
            onNext: playerVM.nextEpisodePlayable != nil ? { advanceManuallyToNext() } : nil,
            onPrevious: playerVM.previousEpisodePlayable != nil ? { Task { await advanceToPrevious() } } : nil,
            onCapture: { openURL(EnveNotesCaptureLink.url(item: activeItem, timestampMillis: playerVM.reportedProgressMillis)) },
            onSelectAudio: { id in changeTrack(audioID: id, subtitleID: nil) },
            onSelectSubtitle: { id in changeTrack(audioID: nil, subtitleID: id) }
        )
    }

    private var preparingView: some View {
        ZStack(alignment: .topLeading) {
            ProgressView("Preparing playback…")
                .tint(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
            Button {
                playerVM.dismiss()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .padding(.top, 8)
            .padding(.leading, 16)
            .accessibilityLabel("Close")
        }
    }

    // MARK: - Live Activity

    private func startActivity() {
        let item = activeItem
        let dur = item.durationMillis
        let pos = playerVM.reportedProgressMillis
        let progress = dur > 0 ? min(1, Double(pos) / Double(dur)) : 0
        let remaining = dur > pos ? (dur - pos) / 1000 : 0
        NowShowingActivityManager.shared.start(
            title: item.displayTitle,
            subtitle: "",
            ratingKey: item.ratingKey,
            progress: progress,
            remainingSeconds: remaining,
            artworkURL: playerVM.artworkURL
        )
    }

    private func updateActivity(offsetMs: Int) {
        let dur = activeItem.durationMillis
        let progress = dur > 0 ? min(1, Double(offsetMs) / Double(dur)) : 0
        let remaining = dur > offsetMs ? (dur - offsetMs) / 1000 : 0
        NowShowingActivityManager.shared.update(progress: progress, isPlaying: isPlaying, remainingSeconds: remaining)
    }

    private func recoverPlayback() {
        // Only rebuild while in the foreground — a rebuild during PiP/background
        // would tear the active PiP player out from under itself. The proactive
        // .active handler and stall watchdog catch it once foregrounded.
        guard scenePhase == .active else { return }
        // Both engines go through the recovery budget: HLS rebuilds a fresh
        // transcode URL, direct-play re-attempts the stream at the live position —
        // and a truly dead source stops retrying instead of looping forever.
        Task {
            guard await playerVM.prepareRecovery() else { return }
            reloadToken += 1
        }
    }

    // A track switch re-negotiates the stream with the chosen track ids before
    // rebuilding the player, so providers that bake the track choice into the
    // stream server-side (Plex/Jellyfin/Emby/Silo) reflect it and session
    // reports carry the new indices. Must await the re-negotiation before the
    // reloadToken bump — the rebuilt player reads the freshly cached source.
    private func changeTrack(audioID: Int?, subtitleID: Int?) {
        Task {
            guard await playerVM.applyTrackChange(audioID: audioID, subtitleID: subtitleID) else { return }
            reloadToken += 1
        }
    }

    // MARK: - Next episode logic

    private func checkNearEnd(offsetMs: Int) {
        guard playerVM.nextEpisodePlayable != nil,
              let duration = playerVM.fullMetadata?.durationMillis, duration > 0 else { return }
        let remaining = duration - offsetMs
        // Seeking back out of the ending withdraws the prompt (and un-declines it).
        if showNextEpisodePrompt || nextPromptDeclined, remaining > 35_000 {
            cancelNextEpisode()
            nextPromptDeclined = false
            return
        }
        guard !showNextEpisodePrompt, !nextPromptDeclined else { return }
        if remaining > 0 && remaining <= 30_000 {
            showNextEpisodePrompt = true
            // Count down the episode's actual tail so auto-advance lands at the
            // real end instead of cutting the last ~20s off.
            startCountdown(seconds: max(1, remaining / 1_000))
        }
    }

    private func handleEnded() {
        playerVM.playbackCompleted = true
        guard playerVM.nextEpisodePlayable != nil, !nextPromptDeclined else {
            playerVM.dismiss()
            dismiss()
            return
        }
        if showNextEpisodePrompt {
            cancelNextEpisode()
            Task { await advanceToNext(trigger: .automatic) }
        } else {
            // No duration metadata, so the prompt never appeared — offer it now.
            showNextEpisodePrompt = true
            startCountdown(seconds: 10)
        }
    }

    private func startCountdown(seconds: Int) {
        cancelNextEpisode()
        showNextEpisodePrompt = true
        countdown = seconds
        nextCountdownTask = Task { @MainActor in
            while countdown > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                // Hold the countdown while paused — advancing mid-pause would
                // yank the user off a frame they chose to sit on.
                if isPlaying { countdown -= 1 }
            }
            if !Task.isCancelled {
                await advanceToNext(trigger: .automatic)
            }
        }
    }

    private func advanceToNext(trigger: VideoPlayerViewModel.NextEpisodeTrigger) async {
        showNextEpisodePrompt = false
        await playerVM.playNext(trigger: trigger)
    }

    // The chrome's Next can fire while the Up Next countdown runs; stop it so the
    // countdown can't advance a second time.
    private func advanceManuallyToNext() {
        cancelNextEpisode()
        Task { await advanceToNext(trigger: .manual) }
    }

    private func advanceToPrevious() async {
        cancelNextEpisode()
        await playerVM.playPrevious()
    }

    private func cancelNextEpisode() {
        nextCountdownTask?.cancel()
        nextCountdownTask = nil
        showNextEpisodePrompt = false
    }
}

// MARK: - Next episode overlay

private struct NextEpisodeOverlay: View {
    let nextTitle: String
    let countdown: Int
    let onPlayNow: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                VStack(alignment: .trailing, spacing: 12) {
                    Text("Up Next")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Text(nextTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing)
                    HStack(spacing: 10) {
                        Button(action: onDismiss) {
                            Text("Cancel")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(.ultraThinMaterial)
                                .clipShape(Capsule())
                        }
                        Button(action: onPlayNow) {
                            HStack(spacing: 6) {
                                Image(systemName: "play.fill")
                                Text("Play Now (\(countdown))")
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(Color.white)
                            .clipShape(Capsule())
                        }
                    }
                }
                .padding(20)
            }
            .background(
                LinearGradient(
                    colors: [.black.opacity(0.7), .clear],
                    startPoint: .bottom, endPoint: .top
                )
            )
        }
        .ignoresSafeArea()
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .animation(.easeInOut(duration: 0.3), value: countdown)
    }
}

// User-tunable subtitle styling for the AVKit player. iOS already honors the
// system Accessibility caption style — these settings layer on top via
// `textStyleRules`. When the user picks "System", no rule is applied and the
// OS settings win on their own.
enum SubtitleStyle {
    static let scaleKey = "enveplex.subtitleScale"
    static let colorKey = "enveplex.subtitleColor"
    static let backgroundKey = "enveplex.subtitleBackground"

    enum ColorChoice: String, CaseIterable, Identifiable {
        case system, white, yellow
        var id: String { rawValue }
        var label: String {
            switch self {
            case .system: return "System"
            case .white:  return "White"
            case .yellow: return "Yellow"
            }
        }
    }

    enum BackgroundChoice: String, CaseIterable, Identifiable {
        case system, none, translucent, opaque
        var id: String { rawValue }
        var label: String {
            switch self {
            case .system:      return "System"
            case .none:        return "None"
            case .translucent: return "Translucent"
            case .opaque:      return "Solid"
            }
        }
    }

    static func apply(to item: AVPlayerItem?) {
        guard let item else { return }
        var attributes: [String: Any] = [:]
        let scale = UserDefaults.standard.double(forKey: scaleKey)
        if scale > 0 && scale != 1.0 {
            attributes[kCMTextMarkupAttribute_RelativeFontSize as String] = scale * 100
        }
        if let raw = UserDefaults.standard.string(forKey: colorKey),
           let choice = ColorChoice(rawValue: raw), choice != .system {
            attributes[kCMTextMarkupAttribute_ForegroundColorARGB as String] = colorComponents(choice)
        }
        if let raw = UserDefaults.standard.string(forKey: backgroundKey),
           let choice = BackgroundChoice(rawValue: raw), choice != .system {
            attributes[kCMTextMarkupAttribute_BackgroundColorARGB as String] = backgroundComponents(choice)
        }
        if attributes.isEmpty {
            item.textStyleRules = nil
            return
        }
        if let rule = AVTextStyleRule(textMarkupAttributes: attributes) {
            item.textStyleRules = [rule]
        }
    }

    private static func colorComponents(_ choice: ColorChoice) -> [CGFloat] {
        switch choice {
        case .system: return [1, 1, 1, 1]
        case .white:  return [1, 1, 1, 1]
        case .yellow: return [1, 1, 1, 0]
        }
    }

    private static func backgroundComponents(_ choice: BackgroundChoice) -> [CGFloat] {
        switch choice {
        case .system:      return [0, 0, 0, 0]
        case .none:        return [0, 0, 0, 0]
        case .translucent: return [0.5, 0, 0, 0]
        case .opaque:      return [1, 0, 0, 0]
        }
    }
}
