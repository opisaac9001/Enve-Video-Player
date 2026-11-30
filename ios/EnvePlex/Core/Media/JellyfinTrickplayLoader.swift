import UIKit

// Jellyfin/Emby tiled trickplay: thumbnails are packed into JPEG sheets of
// tileWidth×tileHeight cells. Sheets are fetched on demand and individual
// frames cropped out and cached. Mirrors the Android JellyfinTrickplayLoader.
@MainActor
@Observable
final class JellyfinTrickplayLoader {
    private let info: PlexTrickplayInfo?
    private let session = URLSession.makeMediaSession(timeoutRequest: 20, timeoutResource: 60)

    private var sheetCache: [Int: UIImage] = [:]
    private var frameCache: [Int: UIImage] = [:]
    private var loadingSheets: Set<Int> = []

    init(info: PlexTrickplayInfo?) { self.info = info }

    var isAvailable: Bool {
        guard let info else { return false }
        return info.thumbnailCount > 0 && info.intervalMillis > 0 && info.tileWidth > 0 && info.tileHeight > 0
    }

    /// Frame covering `ms`, cropped from its sheet if fetched; kicks off the
    /// sheet download on a miss and returns nil until it lands.
    func thumbnail(atMs ms: Int) -> UIImage? {
        guard let info, isAvailable else { return nil }
        let index = min(max(0, ms) / info.intervalMillis, info.thumbnailCount - 1)
        if let cached = frameCache[index] { return cached }

        let tilesPerSheet = info.tileWidth * info.tileHeight
        let sheetIndex = index / tilesPerSheet
        guard let sheet = sheetCache[sheetIndex]?.cgImage else {
            loadSheet(sheetIndex)
            return nil
        }

        // The last sheet can be partial; derive the actual grid from how many
        // thumbnails it holds so cell size stays correct.
        let firstInSheet = sheetIndex * tilesPerSheet
        let thumbsInSheet = min(tilesPerSheet, info.thumbnailCount - firstInSheet)
        let columns = min(info.tileWidth, thumbsInSheet)
        let rows = (thumbsInSheet + info.tileWidth - 1) / info.tileWidth
        guard columns > 0, rows > 0 else { return nil }

        let tileInSheet = index - firstInSheet
        let cellWidth = sheet.width / columns
        let cellHeight = sheet.height / rows
        let x = (tileInSheet % info.tileWidth) * cellWidth
        let y = (tileInSheet / info.tileWidth) * cellHeight
        guard x + cellWidth <= sheet.width, y + cellHeight <= sheet.height,
              let cropped = sheet.cropping(to: CGRect(x: x, y: y, width: cellWidth, height: cellHeight))
        else { return nil }

        let frame = UIImage(cgImage: cropped)
        frameCache[index] = frame
        return frame
    }

    private func loadSheet(_ sheetIndex: Int) {
        guard let info, !loadingSheets.contains(sheetIndex) else { return }
        loadingSheets.insert(sheetIndex)
        let urlString = info.sheetURLPattern.replacingOccurrences(of: "{index}", with: String(sheetIndex))
        Task {
            defer { loadingSheets.remove(sheetIndex) }
            guard let url = URL(string: urlString),
                  let data = try? await session.data(from: url).0,
                  let image = UIImage(data: data) else { return }
            sheetCache[sheetIndex] = image
        }
    }
}
