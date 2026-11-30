import SwiftUI

enum MarqueeChromeShape {
    case capsule
    case circle
    case rounded(CGFloat)
}

/// The shell's surface style: flat outlined warm panels (classic) or iOS 26 Liquid Glass.
enum MarqueeShellStyle: String, CaseIterable {
    case classic
    case liquidGlass

    static let storageKey = "enveplex.shellStyle"

    var title: String {
        switch self {
        case .classic: "Classic"
        case .liquidGlass: "Liquid Glass"
        }
    }
}

private struct MarqueeShellStyleKey: EnvironmentKey {
    static let defaultValue: MarqueeShellStyle = .classic
}

extension EnvironmentValues {
    var marqueeShellStyle: MarqueeShellStyle {
        get { self[MarqueeShellStyleKey.self] }
        set { self[MarqueeShellStyleKey.self] = newValue }
    }
}

struct MarqueeChrome: View {
    var shape: MarqueeChromeShape
    var fill: Color
    var stroke: Color?
    var tint: Color?
    var interactive = true
    var shadow = false

    @Environment(\.marquee) private var marquee
    @Environment(\.marqueeShellStyle) private var shellStyle

    var body: some View {
        if shellStyle == .liquidGlass {
            liquidSurface
        } else {
            classicSurface
        }
    }

    @ViewBuilder
    private var classicSurface: some View {
        switch shape {
        case .capsule:
            classicPanel(Capsule())
        case .circle:
            classicPanel(Circle())
        case .rounded(let radius):
            classicPanel(RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
    }

    private func classicPanel<S: InsettableShape>(_ panel: S) -> some View {
        panel
            .fill(fill)
            .overlay {
                if let classicStroke {
                    panel.strokeBorder(classicStroke, lineWidth: Marquee.outlineWidth)
                }
            }
            .marqueeChromeShadow(shadow, isInk: marquee.isInk, flatEdge: marquee.outline)
    }

    // Hairline-stroked chrome becomes an illustrated outlined panel in classic.
    private var classicStroke: Color? {
        guard let stroke else { return nil }
        return stroke == marquee.hairline ? marquee.outline : stroke
    }

    @ViewBuilder
    private var liquidSurface: some View {
        if #available(iOS 26.0, *) {
            switch shape {
            case .capsule:
                Capsule()
                    .fill(fill.opacity(liquidFillOpacity))
                    .overlay(Capsule().strokeBorder((stroke ?? marquee.hairline).opacity(0.65), lineWidth: 1))
                    .glassEffect(glass, in: .capsule)
                    .marqueeChromeShadow(shadow, isInk: marquee.isInk)
            case .circle:
                Circle()
                    .fill(fill.opacity(liquidFillOpacity))
                    .overlay(Circle().strokeBorder((stroke ?? marquee.hairline).opacity(0.65), lineWidth: 1))
                    .glassEffect(glass, in: .circle)
                    .marqueeChromeShadow(shadow, isInk: marquee.isInk)
            case .rounded(let radius):
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(fill.opacity(liquidFillOpacity))
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder((stroke ?? marquee.hairline).opacity(0.65), lineWidth: 1)
                    }
                    .glassEffect(glass, in: .rect(cornerRadius: radius))
                    .marqueeChromeShadow(shadow, isInk: marquee.isInk)
            }
        } else {
            fallbackLiquidSurface
        }
    }

    @available(iOS 26.0, *)
    private var glass: Glass {
        let base = Glass.regular.tint((tint ?? fill).opacity(liquidTintOpacity))
        return interactive ? base.interactive() : base
    }

    private var liquidFillOpacity: Double {
        marquee.isInk ? 0.22 : 0.16
    }

    private var liquidTintOpacity: Double {
        marquee.isInk ? 0.38 : 0.22
    }

    @ViewBuilder
    private var fallbackLiquidSurface: some View {
        switch shape {
        case .capsule:
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(fill.opacity(0.12)))
                .overlay(Capsule().strokeBorder((stroke ?? marquee.hairline).opacity(0.75), lineWidth: 1))
                .marqueeChromeShadow(shadow, isInk: marquee.isInk)
        case .circle:
            Circle()
                .fill(.ultraThinMaterial)
                .overlay(Circle().fill(fill.opacity(0.12)))
                .overlay(Circle().strokeBorder((stroke ?? marquee.hairline).opacity(0.75), lineWidth: 1))
                .marqueeChromeShadow(shadow, isInk: marquee.isInk)
        case .rounded(let radius):
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(fill.opacity(0.12))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder((stroke ?? marquee.hairline).opacity(0.75), lineWidth: 1)
                }
                .marqueeChromeShadow(shadow, isInk: marquee.isInk)
        }
    }
}

private struct MarqueeChromeShadow: ViewModifier {
    let enabled: Bool
    let isInk: Bool
    var flatEdge: Color?

    func body(content: Content) -> some View {
        if enabled, let flatEdge {
            // Hard offset edge first, like the logo's flat drop, then a soft lift.
            content
                .shadow(color: flatEdge, radius: 0, y: 3)
                .shadow(color: .black.opacity(isInk ? 0.28 : 0.10), radius: 12, y: 6)
        } else {
            content.shadow(color: .black.opacity(enabled ? (isInk ? 0.34 : 0.14) : 0), radius: enabled ? 14 : 0, y: enabled ? 5 : 0)
        }
    }
}

private extension View {
    func marqueeChromeShadow(_ enabled: Bool, isInk: Bool, flatEdge: Color? = nil) -> some View {
        modifier(MarqueeChromeShadow(enabled: enabled, isInk: isInk, flatEdge: flatEdge))
    }
}

private struct MarqueePresentationBackgroundModifier: ViewModifier {
    @Environment(\.marquee) private var marquee

    func body(content: Content) -> some View {
        content.presentationBackground {
            // The background resolves the presenter's environment, not a palette set on the sheet content.
            MarqueePresentationBackground()
                .environment(\.marquee, marquee)
        }
    }
}

private struct MarqueePresentationBackground: View {
    @Environment(\.marquee) private var marquee
    @Environment(\.marqueeShellStyle) private var shellStyle

    var body: some View {
        if shellStyle == .liquidGlass {
            liquid
        } else {
            marquee.bgElevated
        }
    }

    @ViewBuilder
    private var liquid: some View {
        if #available(iOS 26.0, *) {
            Rectangle()
                .fill(marquee.bgElevated.opacity(0.24))
                .glassEffect(.regular.tint(marquee.bgElevated.opacity(0.32)), in: .rect(cornerRadius: 0))
        } else {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(marquee.bgElevated.opacity(0.18))
        }
    }
}

extension View {
    func marqueePresentationBackground() -> some View {
        modifier(MarqueePresentationBackgroundModifier())
    }
}
