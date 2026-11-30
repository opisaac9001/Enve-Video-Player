import SwiftUI
import AVKit

private enum ChromeGestureKind { case none, ignored, volume, seek }

private struct ChromeGestureHUD {
    let icon: String
    let text: String
    let progress: Double?
}

// Playback controls always use the dark palette, independently of the app theme.
struct PlayerChrome: View {
    let title: String
    let isPlaying: Bool
    let currentTimeMs: Int
    let durationMs: Int
    let isBuffering: Bool
    let subtitleTracks: [PlayerTrack]
    let audioTracks: [PlayerTrack]
    let currentSubtitleID: Int
    let currentAudioID: Int
    let subtitleOffID: Int
    let introMarker: PlexMarker?
    let creditsMarker: PlexMarker?
    let chapters: [PlexChapter]
    var isPiPActive = false
    var bifURL: URL? = nil
    var trickplay: PlexTrickplayInfo? = nil
    var subtitleOffsetMillis = 0
    var isAspectFill = false

    var onPlayPause: () -> Void
    var onSeek: (Int) -> Void            // absolute ms
    var onSetRate: (Float) -> Void
    var onSelectSubtitle: (Int) -> Void
    var onSelectAudio: (Int) -> Void
    var onDismiss: () -> Void
    var onTogglePiP: (() -> Void)? = nil
    var onCapture: (() -> Void)? = nil
    var onAdjustSubtitleOffset: ((Int) -> Void)? = nil
    var onResetSubtitleOffset: (() -> Void)? = nil
    var onSetAspectFill: ((Bool) -> Void)? = nil
    var onPreviousEpisode: (() -> Void)? = nil
    var onNextEpisode: (() -> Void)? = nil

    @ObservedObject private var theme = ThemeManager.shared
    @AppStorage("enveplex.playerSwipeGesturesEnabled") private var swipeGesturesEnabled = true
    @State private var areControlsVisible = true
    @State private var controlsHideTask: Task<Void, Never>?
    @State private var isScrubbing = false
    @State private var scrubMs: Double = 0
    @State private var rate: Float = 1.0
    @State private var showTrackSheet = false
    @State private var showChapterSheet = false
    @State private var gestureMode: ChromeGestureKind = .none
    @State private var gestureStart: Double = 0
    @State private var seekStartMs = 0
    @State private var hud: ChromeGestureHUD?
    @State private var hudDismissTask: Task<Void, Never>?
    @State private var bifLoader: BIFThumbnailLoader?
    @State private var trickplayLoader: JellyfinTrickplayLoader?

    private var ink: MarqueePalette {
        .ink(accent: Marquee.accent(fromHex: theme.currentThemeHex))
    }

    private var activeSkipMarker: (label: String, marker: PlexMarker)? {
        if let m = introMarker, currentTimeMs >= m.startMillis, currentTimeMs < m.endMillis {
            return ("Skip Intro", m)
        }
        if let m = creditsMarker, currentTimeMs >= m.startMillis, currentTimeMs < m.endMillis {
            return ("Skip Credits", m)
        }
        return nil
    }

    private var scrubberTicks: [Double] {
        guard durationMs > 0 else { return [] }
        let total = Double(durationMs)
        var ticks = chapters.map { Double($0.startMillis) / total }
        if let m = introMarker { ticks.append(Double(m.startMillis) / total) }
        if let m = creditsMarker { ticks.append(Double(m.startMillis) / total) }
        // Chapter and marker positions can coincide; ForEach needs unique IDs.
        return Array(Set(ticks)).sorted()
    }

    var body: some View {
        GeometryReader { geo in
            let safe = mergedSafeInsets(geo.safeAreaInsets)
            ZStack {
                // Bottom hit layer: double-tap halves seek ±15s, single tap toggles
                // controls; vertical drag on the right = volume, horizontal drag =
                // seek; pinch toggles fill. (Dismiss is the ✕ button.)
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(gestureDrag(size: geo.size))
                    .simultaneousGesture(
                        SpatialTapGesture(count: 2)
                            .onEnded { value in doubleTapSeek(at: value.location, size: geo.size) }
                            .exclusively(before: SpatialTapGesture().onEnded { _ in toggleControls() })
                    )
                    .simultaneousGesture(
                        MagnifyGesture()
                            .onEnded { value in
                                guard onSetAspectFill != nil else { return }
                                let fill = value.magnification > 1
                                guard fill != isAspectFill else { return }
                                onSetAspectFill?(fill)
                                flashHUD(ChromeGestureHUD(
                                    icon: fill ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left",
                                    text: fill ? "Fill" : "Fit",
                                    progress: nil
                                ))
                            }
                    )

                if isBuffering, !areControlsVisible, !isScrubbing {
                    ProgressView().tint(.white).scaleEffect(1.4)
                }

                if areControlsVisible {
                    // The native player dims the video uniformly, not with gradients.
                    Color.black.opacity(0.4)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)

                    overlay(safe: safe)
                        .transition(.opacity)
                }

                if let skip = activeSkipMarker, areControlsVisible {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            QuietButton(title: skip.label) {
                                onSeek(skip.marker.endMillis)
                            }
                            .padding(.trailing, max(safe.trailing, 16) + 8)
                            .padding(.bottom, safe.bottom + 110)
                        }
                    }
                }

                if isScrubbing, let img = scrubThumbnail(atMs: Int(scrubMs)) {
                    VStack {
                        Spacer()
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 168, height: 94)
                            .clipShape(RoundedRectangle(cornerRadius: Marquee.radiusPoster, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: Marquee.radiusPoster, style: .continuous)
                                    .strokeBorder(.white.opacity(0.5), lineWidth: 1)
                            }
                            .shadow(radius: 6)
                            .padding(.bottom, max(safe.bottom, 16) + 78)
                    }
                    .allowsHitTesting(false)
                }

                if let hud { gestureHUD(hud).allowsHitTesting(false) }
            }
        }
        .ignoresSafeArea()
        .statusBarHidden(!areControlsVisible)
        .environment(\.marquee, ink)
        .onAppear {
            scheduleControlsHide()
            if bifLoader == nil, bifURL != nil {
                let loader = BIFThumbnailLoader(url: bifURL)
                loader.loadIfNeeded()
                bifLoader = loader
            }
            if trickplayLoader == nil, trickplay != nil {
                trickplayLoader = JellyfinTrickplayLoader(info: trickplay)
            }
        }
        .onChange(of: isPlaying) { _, playing in
            // Native behavior: controls stay up while paused, resume hiding on play.
            if playing {
                if areControlsVisible { scheduleControlsHide() }
            } else {
                cancelControlsHide()
                withAnimation(.easeInOut(duration: 0.2)) { areControlsVisible = true }
            }
        }
        .onDisappear {
            controlsHideTask?.cancel()
            hudDismissTask?.cancel()
        }
        .sheet(isPresented: $showTrackSheet) {
            MarqueeTrackSheet(
                subtitleTracks: subtitleTracks,
                audioTracks: audioTracks,
                currentSubtitleID: currentSubtitleID,
                currentAudioID: currentAudioID,
                subtitleOffID: subtitleOffID,
                subtitleOffsetMillis: subtitleOffsetMillis,
                onSelectSubtitle: { onSelectSubtitle($0) },
                onSelectAudio: { onSelectAudio($0) },
                onAdjustSubtitleOffset: onAdjustSubtitleOffset,
                onResetSubtitleOffset: onResetSubtitleOffset,
                onDismiss: { showTrackSheet = false }
            )
            .environment(\.marquee, ink)
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showChapterSheet) {
            MarqueeChapterSheet(chapters: chapters, currentTimeMs: currentTimeMs) { ch in
                onSeek(ch.startMillis)
                showChapterSheet = false
            } onDismiss: {
                showChapterSheet = false
            }
            .environment(\.marquee, ink)
            .presentationDetents([.medium, .large])
        }
    }

    private func overlay(safe: EdgeInsets) -> some View {
        ZStack {
            centerControls
                .opacity(isScrubbing ? 0 : 1)
            VStack(spacing: 0) {
                topBar
                    .padding(.top, max(safe.top, 8))
                    .padding(.leading, max(safe.leading, 16))
                    .padding(.trailing, max(safe.trailing, 16))
                Spacer()
                bottomBar
                    .padding(.leading, max(safe.leading, 24))
                    .padding(.trailing, max(safe.trailing, 24))
                    .padding(.bottom, max(safe.bottom, 16))
            }
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        ZStack {
            VStack(spacing: 2) {
                Overline("Now Showing", color: .white.opacity(0.6))
                Text(title)
                    .font(.marqueeDisplay(17, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 96)
            HStack(spacing: 10) {
                GlyphButton(systemImage: "xmark", size: 40, glyphSize: 15, label: "Close") { onDismiss() }
                Spacer()
                if let onTogglePiP {
                    GlyphButton(
                        systemImage: isPiPActive ? "pip.exit" : "pip.enter",
                        size: 40,
                        glyphSize: 15,
                        label: "Picture in Picture"
                    ) { onTogglePiP() }
                }
                AirPlayRoutePickerView()
                    .frame(width: 40, height: 40)
                    .background {
                        MarqueeChrome(
                            shape: .circle,
                            fill: ink.bgElevated,
                            stroke: ink.hairline,
                            tint: ink.bgElevated
                        )
                    }
            }
        }
    }

    // MARK: - Center

    private var centerControls: some View {
        let hasEpisodeNav = onPreviousEpisode != nil || onNextEpisode != nil
        return HStack(spacing: hasEpisodeNav ? 24 : 48) {
            if let onPreviousEpisode {
                GlyphButton(systemImage: "backward.end.fill", size: 44, glyphSize: 16, label: "Previous Episode") {
                    onPreviousEpisode()
                    bumpControls()
                }
            }
            GlyphButton(systemImage: "gobackward.15", size: 56, glyphSize: 22, label: "Back 15 seconds") {
                skipBy(seconds: -15)
            }
            Button {
                onPlayPause()
                bumpControls()
            } label: {
                Group {
                    if isBuffering {
                        ProgressView().tint(ink.readableOnEmber).scaleEffect(1.3)
                    } else {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.marqueeUI(30, weight: .semibold))
                            .foregroundStyle(ink.readableOnEmber)
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: 78, height: 78)
                .background {
                    MarqueeChrome(
                        shape: .circle,
                        fill: ink.ember,
                        tint: ink.ember,
                        shadow: true
                    )
                }
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(isPlaying ? "Pause" : "Play")
            GlyphButton(systemImage: "goforward.15", size: 56, glyphSize: 22, label: "Forward 15 seconds") {
                skipBy(seconds: 15)
            }
            if let onNextEpisode {
                GlyphButton(systemImage: "forward.end.fill", size: 44, glyphSize: 16, label: "Next Episode") {
                    onNextEpisode()
                    bumpControls()
                }
            }
        }
    }

    // MARK: - Bottom

    private var bottomBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                Spacer()
                if !subtitleTracks.isEmpty || !audioTracks.isEmpty {
                    GlyphButton(
                        systemImage: "captions.bubble",
                        size: 40,
                        glyphSize: 16,
                        label: "Audio & Subtitles"
                    ) { showTrackSheet = true }
                }
                overflowMenu
            }
            ReelScrubber(
                currentTimeMs: currentTimeMs,
                durationMs: durationMs,
                isScrubbing: $isScrubbing,
                scrubMs: $scrubMs,
                ticks: scrubberTicks,
                onScrubChanged: { cancelControlsHide() },
                onSeek: { onSeek($0) },
                onScrubEnded: { if isPlaying { scheduleControlsHide() } }
            )
        }
    }

    private var overflowMenu: some View {
        Menu {
            Menu {
                ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { value in
                    Button {
                        rate = Float(value)
                        onSetRate(Float(value))
                        if isPlaying { scheduleControlsHide() }
                    } label: {
                        if rate == Float(value) {
                            Label(format(rate: value), systemImage: "checkmark")
                        } else {
                            Text(format(rate: value))
                        }
                    }
                }
            } label: {
                Label("Playback Speed", systemImage: "speedometer")
            }
            if !chapters.isEmpty {
                Button { showChapterSheet = true } label: {
                    Label("Chapters", systemImage: "list.bullet")
                }
            }
            if let onCapture {
                Button(action: onCapture) {
                    Label("Capture in Enve Notes", systemImage: "square.and.arrow.up")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.marqueeUI(16, weight: .semibold))
                .foregroundStyle(ink.text)
                .frame(width: 40, height: 40)
                .background {
                    MarqueeChrome(
                        shape: .circle,
                        fill: ink.bgElevated,
                        stroke: ink.hairline,
                        tint: ink.bgElevated
                    )
                }
        }
    }

    // MARK: - Actions

    private func skipBy(seconds: Int) {
        let target = max(0, min(durationMs, currentTimeMs + seconds * 1_000))
        onSeek(target)
        bumpControls()
    }

    private func doubleTapSeek(at location: CGPoint, size: CGSize) {
        let forward = location.x > size.width / 2
        let target = max(0, min(durationMs, currentTimeMs + (forward ? 15_000 : -15_000)))
        onSeek(target)
        flashHUD(ChromeGestureHUD(
            icon: forward ? "goforward.15" : "gobackward.15",
            text: forward ? "+15s" : "−15s",
            progress: nil
        ))
    }

    private func flashHUD(_ value: ChromeGestureHUD) {
        hud = value
        hudDismissTask?.cancel()
        hudDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            if Task.isCancelled { return }
            withAnimation(.easeInOut(duration: 0.2)) { hud = nil }
        }
    }

    // The chrome sits inside an ignoresSafeArea container, so the geometry's own
    // insets read zero; merge with the window's so the bars clear the status
    // bar / notch / home indicator in either orientation.
    private func mergedSafeInsets(_ geo: EdgeInsets) -> EdgeInsets {
        let win = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.safeAreaInsets ?? .zero
        return EdgeInsets(
            top: max(geo.top, win.top),
            leading: max(geo.leading, win.left),
            bottom: max(geo.bottom, win.bottom),
            trailing: max(geo.trailing, win.right)
        )
    }

    private func scrubThumbnail(atMs ms: Int) -> UIImage? {
        bifLoader?.thumbnail(atMs: ms) ?? trickplayLoader?.thumbnail(atMs: ms)
    }

    private func volumeIcon(for level: Double) -> String {
        switch level {
        case 0: "speaker.slash.fill"
        case ..<0.34: "speaker.wave.1.fill"
        case ..<0.67: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }

    private func bumpControls() {
        cancelControlsHide()
        if isPlaying { scheduleControlsHide() }
    }

    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) { areControlsVisible.toggle() }
        if areControlsVisible, isPlaying { scheduleControlsHide() }
    }

    private func gestureDrag(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { value in
                guard swipeGesturesEnabled else { return }
                hudDismissTask?.cancel()
                let dy = value.translation.height
                let dx = value.translation.width
                if gestureMode == .none {
                    if abs(dx) > abs(dy) {
                        gestureMode = .seek
                        seekStartMs = currentTimeMs
                    } else if value.startLocation.x > size.width / 2 {
                        gestureMode = .volume
                        gestureStart = Double(SystemVolume.current)
                        cancelControlsHide()
                    } else {
                        gestureMode = .ignored
                    }
                }
                switch gestureMode {
                case .volume:
                    let v = min(max(gestureStart - dy / max(size.height, 1), 0), 1)
                    SystemVolume.set(Float(v))
                    hud = ChromeGestureHUD(icon: volumeIcon(for: v), text: "\(Int(v * 100))%", progress: v)
                case .seek:
                    let total = max(durationMs, 1)
                    let deltaMs = Int(dx / max(size.width, 1) * Double(total))
                    let target = min(max(seekStartMs + deltaMs, 0), durationMs)
                    isScrubbing = true
                    scrubMs = Double(target)
                    hud = ChromeGestureHUD(icon: dx >= 0 ? "goforward" : "gobackward", text: MarqueeFormat.clockMs(target), progress: nil)
                case .none, .ignored:
                    break
                }
            }
            .onEnded { _ in
                guard swipeGesturesEnabled else { return }
                if gestureMode == .seek {
                    isScrubbing = false
                    onSeek(Int(scrubMs))
                    if isPlaying { scheduleControlsHide() }
                }
                gestureMode = .none
                withAnimation(.easeInOut(duration: 0.2)) { hud = nil }
            }
    }

    private func gestureHUD(_ hud: ChromeGestureHUD) -> some View {
        VStack(spacing: 8) {
            Image(systemName: hud.icon).font(.system(size: 28)).foregroundStyle(.white)
            Text(hud.text).font(.headline.monospacedDigit()).foregroundStyle(.white)
            if let p = hud.progress {
                Capsule().fill(.white.opacity(0.3)).frame(width: 120, height: 4)
                    .overlay(alignment: .leading) {
                        Capsule().fill(ink.ember).frame(width: 120 * p, height: 4)
                    }
            }
        }
        .padding(22)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Marquee.radiusInner, style: .continuous))
    }

    private func scheduleControlsHide() {
        cancelControlsHide()
        controlsHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            if Task.isCancelled { return }
            withAnimation(.easeInOut(duration: 0.2)) { areControlsVisible = false }
        }
    }

    private func cancelControlsHide() {
        controlsHideTask?.cancel()
        controlsHideTask = nil
    }

    private func format(rate r: Double) -> String {
        r == 1.0 ? "1×" : String(format: "%g×", r)
    }
}
