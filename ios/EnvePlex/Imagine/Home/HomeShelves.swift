import SwiftUI

/// Horizontal shelf of hub items resting on a wood ledge.
struct MarqueeShelf: View {
    let title: String
    let items: [PlexHubItem]
    var wide = false
    let imageURL: (PlexHubItem) -> URL?
    let onSelect: (PlexHubItem) -> Void
    var onToggleWatched: ((PlexHubItem) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ShelfHeader(title: title)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(items) { item in
                        Button {
                            onSelect(item)
                        } label: {
                            tile(item)
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityHint("Double tap to view details")
                        .accessibilityAction(named: item.isWatched ? "Mark as Unwatched" : "Mark as Watched") {
                            onToggleWatched?(item)
                        }
                        .contextMenu {
                            Button {
                                onToggleWatched?(item)
                            } label: {
                                if item.isWatched {
                                    Label("Mark as Unwatched", systemImage: "eye.slash")
                                } else {
                                    Label("Mark as Watched", systemImage: "checkmark.circle")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 4)
            }

            ShelfLedge()
                .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private func tile(_ item: PlexHubItem) -> some View {
        if wide {
            BackdropTile(
                title: item.title,
                subtitle: item.subtitle,
                imageURL: imageURL(item),
                progress: item.progressFraction,
                isWatched: item.isWatched
            )
        } else {
            PosterTile(
                title: item.title,
                subtitle: item.subtitle,
                imageURL: imageURL(item),
                progress: item.progressFraction,
                isWatched: item.isWatched
            )
        }
    }
}

/// Flat wood shelf face with a lighter top lip; decorative only.
private struct ShelfLedge: View {
    @Environment(\.marquee) private var marquee

    var body: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(marquee.wood)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(marquee.woodLip)
                    .frame(height: 2)
            }
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(marquee.outline, lineWidth: 1)
            }
            .frame(height: Marquee.ledgeHeight)
            .shadow(color: .black.opacity(marquee.isInk ? 0.35 : 0.12), radius: 6, y: 4)
            .accessibilityHidden(true)
    }
}

struct LibraryShortcutRow: View {
    let library: PlexLibrary

    @Environment(\.marquee) private var marquee

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: library.kind.systemImage)
                .font(.marqueeUI(15, weight: .medium))
                .foregroundStyle(marquee.ember)
                .frame(width: 30, height: 30)
                .background(marquee.emberSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(library.title)
                .font(.marqueeUI(15, weight: .medium))
                .foregroundStyle(marquee.text)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background {
            MarqueeChrome(
                shape: .rounded(Marquee.radiusInner),
                fill: marquee.bgElevated,
                stroke: marquee.hairline,
                tint: marquee.bgElevated
            )
        }
    }
}
