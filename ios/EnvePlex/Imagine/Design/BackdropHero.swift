import SwiftUI

struct BackdropHero<Accessory: View>: View {
    let title: String
    var overline: String?
    var meta: [String] = []
    var imageURL: URL?
    var height: CGFloat = 400
    @ViewBuilder var accessory: () -> Accessory

    @Environment(\.marquee) private var marquee

    init(
        title: String,
        overline: String? = nil,
        meta: [String] = [],
        imageURL: URL? = nil,
        height: CGFloat = 400,
        @ViewBuilder accessory: @escaping () -> Accessory = { EmptyView() }
    ) {
        self.title = title
        self.overline = overline
        self.meta = meta
        self.imageURL = imageURL
        self.height = height
        self.accessory = accessory
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            // Image mounted as an overlay so its fill overflow can't drive the
            // ZStack's width (a fill image reports its covering width, which
            // pushed the whole hero past the proposed width).
            Color.clear
                .frame(height: height)
                .frame(maxWidth: .infinity)
                .overlay {
                    RemoteImage(url: imageURL) {
                        ZStack {
                            marquee.bgElevated
                            Image(systemName: "film")
                                .font(.system(size: 40))
                                .foregroundStyle(marquee.textTertiary)
                        }
                    }
                }
                .clipped()

            // Paper needs a stronger, earlier scrim — light-on-light text
            // washes out against bright backdrops.
            LinearGradient(
                stops: marquee.isInk
                    ? [
                        .init(color: .clear, location: 0),
                        .init(color: marquee.bg.opacity(0.55), location: 0.62),
                        .init(color: marquee.bg, location: 1)
                    ]
                    : [
                        .init(color: .clear, location: 0),
                        .init(color: marquee.bg.opacity(0.45), location: 0.42),
                        .init(color: marquee.bg.opacity(0.85), location: 0.72),
                        .init(color: marquee.bg, location: 1)
                    ],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 10) {
                if let overline {
                    Overline(overline)
                }
                Text(title)
                    .font(.marqueeDisplay(30))
                    .foregroundStyle(marquee.text)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                if !meta.isEmpty {
                    MetaStrip(items: meta)
                }
                accessory()
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .frame(height: height)
    }
}

/// Inline overline-styled metadata row: `2024 · TV-MA · 2h 16m · 4K`.
struct MetaStrip: View {
    let items: [String]

    @Environment(\.marquee) private var marquee

    var body: some View {
        HStack(spacing: 7) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 {
                    Circle()
                        .fill(marquee.textTertiary)
                        .frame(width: 2.5, height: 2.5)
                }
                Text(item)
                    .font(.marqueeUI(12, weight: .medium))
                    .foregroundStyle(marquee.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}
