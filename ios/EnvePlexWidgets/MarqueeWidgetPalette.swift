import SwiftUI

// The widget extension can't consume the app's `@Environment(\.marquee)`
// injection, so the Marquee palette is re-declared here. The hexes are kept
// identical to EnvePlex/Imagine/Design/Marquee.swift — change both together.
extension Color {
    init(hexValue: Int) {
        self.init(
            red: Double((hexValue >> 16) & 0xFF) / 255,
            green: Double((hexValue >> 8) & 0xFF) / 255,
            blue: Double(hexValue & 0xFF) / 255
        )
    }

    init?(marqueeHex hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let value = Int(s, radix: 16) else { return nil }
        self.init(hexValue: value)
    }
}

struct WidgetPalette {
    var bg: Color
    var bgElevated: Color
    var text: Color
    var textSecondary: Color
    var ember: Color
    var hairline: Color
    var trackFill: Color

    /// Brand ember, or the user's custom accent mirrored into the App Group.
    static var accent: Color {
        if let hex = SharedContinueWatchingStore.accentHex(), let color = Color(marqueeHex: hex) {
            return color
        }
        return Color(hexValue: 0xF5921A)
    }

    static func resolve(_ scheme: ColorScheme) -> WidgetPalette {
        scheme == .light ? paper : ink
    }

    static var ink: WidgetPalette {
        WidgetPalette(
            bg: Color(hexValue: 0x0C0A09),
            bgElevated: Color(hexValue: 0x191512),
            text: Color(hexValue: 0xF0E9DC),
            textSecondary: Color(hexValue: 0xA99F92),
            ember: accent,
            hairline: .white.opacity(0.08),
            trackFill: .white.opacity(0.14)
        )
    }

    static var paper: WidgetPalette {
        WidgetPalette(
            bg: Color(hexValue: 0xF7F2E9),
            bgElevated: .white,
            text: Color(hexValue: 0x231F1B),
            textSecondary: Color(hexValue: 0x7A7064),
            ember: accent,
            hairline: .black.opacity(0.08),
            trackFill: .black.opacity(0.10)
        )
    }
}

extension Font {
    static func widgetSerif(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

/// The Filmstrip progress bar, mirrored from the app's design system.
struct WidgetFilmstrip: View {
    var progress: Double
    var tint: Color
    var trackFill: Color
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(trackFill)
                Capsule()
                    .fill(tint)
                    .frame(width: max(height, geo.size.width * min(max(progress, 0), 1)))
            }
            .clipShape(Capsule())
        }
        .frame(height: height)
    }
}
