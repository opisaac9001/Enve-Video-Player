import SwiftUI

// AsyncImage rejects self-signed LAN certificates; use the media session for artwork.
@MainActor
final class RemoteImageCache {
    static let shared = RemoteImageCache()

    private let cache = NSCache<NSURL, UIImage>()
    private let session = URLSession.makeMediaSession(timeoutRequest: 30, timeoutResource: 60)

    private init() {
        cache.countLimit = 250
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    func cached(_ url: URL) -> UIImage? { cache.object(forKey: url as NSURL) }

    func load(_ url: URL) async -> UIImage? {
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let image = UIImage(data: data)
        else { return nil }
        cache.setObject(
            image,
            forKey: url as NSURL,
            cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        )
        return image
    }
}

struct RemoteImage<Placeholder: View>: View {
    let url: URL?
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else if failed || url == nil {
                placeholder()
            } else {
                Color(.secondarySystemBackground)
            }
        }
        .task(id: url) {
            image = nil
            failed = false
            guard let url else { failed = true; return }
            if let hit = RemoteImageCache.shared.cached(url) { image = hit; return }
            if let loaded = await RemoteImageCache.shared.load(url) { image = loaded }
            else { failed = true }
        }
    }
}
