import SwiftUI

/// Appearance — theme, accent, and shell style. All theme writes go through
/// ThemeManager.shared (single source of truth shared with the engine and
/// tvOS); the shell style is Marquee-only and persists to its own key.
struct SettingsAppearanceScreen: View {
    @ObservedObject private var theme = ThemeManager.shared
    @AppStorage(MarqueeShellStyle.storageKey) private var shellStyleRaw = MarqueeShellStyle.classic.rawValue

    @Environment(\.marquee) private var marquee

    var body: some View {
        MarqueeSettingsLayout(title: "Appearance") {
            MarqueeSettingsHero(
                title: "Appearance",
                subtitle: "Choose a theme and accent color for the whole app."
            )

            MarqueeSettingsCard {
                MarqueeSettingsSection(
                    title: "App Theme",
                    subtitle: "System, light, dark, or pure black (OLED)"
                )
                ForEach(Array(ThemeManager.AppTheme.allCases.enumerated()), id: \.element) { index, t in
                    if index > 0 { MarqueeDivider() }
                    themeRow(t)
                }
            }

            MarqueeSettingsCard {
                MarqueeSettingsSection(
                    title: "Accent Color",
                    subtitle: "Used for highlights and controls"
                )
                MarqueeAccentPicker()
                    .padding(.vertical, 4)
            }

            MarqueeSettingsCard {
                MarqueeSettingsSection(
                    title: "Shell Style",
                    subtitle: "Classic warm ink, or Liquid Glass surfaces"
                )
                ForEach(Array(MarqueeShellStyle.allCases.enumerated()), id: \.element) { index, style in
                    if index > 0 { MarqueeDivider() }
                    shellStyleRow(style)
                }
            }

            MarqueeSettingsCard {
                MarqueeSettingsSection(title: "Preview")
                HStack {
                    Spacer()
                    VStack(spacing: 8) {
                        Circle()
                            .fill(theme.themeColor)
                            .frame(width: 48, height: 48)
                        Text(theme.selectedTheme.rawValue)
                            .font(.marqueeUI(12))
                            .foregroundStyle(marquee.textSecondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 12)
            }
        }
    }

    private func themeRow(_ t: ThemeManager.AppTheme) -> some View {
        Button {
            theme.selectedTheme = t
        } label: {
            HStack(spacing: 12) {
                MarqueeIconCircle(
                    systemName: themeIcon(t),
                    tint: theme.selectedTheme == t ? marquee.ember : marquee.textSecondary
                )
                Text(t.rawValue)
                    .font(.marqueeUI(15, weight: .medium))
                    .foregroundStyle(marquee.text)
                Spacer()
                if theme.selectedTheme == t {
                    Image(systemName: "checkmark")
                        .font(.marqueeUI(14, weight: .semibold))
                        .foregroundStyle(marquee.ember)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func themeIcon(_ t: ThemeManager.AppTheme) -> String {
        switch t {
        case .system: return "iphone"
        case .light:  return "sun.max"
        case .dark:   return "moon"
        case .oled:   return "moon.stars.fill"
        }
    }

    private func shellStyleRow(_ style: MarqueeShellStyle) -> some View {
        Button {
            shellStyleRaw = style.rawValue
        } label: {
            HStack(spacing: 12) {
                MarqueeIconCircle(
                    systemName: style == .classic ? "square.fill" : "drop.halffull",
                    tint: shellStyleRaw == style.rawValue ? marquee.ember : marquee.textSecondary
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(style.title)
                        .font(.marqueeUI(15, weight: .medium))
                        .foregroundStyle(marquee.text)
                    Text(style == .classic
                         ? "Flat warm ink surfaces"
                         : "Translucent glass on iOS 26 and later")
                        .font(.marqueeUI(12))
                        .foregroundStyle(marquee.textSecondary)
                }
                Spacer()
                if shellStyleRaw == style.rawValue {
                    Image(systemName: "checkmark")
                        .font(.marqueeUI(14, weight: .semibold))
                        .foregroundStyle(marquee.ember)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct MarqueeAccentPicker: View {
    @ObservedObject private var theme = ThemeManager.shared

    private let presets: [String] = [
        "#F5921A", "#EF4444", "#A855F7", "#3B82F6",
        "#22C55E", "#EC4899", "#14B8A6", "#F59E0B"
    ]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 12) {
            ForEach(presets, id: \.self) { hex in
                Button {
                    theme.updateThemeColorHex(hex)
                } label: {
                    Circle()
                        .fill(Color(hex: hex) ?? .gray)
                        .frame(width: 36, height: 36)
                        .overlay(
                            Circle()
                                .stroke(Color.primary.opacity(0.2), lineWidth: 1)
                        )
                        .overlay(
                            Image(systemName: "checkmark")
                                .font(.marqueeUI(12, weight: .bold))
                                .foregroundStyle(MarqueePalette.readableForeground(on: Color(hex: hex) ?? .gray))
                                .opacity(theme.currentThemeHex.caseInsensitiveCompare(hex) == .orderedSame ? 1 : 0)
                        )
                }
                .buttonStyle(.borderless)
            }
        }
    }
}
