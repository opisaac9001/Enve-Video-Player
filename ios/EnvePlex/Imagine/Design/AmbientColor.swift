import SwiftUI
import UIKit

/// Per-item ambient tint — the color a paused TV throws on the wall. Extracted
/// from artwork (backdrop preferred over poster) and cached by item id. Drives
/// the ScreenGlow, detail header wash, and the now-showing pill ring.
@MainActor
final class AmbientColorStore {
    static let shared = AmbientColorStore()
    private init() {}

    private var cache: [String: Color] = [:]

    func color(for id: String) -> Color {
        cache[id] ?? Marquee.accent
    }

    /// Resolves (and caches) the tint; cheap after first call per item.
    func resolve(id: String, artworkURL: URL?) async -> Color {
        if let cached = cache[id] { return cached }
        guard let url = artworkURL else { return Marquee.accent }
        var image = RemoteImageCache.shared.cached(url)
        if image == nil {
            image = await RemoteImageCache.shared.load(url)
        }
        guard let image, let extracted = Self.dominantColor(of: image) else { return Marquee.accent }
        let color = Self.warmed(extracted)
        cache[id] = color
        return color
    }

    /// Dominant color over a tiny downsample — fast and stable.
    private nonisolated static func dominantColor(of image: UIImage) -> UIColor? {
        guard let cgImage = image.cgImage else { return nil }
        let size = 8
        guard let context = CGContext(
            data: nil, width: size, height: size,
            bitsPerComponent: 8, bytesPerRow: size * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .low
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))
        guard let data = context.data else { return nil }
        let ptr = data.bindMemory(to: UInt8.self, capacity: size * size * 4)

        var best: (score: Double, r: Double, g: Double, b: Double) = (-1, 0, 0, 0)
        var avg: (r: Double, g: Double, b: Double) = (0, 0, 0)
        for i in 0..<(size * size) {
            let r = Double(ptr[i * 4]) / 255
            let g = Double(ptr[i * 4 + 1]) / 255
            let b = Double(ptr[i * 4 + 2]) / 255
            avg.r += r; avg.g += g; avg.b += b
            let mx = max(r, g, b), mn = min(r, g, b)
            let saturation = mx == 0 ? 0 : (mx - mn) / mx
            // Prefer saturated mid-brightness pixels — the artwork's "color", not its black bars.
            let score = saturation * (1 - abs(mx - 0.55))
            if score > best.score { best = (score, r, g, b) }
        }
        let n = Double(size * size)
        if best.score < 0.08 {
            return UIColor(red: avg.r / n, green: avg.g / n, blue: avg.b / n, alpha: 1)
        }
        return UIColor(red: best.r, green: best.g, blue: best.b, alpha: 1)
    }

    /// Lift very dark tints so the glow reads on ink; cap glare on paper.
    private nonisolated static func warmed(_ color: UIColor) -> Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let brightness = min(max(b, 0.45), 0.9)
        let saturation = min(max(s, 0.25), 0.85)
        return Color(uiColor: UIColor(hue: h, saturation: saturation, brightness: brightness, alpha: 1))
    }
}
