import SwiftUI

struct OfflinePlayerView: View {
    let download: PlexDownload
    let onDismiss: @Sendable () -> Void
    @AppStorage("enveplex.vlcEnabled") private var vlcEnabled = true

    private let downloadService = PlexDownloadService.shared

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let url = download.localURL {
                let item = playableItem
                let downloadID = download.id
                let sidecars = download.subtitleSidecarURLs
                if shouldUseVLC(for: url, hasSidecars: !sidecars.isEmpty) {
                    VLCVideoPlayerView(
                        title: download.displayTitle,
                        playbackURL: url,
                        startOffsetMillis: download.resumeMillis,
                        captureItem: item,
                        subtitleSidecarURLs: sidecars,
                        onDismiss: onDismiss,
                        onProgress: { ms in
                            downloadService.updateResumePosition(downloadID: downloadID, millis: ms)
                        },
                        onEnded: {
                            downloadService.updateResumePosition(downloadID: downloadID, millis: download.durationMillis, completed: true)
                            onDismiss()
                        }
                    )
                } else {
                    AVKitVideoPlayerView(
                        title: download.displayTitle,
                        url: url,
                        startOffsetMillis: download.resumeMillis,
                        audioTracks: [],
                        subtitleTracks: [],
                        selectedAudioID: nil,
                        selectedSubtitleID: PlexVideoTrack.subtitlesOffID,
                        introMarker: nil,
                        creditsMarker: nil,
                        chapters: [],
                        onDismiss: onDismiss,
                        onProgress: { ms in
                            downloadService.updateResumePosition(downloadID: downloadID, millis: ms)
                        },
                        onEnded: {
                            downloadService.updateResumePosition(downloadID: downloadID, millis: download.durationMillis, completed: true)
                            onDismiss()
                        },
                        onSelectAudio: { _ in },
                        onSelectSubtitle: { _ in }
                    )
                }
            } else {
                missingFileFallback
            }
        }
        .ignoresSafeArea()
    }

    private var playableItem: PlexPlayable {
        if download.isMovie {
            return .movie(PlexMovie(
                id: download.id,
                ratingKey: download.mediaRatingKey,
                title: download.displayTitle,
                year: nil,
                summary: nil,
                contentRating: nil,
                studio: nil,
                audienceRating: nil,
                criticRating: nil,
                durationMillis: download.durationMillis > 0 ? download.durationMillis : nil,
                viewOffsetMillis: download.resumeMillis > 0 ? download.resumeMillis : nil,
                viewCount: nil,
                thumbPath: download.thumbPath,
                artPath: nil,
                partKey: nil,
                addedAt: nil,
                genres: [],
                directors: [],
                writers: [],
                cast: [],
                originallyAvailableAt: nil,
                versions: [],
                librarySectionID: nil
            ))
        }

        return .episode(PlexEpisode(
            id: download.id,
            ratingKey: download.mediaRatingKey,
            title: download.displayTitle,
            summary: nil,
            index: nil,
            parentIndex: nil,
            durationMillis: download.durationMillis > 0 ? download.durationMillis : nil,
            viewOffsetMillis: download.resumeMillis > 0 ? download.resumeMillis : nil,
            viewCount: nil,
            thumbPath: download.thumbPath,
            artPath: nil,
            grandparentTitle: nil,
            grandparentRatingKey: nil,
            grandparentThumbPath: nil,
            parentTitle: nil,
            parentRatingKey: nil,
            librarySectionID: nil,
            partKey: nil,
            addedAt: nil,
            versions: []
        ))
    }

    private var missingFileFallback: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 44))
                .foregroundStyle(.yellow)
            Text("File Missing")
                .font(.title3.bold())
                .foregroundStyle(.white)
            Text("The downloaded file is no longer on this device.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("Close") { onDismiss() }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundStyle(.black)
        }
    }

    private func shouldUseVLC(for url: URL, hasSidecars: Bool) -> Bool {
        guard vlcEnabled else { return false }
        // External sidecar subtitles only load via VLC's playback slaves; AVKit can't
        // side-load them, so force VLC whenever the download carries sidecar files.
        if hasSidecars { return true }
        let nativeContainers: Set<String> = ["mp4", "m4v", "mov"]
        let ext = url.pathExtension.lowercased()
        if ext.isEmpty { return true }
        return !nativeContainers.contains(ext)
    }
}
