import SwiftUI

/// Plays a resolved remote/file PlaybackSource. Same AVKit-vs-VLC policy as
/// the item players, driven by a PlaybackSource directly (no library item).
/// Both engines wear the full PlayerChrome; embedded tracks come from the file.
struct FilePlayerScreen: View {
    let source: PlaybackSource
    let title: String
    @AppStorage("enveplex.vlcEnabled") private var vlcEnabled = true
    @Environment(\.dismiss) private var dismiss
    @State private var playbackFailed = false

    private static let avkitContainers: Set<String> = ["mp4", "m4v", "mov", "hls", "m3u8"]

    private var useVLC: Bool {
        guard vlcEnabled, !source.isHLS else { return false }
        guard let container = source.container?.lowercased(), !container.isEmpty else { return true }
        return !Self.avkitContainers.contains(container)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if playbackFailed {
                playbackFailedView
            } else if useVLC {
                VLCVideoPlayerView(
                    title: title,
                    playbackURL: source.url,
                    headers: source.headers,
                    startOffsetMillis: 0,
                    onDismiss: { dismiss() },
                    onProgress: { _ in },
                    onError: { playbackFailed = true }
                )
            } else {
                AVKitVideoPlayerView(
                    title: title,
                    url: source.url,
                    headers: source.headers,
                    startOffsetMillis: 0,
                    audioTracks: [],
                    subtitleTracks: [],
                    selectedAudioID: nil,
                    selectedSubtitleID: PlexVideoTrack.subtitlesOffID,
                    introMarker: nil,
                    creditsMarker: nil,
                    chapters: [],
                    onDismiss: { dismiss() },
                    onProgress: { _ in },
                    onEnded: { dismiss() },
                    onStreamDead: { playbackFailed = true },
                    onSelectAudio: { _ in },
                    onSelectSubtitle: { _ in }
                )
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }

    private var playbackFailedView: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(.white.opacity(0.85))
            Text("Playback Failed")
                .font(.marqueeDisplay(20))
                .foregroundStyle(.white)
            Text("This file couldn't be played.")
                .font(.marqueeUI(14))
                .foregroundStyle(.white.opacity(0.7))
            Button("Close") { dismiss() }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundStyle(.black)
                .padding(.top, 8)
        }
        .padding(32)
    }
}
