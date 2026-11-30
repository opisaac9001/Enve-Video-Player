import UIKit

// Loads and decodes a Plex/Roku BIF trickplay file (a header + an index of
// timestamped JPEG thumbnails) so the scrubber can preview frames. The BIF is
// fetched once, parsed, and individual frames are decoded on demand and cached.
@MainActor
@Observable
final class BIFThumbnailLoader {
    private let url: URL?
    private let session = URLSession.makeMediaSession(timeoutRequest: 20, timeoutResource: 60)

    private var data: Data?
    private var frames: [(ms: Int, start: Int, end: Int)] = []
    private var cache: [Int: UIImage] = [:]
    private var loaded = false
    private var loading = false

    init(url: URL?) { self.url = url }

    var isAvailable: Bool { url != nil }

    func loadIfNeeded() {
        guard let url, !loaded, !loading else { return }
        loading = true
        Task {
            let fetched = try? await session.data(from: url)
            if let d = fetched?.0 { parse(d) }
            loading = false
            loaded = true
        }
    }

    /// Nearest thumbnail at or before `ms`, decoded lazily and cached.
    func thumbnail(atMs ms: Int) -> UIImage? {
        guard let data, !frames.isEmpty else { return nil }
        // Largest frame whose timestamp <= ms.
        var lo = 0, hi = frames.count - 1, found = 0
        while lo <= hi {
            let mid = (lo + hi) / 2
            if frames[mid].ms <= ms { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        if let cached = cache[found] { return cached }
        let f = frames[found]
        guard f.start < f.end, f.end <= data.count else { return nil }
        let img = UIImage(data: data.subdata(in: f.start..<f.end))
        if let img { cache[found] = img }
        return img
    }

    private func parse(_ d: Data) {
        let magic: [UInt8] = [0x89, 0x42, 0x49, 0x46, 0x0d, 0x0a, 0x1a, 0x0a]
        guard d.count > 64, Array(d.prefix(8)) == magic else { return }
        func u32(_ off: Int) -> Int {
            Int(d[off]) | Int(d[off + 1]) << 8 | Int(d[off + 2]) << 16 | Int(d[off + 3]) << 24
        }
        let count = u32(12)
        let multiplier = max(u32(16), 1)   // ms per timestamp unit (0 ⇒ default 1000 handled by caller)
        let mult = multiplier == 0 ? 1000 : multiplier
        // count+1 index entries (timestamp, offset); the last is a sentinel marking EOF.
        var raw: [(ts: Int, off: Int)] = []
        var p = 64
        for _ in 0...count {
            guard p + 8 <= d.count else { break }
            raw.append((u32(p), u32(p + 4)))
            p += 8
        }
        guard raw.count >= 2 else { return }
        var result: [(ms: Int, start: Int, end: Int)] = []
        for i in 0..<(raw.count - 1) {
            let start = raw[i].off, end = raw[i + 1].off
            if start < end, end <= d.count { result.append((raw[i].ts * mult, start, end)) }
        }
        frames = result
        data = d
    }
}
