import SwiftUI

// Custom fills avoid tvOS accent-on-accent labels.
struct EnveTVButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, destructive }
    var kind: Kind = .primary

    func makeBody(configuration: Configuration) -> some View {
        EnveTVButtonBody(kind: kind, label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct EnveTVButtonBody: View {
    let kind: EnveTVButtonStyle.Kind
    let label: ButtonStyleConfiguration.Label
    let isPressed: Bool
    @Environment(\.isFocused) private var isFocused
    @Environment(\.hearth) private var hearth

    private static let destructiveFill = Color(hexValue: 0xB8432C)

    private var fill: Color {
        switch kind {
        case .primary:     return hearth.ember
        case .secondary:   return isFocused ? hearth.focusFill : hearth.bgElevated
        case .destructive: return Self.destructiveFill
        }
    }

    private var foreground: Color {
        switch kind {
        case .primary:     return hearth.readableOnEmber
        case .secondary:   return isFocused ? hearth.readableOnFocus : hearth.text
        case .destructive: return hearth.cream
        }
    }

    private var showsRing: Bool { isFocused && kind != .secondary }

    var body: some View {
        let shape = Capsule(style: .continuous)
        label
            .font(.hearthUI(20, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 36)
            .padding(.vertical, 16)
            .background(shape.fill(fill).brightness(showsRing ? 0.08 : 0))
            .overlay { shape.stroke(hearth.outline, lineWidth: 2.5) }
            .overlay {
                shape.stroke(hearth.focusRing, lineWidth: 4)
                    .padding(-6)
                    .opacity(showsRing ? 1 : 0)
            }
            .woodBacked(shape, depth: 5)
            .scaleEffect(isFocused ? 1.06 : (isPressed ? 0.97 : 1))
            .animation(.easeOut(duration: 0.15), value: isFocused)
            .animation(.easeOut(duration: 0.1), value: isPressed)
    }
}

extension ButtonStyle where Self == EnveTVButtonStyle {
    static var envePrimary: EnveTVButtonStyle { EnveTVButtonStyle(kind: .primary) }
    static var enveSecondary: EnveTVButtonStyle { EnveTVButtonStyle(kind: .secondary) }
    static var enveDestructive: EnveTVButtonStyle { EnveTVButtonStyle(kind: .destructive) }
}

struct EnveTVTabButtonStyle: ButtonStyle {
    let isSelected: Bool
    let isFocused: Bool?

    func makeBody(configuration: Configuration) -> some View {
        EnveTVTabButtonBody(
            label: configuration.label,
            isSelected: isSelected,
            forcedFocus: isFocused,
            isPressed: configuration.isPressed
        )
    }
}

private struct EnveTVTabButtonBody: View {
    let label: ButtonStyleConfiguration.Label
    let isSelected: Bool
    let forcedFocus: Bool?
    let isPressed: Bool
    @Environment(\.isFocused) private var environmentFocus
    @Environment(\.hearth) private var hearth

    private var isFocused: Bool {
        forcedFocus ?? environmentFocus
    }

    private var fill: Color {
        if isFocused { return hearth.focusFill }
        if isSelected { return hearth.emberSoft }
        return .clear
    }

    private var edge: Color {
        if isFocused { return hearth.outline }
        if isSelected { return hearth.ember }
        return .clear
    }

    var body: some View {
        label
            .foregroundStyle(isFocused ? hearth.readableOnFocus : hearth.text)
            .background(
                Capsule()
                    .fill(fill)
                    .overlay { Capsule().stroke(edge, lineWidth: 2.5) }
            )
            .scaleEffect(isFocused ? 1.04 : (isPressed ? 0.98 : 1))
            .animation(.easeOut(duration: 0.15), value: isFocused)
            .animation(.easeOut(duration: 0.1), value: isPressed)
    }
}

extension ButtonStyle where Self == EnveTVTabButtonStyle {
    static func enveTab(isSelected: Bool, isFocused: Bool? = nil) -> EnveTVTabButtonStyle {
        EnveTVTabButtonStyle(isSelected: isSelected, isFocused: isFocused)
    }
}

// Focus rings preserve caller-specified label colors.
struct TVRowButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 16

    func makeBody(configuration: Configuration) -> some View {
        TVRowButtonBody(label: configuration.label, cornerRadius: cornerRadius, isPressed: configuration.isPressed)
    }
}

private struct TVRowButtonBody: View {
    let label: ButtonStyleConfiguration.Label
    let cornerRadius: CGFloat
    let isPressed: Bool
    @Environment(\.isFocused) private var isFocused
    @Environment(\.hearth) private var hearth

    var body: some View {
        label
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(isFocused ? hearth.bgElevated : hearth.bgSunken.opacity(0.55))
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(isFocused ? hearth.ember : hearth.outline, lineWidth: isFocused ? 4 : 1.5)
                    }
            )
            .scaleEffect(isFocused ? 1.012 : (isPressed ? 0.992 : 1))
            .animation(.easeOut(duration: 0.15), value: isFocused)
            .animation(.easeOut(duration: 0.1), value: isPressed)
    }
}

extension ButtonStyle where Self == TVRowButtonStyle {
    static var tvRow: TVRowButtonStyle { TVRowButtonStyle() }
    static func tvRow(cornerRadius: CGFloat) -> TVRowButtonStyle { TVRowButtonStyle(cornerRadius: cornerRadius) }
}

struct EnveSwatchButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        EnveSwatchBody(label: configuration.label)
    }
}

private struct EnveSwatchBody: View {
    let label: ButtonStyleConfiguration.Label
    @Environment(\.isFocused) private var isFocused
    @Environment(\.hearth) private var hearth

    var body: some View {
        label
            .overlay {
                Circle().stroke(hearth.focusRing, lineWidth: isFocused ? 5 : 0)
            }
            .scaleEffect(isFocused ? 1.18 : 1)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

extension ButtonStyle where Self == EnveSwatchButtonStyle {
    static var swatch: EnveSwatchButtonStyle { EnveSwatchButtonStyle() }
}
