import SwiftUI

/// Downloads — offline library. Same contracts as the old DownloadsView:
/// PlexDownloadService list, per-status controls, swipe-to-delete,
/// missing-file alert, OfflinePlayerView full screen for completed rows.
struct DownloadsScreen: View {
    @ObservedObject private var downloadService = PlexDownloadService.shared
    @State private var playingItem: PlexDownload?
    @State private var missingFileAlert: PlexDownload?

    @Environment(\.marquee) private var marquee
    @Environment(\.bottomBarInset) private var bottomBarInset

    var body: some View {
        ZStack {
            marquee.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                if downloadService.downloads.isEmpty {
                    emptyState
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    downloadList
                }
            }
            .marqueeReadable()
        }
        .curtainCover(item: $playingItem) { item in
            OfflinePlayerView(download: item, onDismiss: { Task { @MainActor in playingItem = nil } })
        }
        .alert(item: $missingFileAlert) { dl in
            Alert(
                title: Text("File Missing"),
                message: Text("The downloaded file for \"\(dl.displayTitle)\" can't be found. It may have been removed by iOS when storage ran low. Re-download to watch offline."),
                primaryButton: .destructive(Text("Remove")) {
                    downloadService.delete(downloadID: dl.id)
                },
                secondaryButton: .cancel(Text("Cancel"))
            )
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("Downloads")
                .font(.marqueeScreenTitle)
                .foregroundStyle(marquee.text)
            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private func playDownload(_ dl: PlexDownload) {
        if dl.localURL != nil {
            playingItem = dl
        } else {
            missingFileAlert = dl
        }
    }

    // A List (not ScrollView) so swipe-to-delete keeps working; chrome hidden.
    private var downloadList: some View {
        List {
            ForEach(downloadService.downloads) { download in
                Group {
                    if download.status == .completed {
                        Button {
                            playDownload(download)
                        } label: {
                            downloadRow(download)
                        }
                        .buttonStyle(PressableStyle())
                    } else {
                        downloadRow(download)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 6, leading: 24, bottom: 6, trailing: 24))
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        downloadService.delete(downloadID: download.id)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, bottomBarInset + 16, for: .scrollContent)
    }

    private func downloadRow(_ dl: PlexDownload) -> some View {
        HStack(spacing: 12) {
            MarqueeArtwork(
                imageURL: thumbnailURL(for: dl),
                placeholderGlyph: dl.isMovie ? "film" : "tv"
            )
            .frame(width: 96, height: 54)

            VStack(alignment: .leading, spacing: 3) {
                Text(dl.displayTitle)
                    .font(.marqueeUI(15, weight: .semibold))
                    .foregroundStyle(marquee.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let sourceName = sourceName(for: dl) {
                    Text(sourceName)
                        .font(.marqueeUI(12))
                        .foregroundStyle(marquee.textTertiary)
                        .lineLimit(1)
                }

                statusLine(dl)
            }

            Spacer(minLength: 0)

            trailingControl(dl)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func statusLine(_ dl: PlexDownload) -> some View {
        switch dl.status {
        case .downloading:
            VStack(alignment: .leading, spacing: 3) {
                Filmstrip(progress: dl.progress, tint: marquee.ember)
                Text(dl.statusMessage ?? "\(Int(dl.progress * 100))%")
                    .font(.marqueeUI(12))
                    .foregroundStyle(marquee.textSecondary)
            }
        case .completed:
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(marquee.ember)
                Text("Ready to watch")
                    .foregroundStyle(marquee.textSecondary)
            }
            .font(.marqueeUI(12))
        case .pending:
            Text(dl.statusMessage ?? "Queued…")
                .font(.marqueeUI(12))
                .foregroundStyle(marquee.textSecondary)
        case .failed:
            HStack(spacing: 4) {
                Image(systemName: "exclamationmark.circle")
                Text(dl.statusMessage ?? "Download failed")
            }
            .font(.marqueeUI(12))
            .foregroundStyle(marquee.statusError)
        }
    }

    @ViewBuilder
    private func trailingControl(_ dl: PlexDownload) -> some View {
        switch dl.status {
        case .completed:
            Image(systemName: "play.circle.fill")
                .font(.marqueeUI(24))
                .foregroundStyle(marquee.ember)
        case .downloading, .pending:
            Button {
                downloadService.cancel(downloadID: dl.id)
            } label: {
                DownloadButtonIcon(download: dl, accent: marquee.ember)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Cancel Download")
        case .failed:
            Button {
                downloadService.retry(downloadID: dl.id)
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.marqueeUI(18, weight: .semibold))
                    .foregroundStyle(marquee.ember)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Retry Download")
        }
    }

    private func thumbnailURL(for download: PlexDownload) -> URL? {
        guard let path = download.thumbPath else { return nil }
        if let id = UUID(uuidString: download.sourceKey),
           let connection = ConnectionStore.shared.mediaSourceConnections.first(where: { $0.id == id }),
           let provider = ProviderRegistry.shared.mediaProvider(for: connection) {
            return provider.imageURL(path: path, width: 240, height: 140)
        }

        if download.sourceKey == "legacy",
           let connection = PlexVideoService.shared.currentConnection() {
            return PlexVideoService.shared.transcodedImageURL(connection: connection, path: path, width: 240, height: 140)
        }

        return nil
    }

    private func sourceName(for download: PlexDownload) -> String? {
        if let id = UUID(uuidString: download.sourceKey),
           let connection = ConnectionStore.shared.mediaSourceConnections.first(where: { $0.id == id }) {
            return connection.name
        }
        return download.sourceKey == "legacy" ? "Plex" : nil
    }

    private var emptyState: some View {
        MarqueeEmpty(
            glyph: "arrow.down.circle",
            title: "No Downloads",
            line: "Downloaded content will appear here for offline playback."
        )
    }
}
