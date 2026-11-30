import SwiftUI

/// Primary action.
struct EmberButton: View {
    let title: String
    var systemImage: String?
    var tint: Color?
    let action: () -> Void

    @Environment(\.marquee) private var marquee
    @Environment(\.marqueeShellStyle) private var shellStyle

    // Liquid Glass renders tinted capsules translucent, so luminance-based
    // foregrounds mislead — use the palette text color there.
    private var foreground: Color {
        shellStyle == .liquidGlass
            ? marquee.text
            : MarqueePalette.readableForeground(on: tint ?? marquee.ember, dark: marquee.onEmber)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.marqueeUI(15, weight: .semibold))
                }
                Text(title)
                    .font(.marqueeUI(16, weight: .semibold))
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .frame(minHeight: 52)
            .background {
                MarqueeChrome(
                    shape: .capsule,
                    fill: tint ?? marquee.ember,
                    stroke: marquee.outline,
                    tint: tint ?? marquee.ember
                )
            }
        }
        .buttonStyle(PressableStyle())
    }
}

/// Quiet secondary action.
struct QuietButton: View {
    let title: String
    var systemImage: String?
    let action: () -> Void

    @Environment(\.marquee) private var marquee

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.marqueeUI(14, weight: .medium))
                }
                Text(title)
                    .font(.marqueeUI(15, weight: .medium))
            }
            .foregroundStyle(marquee.text)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(minHeight: 48)
            .background {
                MarqueeChrome(
                    shape: .capsule,
                    fill: marquee.bgElevated,
                    stroke: marquee.hairline,
                    tint: marquee.bgElevated
                )
            }
        }
        .buttonStyle(PressableStyle())
    }
}

/// Filter / facet chip.
struct MarqueeChip: View {
    let title: String
    var isSelected: Bool
    let action: () -> Void

    @Environment(\.marquee) private var marquee
    @Environment(\.marqueeShellStyle) private var shellStyle

    private var selectedForeground: Color {
        shellStyle == .liquidGlass ? marquee.text : marquee.readableOnEmber
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.marqueeUI(14, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? selectedForeground : marquee.textSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background {
                    if isSelected {
                        MarqueeChrome(
                            shape: .capsule,
                            fill: marquee.ember,
                            stroke: marquee.outline,
                            tint: marquee.ember
                        )
                    } else {
                        MarqueeChrome(
                            shape: .capsule,
                            fill: marquee.bgElevated,
                            stroke: marquee.hairline,
                            tint: marquee.bgElevated
                        )
                    }
                }
        }
        .buttonStyle(PressableStyle())
        .sensoryFeedback(.selection, trigger: isSelected)
    }
}

/// Section header: a shelf-label tab, overline, and optional trailing action.
struct ShelfHeader: View {
    let title: String
    var actionTitle: String?
    var action: (() -> Void)?

    @Environment(\.marquee) private var marquee

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Capsule()
                .fill(marquee.ember)
                .frame(width: 3, height: Marquee.scaled(11))
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                .accessibilityHidden(true)
            Overline(title)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.marqueeUI(13, weight: .medium))
                        .foregroundStyle(marquee.ember)
                }
            }
        }
        .padding(.horizontal, 24)
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

/// Circular glyph button used for transport and chrome.
struct GlyphButton: View {
    let systemImage: String
    var size: CGFloat = 44
    var glyphSize: CGFloat = 17
    var prominent = false
    var label: String? = nil
    let action: () -> Void

    @Environment(\.marquee) private var marquee
    @Environment(\.marqueeShellStyle) private var shellStyle

    private var prominentForeground: Color {
        shellStyle == .liquidGlass ? marquee.text : marquee.readableOnEmber
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.marqueeUI(glyphSize, weight: .semibold))
                .foregroundStyle(prominent ? prominentForeground : marquee.text)
                .frame(width: size, height: size)
                .background {
                    if prominent {
                        MarqueeChrome(
                            shape: .circle,
                            fill: marquee.ember,
                            stroke: marquee.outline,
                            tint: marquee.ember
                        )
                    } else {
                        MarqueeChrome(
                            shape: .circle,
                            fill: marquee.bgElevated,
                            stroke: marquee.hairline,
                            tint: marquee.bgElevated
                        )
                    }
                }
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label ?? systemImage)
    }
}

/// Quiet centered empty / caught-up state.
struct MarqueeEmpty: View {
    let glyph: String
    let title: String
    var line: String?
    var actionTitle: String?
    var action: (() -> Void)?
    var secondaryActionTitle: String?
    var secondaryAction: (() -> Void)?

    @Environment(\.marquee) private var marquee

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: glyph)
                .font(.system(size: Marquee.scaled(26)))
                .foregroundStyle(marquee.textSecondary)
                .frame(width: Marquee.scaled(64), height: Marquee.scaled(64))
                .background {
                    MarqueeChrome(
                        shape: .circle,
                        fill: marquee.bgElevated,
                        stroke: marquee.hairline,
                        tint: marquee.bgElevated,
                        interactive: false
                    )
                }
                .accessibilityHidden(true)
                .padding(.bottom, 4)
            Text(title)
                .font(.marqueeDisplay(20))
                .foregroundStyle(marquee.text)
                .multilineTextAlignment(.center)
            if let line {
                Text(line)
                    .font(.marqueeUI(14))
                    .foregroundStyle(marquee.textSecondary)
                    .multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                QuietButton(title: actionTitle, action: action)
                    .padding(.top, 4)
            }
            if let secondaryActionTitle, let secondaryAction {
                QuietButton(title: secondaryActionTitle, action: secondaryAction)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
        .padding(.horizontal, 32)
    }
}

// MARK: - Time formatting

enum MarqueeFormat {
    /// "2h 14m" / "48m" / "0m"
    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }

    /// "42m left"
    static func remaining(_ seconds: TimeInterval) -> String {
        duration(seconds) + " left"
    }

    /// "1:23:45" / "23:45" clock-style for the player.
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    /// Greeting overline like "Tuesday evening".
    static func greeting(now: Date = .now) -> String {
        let weekday = now.formatted(.dateTime.weekday(.wide))
        let hour = Calendar.current.component(.hour, from: now)
        let part: String
        switch hour {
        case 5..<12: part = "morning"
        case 12..<17: part = "afternoon"
        case 17..<22: part = "evening"
        case 22...23: part = "night"
        default: part = "late night"
        }
        return "\(weekday) \(part)"
    }
}

/// A leading back chevron pinned above the content, for pushed full-bleed
/// screens that hide the system navigation bar. Guarantees a visible way out.
private struct MarqueeBackBar: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                GlyphButton(systemImage: "chevron.left", label: "Back") { dismiss() }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
        }
        .navigationBarBackButtonHidden(true)
        .marqueeSwipeBack()
    }
}

extension View {
    func marqueeBackBar() -> some View {
        modifier(MarqueeBackBar())
    }
}

/// One-line text that scrolls horizontally when it overflows its width (the
/// now-showing ticker), and truncates statically when it fits or Reduce Motion
/// is on. Sizing is driven by a flexible clear shape (min width 0, so it never
/// inflates its column) with the text in a clipped overlay; width is measured
/// with UIKit so the layout stays honest.
struct TickerText: View {
    let text: String
    var size: CGFloat
    var weight: Font.Weight = .semibold
    var serif: Bool = true
    var color: Color
    var height: CGFloat
    private let gap: CGFloat = 34

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = 0
    @State private var containerWidth: CGFloat = 0

    private var displayFont: Font {
        serif ? .system(size: Marquee.scaled(size), weight: weight, design: .serif)
              : .system(size: Marquee.scaled(size), weight: weight)
    }

    private var textWidth: CGFloat {
        let scaled = Marquee.scaled(size)
        var uiFont = UIFont.systemFont(ofSize: scaled, weight: weight.uiKitWeight)
        if serif, let descriptor = uiFont.fontDescriptor.withDesign(.serif) {
            uiFont = UIFont(descriptor: descriptor, size: scaled)
        }
        return (text as NSString).size(withAttributes: [.font: uiFont]).width
    }

    private var scrolls: Bool { textWidth > containerWidth + 1 && !reduceMotion }

    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .overlay(alignment: .leading) {
                if scrolls {
                    HStack(spacing: gap) {
                        line
                        line
                    }
                    .offset(x: offset)
                } else {
                    line.truncationMode(.tail)
                }
            }
            .clipped()
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { containerWidth = g.size.width; restart() }
                    .onChange(of: g.size.width) { _, w in containerWidth = w; restart() }
            })
            .onChange(of: text) { _, _ in offset = 0; restart() }
    }

    private var line: some View {
        Text(text)
            .font(displayFont)
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }

    private func restart() {
        offset = 0
        guard scrolls else { return }
        withAnimation(.linear(duration: Double(textWidth + gap) / 32).repeatForever(autoreverses: false)) {
            offset = -(textWidth + gap)
        }
    }
}

private extension Font.Weight {
    var uiKitWeight: UIFont.Weight {
        switch self {
        case .bold: .bold
        case .semibold: .semibold
        case .medium: .medium
        case .light: .light
        case .heavy: .heavy
        case .black: .black
        case .thin: .thin
        default: .regular
        }
    }
}
