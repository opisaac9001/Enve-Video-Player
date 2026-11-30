import SwiftUI

struct TVProgressBar_tvOS: View {
    let fraction: Double
    var height: CGFloat = 6
    @Environment(\.hearth) private var hearth

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(hearth.outline.opacity(0.7))
                Rectangle().fill(hearth.ember).frame(width: geo.size.width * fraction)
            }
        }
        .frame(height: height)
    }
}

struct DetailRoute_tvOS: Identifiable, Hashable {
    let item: PlexHubItem
    let provider: MediaProvider
    var preferredSeasonRatingKey: String? = nil
    var id: String { "\(provider.connectionId)#\(item.id)#\(preferredSeasonRatingKey ?? "")" }

    static func == (lhs: DetailRoute_tvOS, rhs: DetailRoute_tvOS) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct PosterCard_tvOS: View {
    let title: String
    let subtitle: String?
    let imageURL: URL?
    var progress: Double? = nil
    var watched: Bool = false
    var onPlay: (() -> Void)? = nil
    var onToggleWatched: (() -> Void)? = nil
    let action: () -> Void

    @Environment(\.hearth) private var hearth
    private let width: CGFloat = 280
    private let height: CGFloat = 420

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .bottom) {
                    RemoteImage_tvOS(url: imageURL) {
                        ZStack {
                            hearth.bgElevated
                            Image(systemName: "film")
                                .font(.system(size: 48))
                                .foregroundStyle(hearth.textTertiary)
                        }
                    }
                    .frame(width: width, height: height)
                    .clipped()

                    if let progress, progress > 0.01, progress < 0.99 {
                        TVProgressBar_tvOS(fraction: progress)
                    }

                    if watched {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(hearth.readableOnEmber, hearth.ember)
                            .padding(8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    }
                }
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .dvdCase(cornerRadius: 12)
                .posterFocusRim(cornerRadius: 12)
                .shadow(color: .black.opacity(0.45), radius: 14, y: 10)

                Text(title)
                    .font(.tvCardTitle)
                    .foregroundStyle(hearth.text)
                    .lineLimit(1)
                    .frame(width: width, alignment: .leading)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.hearthUI(16))
                        .foregroundStyle(hearth.textSecondary)
                        .lineLimit(1)
                        .frame(width: width, alignment: .leading)
                }
            }
            .frame(width: width, height: height + 58, alignment: .topLeading)
        }
        .buttonStyle(.posterFocus)
        .contextMenu {
            if let onPlay {
                Button(action: onPlay) {
                    Label(progress ?? 0 > 0.01 ? "Resume" : "Play", systemImage: "play.fill")
                }
            }
            if let onToggleWatched {
                Button(action: onToggleWatched) {
                    Label(
                        watched ? "Mark Unwatched" : "Mark Watched",
                        systemImage: watched ? "eye.slash" : "eye"
                    )
                }
            }
        }
    }
}

struct MediaRow_tvOS<Item: Identifiable, Card: View>: View {
    let title: String
    let items: [Item]
    @ViewBuilder let card: (Item) -> Card

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ShelfHeader_tvOS(title: title)
                .padding(.leading, 50)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 30) {
                    ForEach(items) { card($0) }
                }
                .padding(.horizontal, 50)
                .padding(.vertical, 24)
            }
            .background(alignment: .bottom) {
                ShelfLedge_tvOS()
                    .padding(.horizontal, 30)
                    .padding(.bottom, 4)
            }
        }
        .focusSection()
    }
}
