import SwiftUI

private struct MarqueeSheetScaffold<Content: View>: View {
    let title: String
    let onDismiss: () -> Void
    @ViewBuilder var content: () -> Content

    @Environment(\.marquee) private var marquee

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.marqueeDisplay(22, weight: .semibold))
                    .foregroundStyle(marquee.text)
                Spacer()
                GlyphButton(systemImage: "xmark", size: 34, glyphSize: 13, label: "Done") { onDismiss() }
            }
            .padding(.horizontal, 24)
            .padding(.top, 22)
            .padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    content()
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
        }
        .presentationDragIndicator(.visible)
        .marqueePresentationBackground()
    }
}

private struct SheetOptionRow: View {
    let name: String
    var caption: String? = nil
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.marquee) private var marquee

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.marqueeUI(15, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(marquee.text)
                        .multilineTextAlignment(.leading)
                    if let caption {
                        Text(caption)
                            .font(.marqueeUI(12))
                            .foregroundStyle(marquee.textSecondary)
                    }
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.marqueeUI(13, weight: .semibold))
                        .foregroundStyle(marquee.ember)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
            .background {
                MarqueeChrome(
                    shape: .rounded(Marquee.radiusInner),
                    fill: isSelected ? marquee.emberSoft : marquee.bgElevated,
                    stroke: isSelected ? marquee.ember.opacity(0.5) : marquee.hairline,
                    tint: marquee.bgElevated
                )
            }
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - Audio & Subtitles (shared overlay)

struct MarqueeTrackSheet: View {
    let subtitleTracks: [PlayerTrack]
    let audioTracks: [PlayerTrack]
    let currentSubtitleID: Int
    let currentAudioID: Int
    let subtitleOffID: Int
    let subtitleOffsetMillis: Int
    let onSelectSubtitle: (Int) -> Void
    let onSelectAudio: (Int) -> Void
    let onAdjustSubtitleOffset: ((Int) -> Void)?
    let onResetSubtitleOffset: (() -> Void)?
    let onDismiss: () -> Void

    @Environment(\.marquee) private var marquee

    var body: some View {
        MarqueeSheetScaffold(title: "Audio & Subtitles", onDismiss: onDismiss) {
            if onAdjustSubtitleOffset != nil || onResetSubtitleOffset != nil {
                subtitleSyncSection
            }

            VStack(alignment: .leading, spacing: 8) {
                Overline("Subtitles")
                SheetOptionRow(name: "Off", isSelected: currentSubtitleID == subtitleOffID) {
                    onSelectSubtitle(subtitleOffID)
                    onDismiss()
                }
                ForEach(subtitleTracks) { track in
                    SheetOptionRow(name: track.name, isSelected: currentSubtitleID == track.id) {
                        onSelectSubtitle(track.id)
                        onDismiss()
                    }
                }
            }

            if !audioTracks.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Overline("Audio")
                    ForEach(audioTracks) { track in
                        SheetOptionRow(name: track.name, isSelected: currentAudioID == track.id) {
                            onSelectAudio(track.id)
                            onDismiss()
                        }
                    }
                }
            }
        }
    }

    private var subtitleSyncSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Overline("Subtitle Sync")
            VStack(spacing: 12) {
                HStack {
                    Text("Offset")
                        .font(.marqueeUI(15))
                        .foregroundStyle(marquee.text)
                    Spacer()
                    Text(formatOffset(subtitleOffsetMillis))
                        .font(.marqueeUI(15))
                        .monospacedDigit()
                        .foregroundStyle(marquee.textSecondary)
                }
                HStack(spacing: 8) {
                    syncButton("Earlier", systemImage: "backward.end") { onAdjustSubtitleOffset?(-250) }
                    syncButton("Reset", systemImage: "arrow.counterclockwise") { onResetSubtitleOffset?() }
                    syncButton("Later", systemImage: "forward.end") { onAdjustSubtitleOffset?(250) }
                }
            }
            .padding(16)
            .background {
                MarqueeChrome(
                    shape: .rounded(Marquee.radiusInner),
                    fill: marquee.bgElevated,
                    stroke: marquee.hairline,
                    tint: marquee.bgElevated,
                    interactive: false
                )
            }
        }
    }

    private func syncButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.marqueeUI(12, weight: .medium))
                Text(title)
                    .font(.marqueeUI(13, weight: .medium))
            }
            .foregroundStyle(marquee.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity)
            .background {
                MarqueeChrome(
                    shape: .capsule,
                    fill: marquee.bgSunken,
                    stroke: marquee.hairline,
                    tint: marquee.bgSunken
                )
            }
        }
        .buttonStyle(PressableStyle())
    }

    private func formatOffset(_ ms: Int) -> String {
        guard ms != 0 else { return "0.00s" }
        let sign = ms > 0 ? "+" : "-"
        return "\(sign)" + String(format: "%.2fs", Double(abs(ms)) / 1000)
    }
}

// MARK: - Chapters (shared overlay)

struct MarqueeChapterSheet: View {
    let chapters: [PlexChapter]
    let currentTimeMs: Int
    let onSelect: (PlexChapter) -> Void
    let onDismiss: () -> Void

    @Environment(\.marquee) private var marquee

    private var currentChapterID: PlexChapter.ID? {
        chapters.last(where: { currentTimeMs >= $0.startMillis })?.id
    }

    var body: some View {
        MarqueeSheetScaffold(title: "Chapters", onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(chapters) { chapter in
                    chapterRow(chapter, isCurrent: chapter.id == currentChapterID)
                }
            }
        }
    }

    private func chapterRow(_ chapter: PlexChapter, isCurrent: Bool) -> some View {
        Button {
            onSelect(chapter)
        } label: {
            HStack(spacing: 12) {
                Text(MarqueeFormat.clockMs(chapter.startMillis))
                    .font(.marqueeUI(12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(marquee.textSecondary)
                    .frame(width: 60, alignment: .leading)
                Text(chapter.title)
                    .font(.marqueeUI(15, weight: isCurrent ? .semibold : .regular))
                    .foregroundStyle(marquee.text)
                    .multilineTextAlignment(.leading)
                Spacer()
                if isCurrent {
                    Image(systemName: "play.fill")
                        .font(.marqueeUI(13, weight: .semibold))
                        .foregroundStyle(marquee.ember)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
            .background {
                MarqueeChrome(
                    shape: .rounded(Marquee.radiusInner),
                    fill: isCurrent ? marquee.emberSoft : marquee.bgElevated,
                    stroke: isCurrent ? marquee.ember.opacity(0.5) : marquee.hairline,
                    tint: marquee.bgElevated
                )
            }
        }
        .buttonStyle(PressableStyle())
    }
}
