import SwiftUI

extension Color {
    init(hexValue: Int) {
        self.init(
            red: Double((hexValue >> 16) & 0xFF) / 255,
            green: Double((hexValue >> 8) & 0xFF) / 255,
            blue: Double(hexValue & 0xFF) / 255
        )
    }
}

struct HearthTokens: Equatable {
    var bg: Color
    var bgElevated: Color
    var bgSunken: Color
    var text: Color
    var textSecondary: Color
    var textTertiary: Color
    var ember: Color
    var emberSoft: Color
    var hairline: Color
    var onEmber: Color
    var cream: Color
    var wood: Color
    var rust: Color
    var gold: Color
    var outline: Color
    var focusFill: Color
    var focusRing: Color

    var readableOnEmber: Color { Self.readableForeground(on: ember, dark: onEmber) }
    var readableOnFocus: Color { Self.readableForeground(on: focusFill, dark: outline) }

    private static let creamHex = 0xF6DEAA
    private static let inkHex = 0x1C1513

    static func ink(ember: Color) -> HearthTokens {
        HearthTokens(
            bg: Color(hexValue: 0x2D2322),
            bgElevated: Color(hexValue: 0x3A2B26),
            bgSunken: Color(hexValue: inkHex),
            text: Color(hexValue: 0xF8E9CB),
            textSecondary: Color(hexValue: 0xCBB28C),
            textTertiary: Color(hexValue: 0x8F7764),
            ember: ember,
            emberSoft: ember.opacity(0.18),
            hairline: Color(hexValue: creamHex).opacity(0.12),
            onEmber: Color(hexValue: inkHex),
            cream: Color(hexValue: creamHex),
            wood: Color(hexValue: 0x794B31),
            rust: Color(hexValue: 0xB95726),
            gold: Color(hexValue: 0xF4C05F),
            outline: Color(hexValue: inkHex),
            focusFill: Color(hexValue: creamHex),
            focusRing: Color(hexValue: creamHex)
        )
    }

    static func oled(ember: Color) -> HearthTokens {
        var tokens = ink(ember: ember)
        tokens.bg = .black
        tokens.bgElevated = Color(hexValue: 0x211915)
        tokens.bgSunken = .black
        return tokens
    }

    // Cream-on-cream focus would vanish here, so focus fills with the accent and rings in ink.
    static func paper(ember: Color) -> HearthTokens {
        HearthTokens(
            bg: Color(hexValue: 0xF5EAD3),
            bgElevated: Color(hexValue: 0xFBF3E2),
            bgSunken: Color(hexValue: 0xE8D3AE),
            text: Color(hexValue: 0x2D2322),
            textSecondary: Color(hexValue: 0x6B5345),
            textTertiary: Color(hexValue: 0x93796A),
            ember: ember,
            emberSoft: ember.opacity(0.18),
            hairline: Color(hexValue: inkHex).opacity(0.14),
            onEmber: Color(hexValue: inkHex),
            cream: Color(hexValue: creamHex),
            wood: Color(hexValue: 0x794B31),
            rust: Color(hexValue: 0xB95726),
            gold: Color(hexValue: 0xF4C05F),
            outline: Color(hexValue: inkHex),
            focusFill: ember,
            focusRing: Color(hexValue: inkHex)
        )
    }

    static func readableForeground(
        on color: Color,
        dark: Color = Color(hexValue: 0x1A120A),
        light: Color = Color(hexValue: 0xFFF7EA)
    ) -> Color {
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard ui.getRed(&r, green: &g, blue: &b, alpha: &a) else { return dark }
        let luminance = (0.2126 * r) + (0.7152 * g) + (0.0722 * b)
        return luminance < 0.52 ? light : dark
    }

    static let radiusCover: CGFloat = 12
    static let radiusInner: CGFloat = 16
    static let radiusCard: CGFloat = 22
}

enum TVMetrics {
    /// Horizontal content margin (tvOS overscan already reserves the outer edge).
    static let screenH: CGFloat = 80
    /// Top inset that clears the floating nav rail on a paged screen.
    static let screenTop: CGFloat = 118
    static let screenBottom: CGFloat = 90
    static let sectionGap: CGFloat = 30
    static let shelfGap: CGFloat = 44
    static let cardGap: CGFloat = 30
    static let gridGap: CGFloat = 46
    /// Leading inset that aligns a shelf header with its card art.
    static let shelfLead: CGFloat = 50
}

private struct HearthTokensKey: EnvironmentKey {
    static let defaultValue = HearthTokens.ink(ember: Color(hexValue: 0xF5921A))
}

extension EnvironmentValues {
    var hearth: HearthTokens {
        get { self[HearthTokensKey.self] }
        set { self[HearthTokensKey.self] = newValue }
    }
}

private struct HearthRootModifier: ViewModifier {
    @ObservedObject private var theme = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .environment(\.hearth, tokens)
            .foregroundStyle(tokens.text)
    }

    private var tokens: HearthTokens {
        switch theme.selectedTheme {
        case .system:
            return colorScheme == .light ? .paper(ember: theme.themeColor) : .ink(ember: theme.themeColor)
        case .light:
            return .paper(ember: theme.themeColor)
        case .dark:
            return .ink(ember: theme.themeColor)
        case .oled:
            return .oled(ember: theme.themeColor)
        }
    }
}

extension View {
    func hearthRoot() -> some View { modifier(HearthRootModifier()) }
}

extension Font {
    static func hearthDisplay(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
    static func hearthUI(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    static var tvHeroTitle: Font { .hearthDisplay(76) }
    static var tvScreenTitle: Font { .hearthDisplay(56) }
    static var tvSectionTitle: Font { .hearthDisplay(30, weight: .semibold) }
    static var tvCardTitle: Font { .hearthUI(20, weight: .medium) }
    static var tvBody: Font { .hearthUI(24) }
    static var tvMeta: Font { .hearthUI(22) }
    static var tvCaption: Font { .hearthUI(19) }
}

struct Overline_tvOS: View {
    let text: String
    var color: Color?
    @Environment(\.hearth) private var hearth

    init(_ text: String, color: Color? = nil) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text.uppercased())
            .font(.hearthUI(20, weight: .semibold))
            .tracking(2.4)
            .foregroundStyle(color ?? hearth.textSecondary)
    }
}

struct EnveLogoMark_tvOS: View {
    var size: CGFloat = 64
    @Environment(\.hearth) private var hearth

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
        Image("EnveLogo")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay { shape.stroke(hearth.outline, lineWidth: max(2, size / 32)) }
            .woodBacked(shape, depth: max(5, size / 14))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
