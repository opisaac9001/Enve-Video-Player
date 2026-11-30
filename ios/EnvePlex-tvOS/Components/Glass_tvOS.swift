import SwiftUI

extension View {
    func enveGlass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(EnvePanel(shape: shape, tint: tint, interactive: interactive))
    }

    func woodBacked<S: Shape>(_ shape: S, depth: CGFloat = 6) -> some View {
        modifier(WoodBacking(shape: shape, depth: depth))
    }

    func dvdCase(cornerRadius: CGFloat) -> some View {
        modifier(DVDCaseFrame(cornerRadius: cornerRadius))
    }

    func posterFocusRim(cornerRadius: CGFloat) -> some View {
        modifier(PosterFocusRim(cornerRadius: cornerRadius))
    }
}

private struct EnvePanel<S: Shape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    @Environment(\.hearth) private var hearth
    @Environment(\.isFocused) private var isFocused

    private var lifted: Bool { interactive && isFocused }

    func body(content: Content) -> some View {
        content
            .background {
                shape.fill(hearth.bgElevated)
                    .overlay { if let tint { shape.fill(tint.opacity(0.24)) } }
                    .brightness(lifted ? 0.06 : 0)
            }
            .overlay {
                shape.stroke(lifted ? hearth.focusRing : hearth.outline, lineWidth: lifted ? 3 : 2)
            }
            .woodBacked(shape)
            .animation(.easeOut(duration: 0.15), value: lifted)
    }
}

private struct WoodBacking<S: Shape>: ViewModifier {
    let shape: S
    let depth: CGFloat
    @Environment(\.hearth) private var hearth

    func body(content: Content) -> some View {
        content.background {
            shape.fill(hearth.wood)
                .overlay { shape.stroke(hearth.outline, lineWidth: 2) }
                .offset(y: depth)
                .allowsHitTesting(false)
        }
    }
}

private struct DVDCaseFrame: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.hearth) private var hearth
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        let shell = RoundedRectangle(cornerRadius: cornerRadius + 4, style: .continuous)
        content
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(hearth.outline, lineWidth: 2)
            }
            .background {
                shell
                    .fill(isFocused ? hearth.ember : hearth.wood)
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(isFocused ? hearth.gold : hearth.rust)
                            .frame(width: 10)
                            .overlay(alignment: .trailing) {
                                Rectangle().fill(hearth.outline).frame(width: 2)
                            }
                    }
                    .clipShape(shell)
                    .overlay { shell.stroke(hearth.outline, lineWidth: 2.5) }
                    .padding(EdgeInsets(top: -6, leading: -14, bottom: -6, trailing: -6))
                    .allowsHitTesting(false)
            }
            .animation(.easeOut(duration: 0.2), value: isFocused)
    }
}

// Scale artwork and its label together to keep focus movement aligned.
struct PosterFocusScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Content(configuration: configuration)
    }

    private struct Content: View {
        @Environment(\.isFocused) private var isFocused
        let configuration: ButtonStyleConfiguration
        var body: some View {
            configuration.label
                .scaleEffect(isFocused ? 1.08 : 1)
                .animation(.easeOut(duration: 0.2), value: isFocused)
        }
    }
}

extension ButtonStyle where Self == PosterFocusScaleStyle {
    static var posterFocus: PosterFocusScaleStyle { PosterFocusScaleStyle() }
}

// Opacity fade rather than the system focus effect, so there's no materialize flash.
struct PosterFocusRim: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.isFocused) private var isFocused
    @Environment(\.hearth) private var hearth

    func body(content: Content) -> some View {
        content.overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(hearth.focusRing, lineWidth: 4)
                .opacity(isFocused ? 1 : 0)
                .animation(.easeOut(duration: 0.2), value: isFocused)
        }
    }
}
