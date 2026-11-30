import SwiftUI

enum MarqueeAdaptive {
    static let tabletBreakpoint: CGFloat = 700
    static let readableWidth: CGFloat = 1040

    static func isWide(_ width: CGFloat) -> Bool {
        width >= tabletBreakpoint
    }

    static func horizontalPadding(for width: CGFloat) -> CGFloat {
        isWide(width) ? 32 : 24
    }

    /// Poster grid columns: 3 across on phones, density-scaled on wide layouts.
    static func posterColumns(width: CGFloat, compactFallback: Int = 3, maximum: Int = 6) -> [GridItem] {
        if !isWide(width) {
            return Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: compactFallback)
        }
        let available = max(width - horizontalPadding(for: width) * 2, 320)
        let count = max(compactFallback, min(maximum, Int((available / 150).rounded(.down))))
        return Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: count)
    }

    static func gridSpacing(for width: CGFloat) -> CGFloat {
        isWide(width) ? 16 : 12
    }

    /// Tile width that fills a `posterColumns` grid edge-to-edge inside the
    /// standard horizontal padding.
    static func posterTileWidth(for width: CGFloat, columnCount: Int) -> CGFloat {
        let spacing = gridSpacing(for: width)
        let available = width - horizontalPadding(for: width) * 2 - spacing * CGFloat(columnCount - 1)
        return max(80, available / CGFloat(columnCount))
    }

    /// Container width capped to the readable column, for grid math that
    /// pairs with `marqueeReadable()`.
    static func readableWidth(for width: CGFloat) -> CGFloat {
        min(width, readableWidth)
    }
}

extension View {
    /// Centers content in a readable column on wide layouts. No-op on phones,
    /// where the proposed width never reaches the cap.
    func marqueeReadable() -> some View {
        frame(maxWidth: MarqueeAdaptive.readableWidth)
            .frame(maxWidth: .infinity)
    }
}
