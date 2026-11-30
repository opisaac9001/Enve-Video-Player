import SwiftUI
import UIKit

enum Marquee {
    static var accent: Color {
        accent(fromHex: UserDefaults.standard.string(forKey: "enveplex.themeColorHex"))
    }

    static func accent(fromHex hex: String?) -> Color {
        if let hex, let color = Color(hex: hex) {
            return color
        }
        return Color(hexValue: 0xF5921A)
    }

    static func palette(theme: ThemeManager.AppTheme, scheme: ColorScheme, accent: Color? = nil) -> MarqueePalette {
        let resolved = accent ?? Self.accent
        switch theme {
        case .oled: return .oled(accent: resolved)
        case .dark: return .ink(accent: resolved)
        case .light: return .paper(accent: resolved)
        case .system: return scheme == .dark ? .ink(accent: resolved) : .paper(accent: resolved)
        }
    }

    static func scaled(_ size: CGFloat) -> CGFloat {
        UIFontMetrics(forTextStyle: .body).scaledValue(for: size)
    }

    static let radiusPoster: CGFloat = 12
    static let radiusInner: CGFloat = 14   // rows, pills, sheets, inner cards
    static let radiusCard: CGFloat = 20
    static let radiusBar: CGFloat = 30

    static let outlineWidth: CGFloat = 1.5
    static let ledgeHeight: CGFloat = 7
}

struct MarqueePalette: Equatable {
    var isInk: Bool
    var bg: Color
    var bgElevated: Color
    var bgSunken: Color
    var text: Color
    var textSecondary: Color
    var textTertiary: Color
    var ember: Color
    var emberSoft: Color
    var hairline: Color
    /// Ink for text sitting on ember/ambient fills — dark in both modes for contrast.
    var onEmber: Color
    var readableOnEmber: Color {
        Self.readableForeground(on: ember, dark: onEmber)
    }
    var statusOK: Color
    var statusWarn: Color
    var statusError: Color
    var outline: Color
    var wood: Color
    var woodLip: Color
    var cream: Color
    var caseShell: Color

    static func ink(accent: Color) -> MarqueePalette {
        MarqueePalette(
            isInk: true,
            bg: Color(hexValue: 0x2D2322),
            bgElevated: Color(hexValue: 0x3A2B26),
            bgSunken: Color(hexValue: 0x1C1513),
            text: Color(hexValue: 0xF8EAD0),
            textSecondary: Color(hexValue: 0xCDB894),
            textTertiary: Color(hexValue: 0x9A8569),
            ember: accent,
            emberSoft: accent.opacity(0.16),
            hairline: Color(hexValue: 0xF6DEAA).opacity(0.12),
            onEmber: Color(hexValue: 0x1C1513),
            statusOK: Color(hexValue: 0x9CC48A),
            statusWarn: Color(hexValue: 0xF4C05F),
            statusError: Color(hexValue: 0xE07A66),
            outline: Color(hexValue: 0x1C1513),
            wood: Color(hexValue: 0x794B31),
            woodLip: Color(hexValue: 0x9A6240),
            cream: Color(hexValue: 0xF6DEAA),
            caseShell: Color(hexValue: 0x1C1513)
        )
    }

    static func oled(accent: Color) -> MarqueePalette {
        MarqueePalette(
            isInk: true,
            bg: .black,
            bgElevated: Color(hexValue: 0x1E1714),
            bgSunken: .black,
            text: Color(hexValue: 0xF8EAD0),
            textSecondary: Color(hexValue: 0xCDB894),
            textTertiary: Color(hexValue: 0x9A8569),
            ember: accent,
            emberSoft: accent.opacity(0.18),
            hairline: Color(hexValue: 0xF6DEAA).opacity(0.14),
            onEmber: Color(hexValue: 0x1C1513),
            statusOK: Color(hexValue: 0x9CC48A),
            statusWarn: Color(hexValue: 0xF4C05F),
            statusError: Color(hexValue: 0xE07A66),
            outline: Color(hexValue: 0x4A3830),
            wood: Color(hexValue: 0x6A4029),
            woodLip: Color(hexValue: 0x8E5A3A),
            cream: Color(hexValue: 0xF6DEAA),
            caseShell: Color(hexValue: 0x2E231F)
        )
    }

    static func paper(accent: Color) -> MarqueePalette {
        MarqueePalette(
            isInk: false,
            bg: Color(hexValue: 0xF8EEDA),
            bgElevated: Color(hexValue: 0xFFF8EA),
            bgSunken: Color(hexValue: 0xEFDFC2),
            text: Color(hexValue: 0x2D2322),
            textSecondary: Color(hexValue: 0x6B5647),
            textTertiary: Color(hexValue: 0x9C8670),
            ember: deepened(accent),
            emberSoft: accent.opacity(0.14),
            hairline: Color(hexValue: 0x2D2322).opacity(0.10),
            onEmber: Color(hexValue: 0x1C1513),
            statusOK: Color(hexValue: 0x4F7942),
            statusWarn: Color(hexValue: 0xA8762A),
            statusError: Color(hexValue: 0xA8453A),
            outline: Color(hexValue: 0x1C1513).opacity(0.30),
            wood: Color(hexValue: 0x8A5636),
            woodLip: Color(hexValue: 0xB07A50),
            cream: Color(hexValue: 0xF6DEAA),
            caseShell: Color(hexValue: 0x3A2B26)
        )
    }

    /// Paper-mode accents lose glare by trading a little brightness for saturation.
    private static func deepened(_ color: Color) -> Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(color).getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return color }
        return Color(uiColor: UIColor(hue: h, saturation: min(s * 1.08, 1), brightness: b * 0.91, alpha: a))
    }

    static func readableForeground(
        on color: Color,
        dark: Color = Color(hexValue: 0x1A120A),
        light: Color = Color(hexValue: 0xFFF7EA)
    ) -> Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else { return dark }
        let luminance = (0.2126 * r) + (0.7152 * g) + (0.0722 * b)
        return luminance < 0.52 ? light : dark
    }
}

private struct MarqueePaletteKey: EnvironmentKey {
    static let defaultValue = MarqueePalette.ink(accent: Color(hexValue: 0xF5921A))
}

extension EnvironmentValues {
    var marquee: MarqueePalette {
        get { self[MarqueePaletteKey.self] }
        set { self[MarqueePaletteKey.self] = newValue }
    }
}

private struct MarqueeRootModifier: ViewModifier {
    @ObservedObject private var theme = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .environment(\.marquee, Marquee.palette(
                theme: theme.selectedTheme,
                scheme: colorScheme,
                accent: Marquee.accent(fromHex: theme.currentThemeHex)
            ))
    }
}

extension View {
    func marqueeRoot() -> some View {
        modifier(MarqueeRootModifier())
    }
}

// MARK: - Typography

extension Font {
    /// Serif display for titles, screen headers, big numbers.
    static func marqueeDisplay(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: Marquee.scaled(size), weight: weight, design: .serif)
    }

    /// UI labels and controls — same SF voice, scaled with Dynamic Type.
    static func marqueeUI(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: Marquee.scaled(size), weight: weight)
    }

    static var marqueeScreenTitle: Font { .marqueeDisplay(32) }
    static var marqueeItemTitle: Font { .marqueeDisplay(22, weight: .semibold) }
    static var marqueeBody: Font { .marqueeUI(16) }
    static var marqueeCaption: Font { .marqueeUI(13) }
}

/// Uppercased, tracked label — section headers and contextual captions.
struct Overline: View {
    let text: String
    var color: Color?
    @Environment(\.marquee) private var marquee

    init(_ text: String, color: Color? = nil) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text.uppercased())
            .font(.marqueeUI(11, weight: .semibold))
            .tracking(1.6)
            .foregroundStyle(color ?? marquee.textSecondary)
    }
}

// MARK: - Color helpers

extension Color {
    init(hexValue: Int) {
        self.init(
            red: Double((hexValue >> 16) & 0xFF) / 255,
            green: Double((hexValue >> 8) & 0xFF) / 255,
            blue: Double(hexValue & 0xFF) / 255
        )
    }
}
