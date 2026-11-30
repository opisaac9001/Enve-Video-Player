import Foundation
import UIKit
import WidgetKit

// Cache artwork in the App Group because widgets cannot fetch it while rendering.
@MainActor
enum ContinueWatchingWidgetWriter {
    private static let maxItems = 6

    static func publish(from home: HomeViewModel) {
        SharedContinueWatchingStore.saveAccentHex(ThemeManager.shared.currentThemeHex)

        let deck = Array(home.onDeck.prefix(maxItems))
        let entries: [(item: ContinueWatchingItem, art: URL?)] = deck.map { hub in
            let file = "cw-\(hub.ratingKey).jpg"
            let art = home.imageURL(forItemID: hub.id, path: hub.wideArtKey, width: 600, height: 338)
            let item = ContinueWatchingItem(
                id: hub.id,
                ratingKey: hub.ratingKey,
                title: hub.title,
                subtitle: caption(for: hub),
                progress: hub.progressFraction ?? 0,
                imageFile: art == nil ? nil : file
            )
            return (item, art)
        }

        SharedContinueWatchingStore.save(entries.map(\.item))
        WidgetCenter.shared.reloadTimelines(ofKind: SharedContinueWatchingStore.widgetKind)

        pruneOrphans(keeping: Set(entries.compactMap { $0.item.imageFile }))
        fetchArtwork(entries)
    }

    private static func caption(for item: PlexHubItem) -> String {
        switch item {
        case .movie(let m):
            if let off = m.viewOffsetMillis, let dur = m.durationMillis, dur > off {
                return MarqueeFormat.remaining(Double(dur - off) / 1000)
            }
        case .episode(let e):
            if let off = e.viewOffsetMillis, let dur = e.durationMillis, dur > off {
                return MarqueeFormat.remaining(Double(dur - off) / 1000)
            }
        case .show, .album:
            break
        }
        return item.subtitle ?? "Continue watching"
    }

    private static func fetchArtwork(_ entries: [(item: ContinueWatchingItem, art: URL?)]) {
        guard let container = SharedContinueWatchingStore.containerURL else { return }
        for entry in entries {
            guard let file = entry.item.imageFile, let url = entry.art else { continue }
            let dest = container.appendingPathComponent(file)
            Task.detached(priority: .utility) {
                guard let data = try? await URLSession.makeMediaSession().data(from: url).0,
                      let image = UIImage(data: data) else { return }
                let resized = downsample(image, maxWidth: 600)
                try? resized.jpegData(compressionQuality: 0.8)?.write(to: dest)
                await MainActor.run {
                    WidgetCenter.shared.reloadTimelines(ofKind: SharedContinueWatchingStore.widgetKind)
                }
            }
        }
    }

    private static func pruneOrphans(keeping live: Set<String>) {
        guard let container = SharedContinueWatchingStore.containerURL,
              let files = try? FileManager.default.contentsOfDirectory(atPath: container.path) else { return }
        for file in files where file.hasPrefix("cw-") && !live.contains(file) {
            try? FileManager.default.removeItem(at: container.appendingPathComponent(file))
        }
    }

    private nonisolated static func downsample(_ image: UIImage, maxWidth: CGFloat) -> UIImage {
        let pixelWidth = CGFloat(image.cgImage?.width ?? Int(image.size.width * image.scale))
        guard pixelWidth > maxWidth || image.scale != 1 else { return image }

        let aspectRatio = image.size.height / image.size.width
        let size = CGSize(width: min(pixelWidth, maxWidth), height: min(pixelWidth, maxWidth) * aspectRatio)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
