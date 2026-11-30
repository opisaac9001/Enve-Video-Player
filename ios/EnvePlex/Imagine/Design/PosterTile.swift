import SwiftUI

/// One VoiceOver-friendly announcement for a tile: title, optional subtitle, and
/// the watched / progress state that is otherwise only shown visually.
func marqueeTileLabel(title: String, subtitle: String?, progress: Double?, isWatched: Bool) -> String {
    var parts = [title]
    if let subtitle, !subtitle.isEmpty { parts.append(subtitle) }
    if isWatched {
        parts.append("watched")
    } else if let progress, progress > 0.001 {
        parts.append("\(Int((progress * 100).rounded())) percent watched")
    }
    return parts.joined(separator: ", ")
}

/// 2:3 poster tile, framed as a DVD case.
struct PosterTile: View {
    let title: String
    var subtitle: String?
    var imageURL: URL?
    var progress: Double?
    var isWatched = false
    var showsUnwatchedDot = false
    var width: CGFloat = 120
    var shadowed = true

    @Environment(\.marquee) private var marquee

    private var height: CGFloat { width * 1.5 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            MarqueeArtwork(
                imageURL: imageURL,
                placeholderGlyph: "opticaldisc",
                progress: progress,
                isWatched: isWatched,
                showsUnwatchedDot: showsUnwatchedDot,
                shadowed: shadowed
            )
            .frame(width: width, height: height)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.marqueeUI(13, weight: .medium))
                    .foregroundStyle(marquee.text)
                    .lineLimit(2)
                if let subtitle {
                    Text(subtitle)
                        .font(.marqueeUI(11))
                        .foregroundStyle(marquee.textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 2)
        }
        .frame(width: width)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(marqueeTileLabel(title: title, subtitle: subtitle, progress: progress, isWatched: isWatched))
    }
}

/// 16:9 backdrop tile for continue-watching shelves and episode art.
struct BackdropTile: View {
    let title: String
    var subtitle: String?
    var imageURL: URL?
    var progress: Double?
    var isWatched = false
    var showsUnwatchedDot = false
    var width: CGFloat = 220
    var shadowed = true

    @Environment(\.marquee) private var marquee

    private var height: CGFloat { width * 9 / 16 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            MarqueeArtwork(
                imageURL: imageURL,
                placeholderGlyph: "play.rectangle",
                progress: progress,
                isWatched: isWatched,
                showsUnwatchedDot: showsUnwatchedDot,
                shadowed: shadowed
            )
            .frame(width: width, height: height)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.marqueeUI(13, weight: .medium))
                    .foregroundStyle(marquee.text)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.marqueeUI(11))
                        .foregroundStyle(marquee.textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 2)
        }
        .frame(width: width)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(marqueeTileLabel(title: title, subtitle: subtitle, progress: progress, isWatched: isWatched))
    }
}

struct MarqueeArtwork: View {
    var imageURL: URL?
    var placeholderGlyph: String
    var progress: Double?
    var isWatched = false
    var showsUnwatchedDot = false
    var shadowed = true

    @Environment(\.marquee) private var marquee

    var body: some View {
        GeometryReader { proxy in
            RemoteImage(url: imageURL) {
                ZStack {
                    marquee.bgElevated
                    Image(systemName: placeholderGlyph)
                        .font(.system(size: 24))
                        .foregroundStyle(marquee.textTertiary)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .overlay {
                if isWatched {
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.55)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isWatched {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white, .black.opacity(0.4))
                        .padding(6)
                }
            }
            .overlay(alignment: .topTrailing) {
                if showsUnwatchedDot && !isWatched {
                    Circle()
                        .fill(marquee.ember)
                        .frame(width: 9, height: 9)
                        .padding(7)
                }
            }
            .overlay(alignment: .bottom) {
                if let progress, progress > 0.001 {
                    Filmstrip(progress: progress, tint: marquee.ember)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 6)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Marquee.radiusPoster, style: .continuous))
            .background {
                if proxy.size.height > proxy.size.width {
                    RoundedRectangle(cornerRadius: Marquee.radiusPoster + 2, style: .continuous)
                        .fill(marquee.caseShell)
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(marquee.cream.opacity(0.25))
                                .frame(width: 1)
                                .padding(.vertical, 10)
                                .padding(.leading, 2)
                        }
                        .padding(EdgeInsets(top: -2, leading: -5, bottom: -2, trailing: -2))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: Marquee.radiusPoster, style: .continuous)
                    .strokeBorder(marquee.outline, lineWidth: Marquee.outlineWidth)
            }
            .shadow(
                color: shadowed ? .black.opacity(marquee.isInk ? 0.45 : 0.18) : .clear,
                radius: shadowed ? 14 : 0, y: shadowed ? 8 : 0
            )
        }
    }
}
