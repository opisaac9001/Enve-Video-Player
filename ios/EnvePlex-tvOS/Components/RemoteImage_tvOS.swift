import SwiftUI

// Use the media session so artwork from self-signed LAN servers can load.
@MainActor
final class RemoteImageCache_tvOS {
    static let shared = RemoteImageCache_tvOS()

    private let cache = NSCache<NSURL, UIImage>()
    private let session = URLSession.makeMediaSession(timeoutRequest: 30, timeoutResource: 60)
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]

    private init() {
        cache.countLimit = 400
        cache.totalCostLimit = 128 * 1024 * 1024
    }

    func cached(_ url: URL) -> UIImage? { cache.object(forKey: url as NSURL) }

    func load(_ url: URL) async -> UIImage? {
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        if let task = inFlight[url] { return await task.value }
        let task = Task { [session] () -> UIImage? in
            guard let (data, response) = try? await session.data(from: url),
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode)
            else { return nil }
            return UIImage(data: data)
        }
        inFlight[url] = task
        defer { inFlight[url] = nil }
        guard let image = await task.value else { return nil }
        cache.setObject(
            image,
            forKey: url as NSURL,
            cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        )
        return image
    }

    func prefetch(_ urls: [URL]) async {
        var seen = Set<URL>()
        let urls = urls.filter { seen.insert($0).inserted && cached($0) == nil }
        await withTaskGroup(of: Void.self) { group in
            var remaining = urls.makeIterator()
            for _ in 0..<4 {
                if let url = remaining.next() {
                    group.addTask { _ = await self.load(url) }
                }
            }
            while await group.next() != nil {
                guard !Task.isCancelled else { group.cancelAll(); return }
                if let url = remaining.next() {
                    group.addTask { _ = await self.load(url) }
                }
            }
        }
    }
}

struct RemoteImage_tvOS<Placeholder: View>: View {
    let url: URL?
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var image: UIImage?
    @State private var failed = false
    @Environment(\.hearth) private var hearth

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else if failed || url == nil {
                placeholder()
            } else {
                hearth.bgSunken
            }
        }
        .task(id: url) {
            guard let url else { image = nil; failed = true; return }
            if let hit = RemoteImageCache_tvOS.shared.cached(url) { image = hit; return }
            image = nil
            failed = false
            let loaded = await RemoteImageCache_tvOS.shared.load(url)
            guard !Task.isCancelled else { return }
            image = loaded
            failed = loaded == nil
        }
    }
}
