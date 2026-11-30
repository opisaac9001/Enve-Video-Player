import WidgetKit
import SwiftUI
import ImageIO

struct ContinueWatchingEntry: TimelineEntry {
    let date: Date
    let items: [WidgetItem]

    struct WidgetItem: Identifiable {
        let id: String
        let ratingKey: String
        let title: String
        let subtitle: String
        let progress: Double
        let image: UIImage?
    }
}

private struct ContinueWatchingProvider: TimelineProvider {
    func placeholder(in context: Context) -> ContinueWatchingEntry {
        ContinueWatchingEntry(
            date: Date(),
            items: [
                .init(
                    id: "preview",
                    ratingKey: "preview",
                    title: "Continue Watching",
                    subtitle: "42 min remaining",
                    progress: 0.36,
                    image: nil
                )
            ]
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (ContinueWatchingEntry) -> Void) {
        completion(entry(for: context.family))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ContinueWatchingEntry>) -> Void) {
        let refresh = Date().addingTimeInterval(15 * 60)
        completion(Timeline(entries: [entry(for: context.family)], policy: .after(refresh)))
    }

    private func entry(for family: WidgetFamily) -> ContinueWatchingEntry {
        let limit = family == .systemSmall ? 1 : 4
        let items = SharedContinueWatchingStore.load().prefix(limit).map { stored in
            let image = stored.imageFile
                .flatMap { SharedContinueWatchingStore.imageURL(for: $0) }
                .flatMap(loadArtwork)
            return ContinueWatchingEntry.WidgetItem(
                id: stored.id,
                ratingKey: stored.ratingKey,
                title: stored.title,
                subtitle: stored.subtitle,
                progress: stored.progress,
                image: image
            )
        }
        return ContinueWatchingEntry(date: Date(), items: items)
    }

    private func loadArtwork(at url: URL) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(
                source,
                0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 600
                ] as CFDictionary
              ) else { return nil }
        return UIImage(cgImage: image)
    }
}

struct ContinueWatchingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedContinueWatchingStore.widgetKind, provider: ContinueWatchingProvider()) { entry in
            ContinueWatchingWidgetView(entry: entry)
        }
        .configurationDisplayName("Continue Watching")
        .description("Pick up where you left off.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct ContinueWatchingWidgetView: View {
    let entry: ContinueWatchingEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme

    private var palette: WidgetPalette { WidgetPalette.resolve(scheme) }

    var body: some View {
        if entry.items.isEmpty {
            empty
        } else if family == .systemSmall {
            small(entry.items[0])
        } else {
            medium
        }
    }

    private func deepLink(_ ratingKey: String) -> URL {
        URL(string: "enveplex://resume/\(ratingKey)")!
    }

    private func art(_ item: ContinueWatchingEntry.WidgetItem) -> some View {
        Group {
            if let image = item.image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    palette.bgElevated
                    Image(systemName: "film")
                        .font(.system(size: 20))
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
    }

    // Small: single backdrop-led card.
    private func small(_ item: ContinueWatchingEntry.WidgetItem) -> some View {
        Link(destination: deepLink(item.ratingKey)) {
            VStack(alignment: .leading, spacing: 4) {
                Spacer(minLength: 0)
                Text(item.title)
                    .font(.widgetSerif(15))
                    .foregroundStyle(item.image == nil ? palette.text : .white)
                    .lineLimit(2)
                Text(item.subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(item.image == nil ? palette.textSecondary : .white.opacity(0.78))
                    .lineLimit(1)
                WidgetFilmstrip(
                    progress: item.progress,
                    tint: palette.ember,
                    trackFill: item.image == nil ? palette.trackFill : .white.opacity(0.3)
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .containerBackground(for: .widget) {
            if let image = item.image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .overlay {
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.78)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
            } else {
                palette.bg
            }
        }
    }

    // Medium: lead card plus a couple of quick-resume rows.
    private var medium: some View {
        HStack(spacing: 12) {
            mediumLead(entry.items[0])
                .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: 10) {
                Text("Continue Watching")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.4)
                    .foregroundStyle(palette.textSecondary)

                ForEach(entry.items.dropFirst().prefix(3)) { item in
                    Link(destination: deepLink(item.ratingKey)) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.text)
                                .lineLimit(1)
                            WidgetFilmstrip(progress: item.progress, tint: palette.ember, trackFill: palette.trackFill, height: 2.5)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .containerBackground(palette.bg, for: .widget)
    }

    private func mediumLead(_ item: ContinueWatchingEntry.WidgetItem) -> some View {
        Link(destination: deepLink(item.ratingKey)) {
            VStack(alignment: .leading, spacing: 7) {
                art(item)
                    .aspectRatio(16.0 / 9.0, contentMode: .fill)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(palette.hairline, lineWidth: 1)
                    }
                Text(item.title)
                    .font(.widgetSerif(15))
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
                WidgetFilmstrip(progress: item.progress, tint: palette.ember, trackFill: palette.trackFill)
                Text(item.subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "film.stack")
                .font(.system(size: 22))
                .foregroundStyle(palette.ember)
            Text("Nothing showing")
                .font(.widgetSerif(15))
                .foregroundStyle(palette.text)
            if family != .systemSmall {
                Text("Play something to see it here.")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(palette.bg, for: .widget)
    }
}
