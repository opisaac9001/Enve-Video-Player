import SwiftUI
import Combine

struct ColorSet {
    let background: Color
    let secondaryBackground: Color
    let tertiaryBackground: Color
    let cardBackground: Color
    let text: Color
    let secondaryText: Color
    let tertiaryText: Color
    let accent: Color
    let separator: Color

    static let oled = ColorSet(
        background: .black,
        secondaryBackground: Color(white: 0.05),
        tertiaryBackground: Color(white: 0.08),
        cardBackground: Color(white: 0.1),
        text: .white,
        secondaryText: Color(white: 0.7),
        tertiaryText: Color(white: 0.5),
        accent: ThemeManager.defaultAccentColor,
        separator: Color(white: 0.2)
    )
}

@MainActor
class ThemeManager: ObservableObject {
    static let shared = ThemeManager()

    nonisolated static let defaultThemeHex = "#F5921A"
    nonisolated static let defaultAccentRed: CGFloat = 245.0 / 255.0
    nonisolated static let defaultAccentGreen: CGFloat = 146.0 / 255.0
    nonisolated static let defaultAccentBlue: CGFloat = 26.0 / 255.0

    nonisolated static var defaultAccentColor: Color {
        Color(red: defaultAccentRed, green: defaultAccentGreen, blue: defaultAccentBlue)
    }

    enum AppTheme: String, CaseIterable, Identifiable {
        case system = "System"
        case light = "Light"
        case dark = "Dark"
        case oled = "OLED"

        var id: String { rawValue }
    }

    private static let selectedThemeKey = "enveplex.selectedAppTheme"
    private static let themeColorHexKey = "enveplex.themeColorHex"

    @Published var selectedTheme: AppTheme {
        didSet { UserDefaults.standard.set(selectedTheme.rawValue, forKey: Self.selectedThemeKey) }
    }

    @Published private var themeColorHex: String {
        didSet { UserDefaults.standard.set(themeColorHex, forKey: Self.themeColorHexKey) }
    }

    private init() {
        let storedTheme = UserDefaults.standard.string(forKey: Self.selectedThemeKey)
            .flatMap(AppTheme.init(rawValue:)) ?? .system
        self.selectedTheme = storedTheme
        self.themeColorHex = UserDefaults.standard.string(forKey: Self.themeColorHexKey)
            ?? ThemeManager.defaultThemeHex
    }

    var themeColor: Color {
        Color(hex: themeColorHex) ?? ThemeManager.defaultAccentColor
    }

    func updateThemeColor(_ color: Color) {
        let hex = color.toHex() ?? ThemeManager.defaultThemeHex
        updateThemeColorHex(hex)
    }

    func updateThemeColorHex(_ hex: String) {
        guard themeColorHex != hex else { return }
        themeColorHex = hex
    }

    var currentThemeHex: String { themeColorHex }

    var isOLEDDevice: Bool {
        if let windowScene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene {
            return windowScene.screen.traitCollection.displayGamut == .P3
        }
        return false
    }

    func colors(for systemScheme: ColorScheme) -> ColorSet {
        let accentColor = themeColor

        let effectiveScheme: ColorScheme
        let useOLED: Bool

        switch selectedTheme {
        case .system:
            effectiveScheme = systemScheme
            useOLED = isOLEDDevice && systemScheme == .dark
        case .light:
            effectiveScheme = .light
            useOLED = false
        case .dark:
            effectiveScheme = .dark
            useOLED = false
        case .oled:
            effectiveScheme = .dark
            useOLED = true
        }

        if effectiveScheme == .light {
            #if os(tvOS)
            return ColorSet(
                background: Color(hex: "#F5EFE5") ?? .white,
                secondaryBackground: Color(hex: "#FFF9F0") ?? .white,
                tertiaryBackground: Color(hex: "#E9DED0") ?? Color(white: 0.92),
                cardBackground: Color(hex: "#FFF9F0") ?? .white,
                text: Color(hex: "#1F1710") ?? .black,
                secondaryText: Color(hex: "#65584B") ?? .secondary,
                tertiaryText: Color(hex: "#8B7C6E") ?? .secondary,
                accent: accentColor,
                separator: Color.black.opacity(0.12)
            )
            #else
            return ColorSet(
                background: Color.enveBackground,
                secondaryBackground: Color.enveSecondaryBackground,
                tertiaryBackground: Color.enveTertiaryBackground,
                cardBackground: Color.enveBackground,
                text: Color(.label),
                secondaryText: Color(.secondaryLabel),
                tertiaryText: Color(.tertiaryLabel),
                accent: accentColor,
                separator: Color(.separator)
            )
            #endif
        } else {
            let base = useOLED ? ColorSet.oled : ColorSet(
                background: Color.enveBackground,
                secondaryBackground: Color.enveSecondaryBackground,
                tertiaryBackground: Color.enveTertiaryBackground,
                cardBackground: Color.enveSecondaryBackground,
                text: Color(.label),
                secondaryText: Color(.secondaryLabel),
                tertiaryText: Color(.tertiaryLabel),
                accent: accentColor,
                separator: Color(.separator)
            )
            return ColorSet(
                background: base.background,
                secondaryBackground: base.secondaryBackground,
                tertiaryBackground: base.tertiaryBackground,
                cardBackground: base.cardBackground,
                text: base.text,
                secondaryText: base.secondaryText,
                tertiaryText: base.tertiaryText,
                accent: accentColor,
                separator: base.separator
            )
        }
    }
}

extension Color {
    // tvOS has no semantic system-background UIColors; map them to fixed shades
    // there. On iOS these resolve to the same dynamic colors used before.
    static var enveBackground: Color {
        #if os(tvOS)
        Color(white: 0.08)
        #else
        Color(.systemBackground)
        #endif
    }
    static var enveSecondaryBackground: Color {
        #if os(tvOS)
        Color(white: 0.13)
        #else
        Color(.secondarySystemBackground)
        #endif
    }
    static var enveTertiaryBackground: Color {
        #if os(tvOS)
        Color(white: 0.17)
        #else
        Color(.tertiarySystemBackground)
        #endif
    }

    init?(hex: String) {
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        hexSanitized = hexSanitized.replacingOccurrences(of: "#", with: "")
        var rgb: UInt64 = 0
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        let length = hexSanitized.count
        guard Scanner(string: hexSanitized).scanHexInt64(&rgb) else { return nil }
        if length == 6 {
            r = CGFloat((rgb & 0xFF0000) >> 16) / 255
            g = CGFloat((rgb & 0x00FF00) >> 8) / 255
            b = CGFloat(rgb & 0x0000FF) / 255
        } else if length == 8 {
            r = CGFloat((rgb & 0xFF000000) >> 24) / 255
            g = CGFloat((rgb & 0x00FF0000) >> 16) / 255
            b = CGFloat((rgb & 0x0000FF00) >> 8) / 255
            a = CGFloat(rgb & 0x000000FF) / 255
        } else {
            return nil
        }
        self.init(red: r, green: g, blue: b, opacity: a)
    }

    func toHex() -> String? {
        let uic = UIColor(self)
        guard let components = uic.cgColor.components, components.count >= 3 else { return nil }
        let r = Float(components[0])
        let g = Float(components[1])
        let b = Float(components[2])
        return String(format: "#%02lX%02lX%02lX", lroundf(r * 255), lroundf(g * 255), lroundf(b * 255))
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = ThemeManager.shared
}

extension EnvironmentValues {
    var theme: ThemeManager {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}
