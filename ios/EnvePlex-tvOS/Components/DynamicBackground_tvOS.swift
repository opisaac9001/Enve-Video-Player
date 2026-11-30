import SwiftUI

struct DynamicBackground_tvOS: View {
    @State private var animate = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hearth) private var hearth
    @ObservedObject private var theme = ThemeManager.shared

    private var drifting: Bool { animate && !reduceMotion }

    var body: some View {
        ZStack {
            hearth.bg

            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                ZStack {
                    Circle()
                        .fill(hearth.ember.opacity(isLight ? 0.10 : 0.14))
                        .frame(width: w * 0.8)
                        .blur(radius: 140)
                        .offset(x: drifting ? w * 0.18 : w * 0.30,
                                y: drifting ? -h * 0.10 : -h * 0.18)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 30).repeatForever(autoreverses: true), value: drifting)

                    Circle()
                        .fill(hearth.rust.opacity(isLight ? 0.06 : 0.12))
                        .frame(width: w * 0.75)
                        .blur(radius: 150)
                        .offset(x: drifting ? -w * 0.10 : -w * 0.22,
                                y: drifting ? h * 0.18 : h * 0.28)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 38).repeatForever(autoreverses: true), value: drifting)
                }
                .frame(width: w, height: h)
                .clipped()
                .drawingGroup()
            }
        }
        .ignoresSafeArea()
        .onAppear { animate = true }
        .onChange(of: scenePhase) { _, phase in animate = (phase == .active) }
    }

    private var isLight: Bool {
        switch theme.selectedTheme {
        case .system: return colorScheme == .light
        case .light: return true
        case .dark, .oled: return false
        }
    }
}

struct TopGlow_tvOS: View {
    @Environment(\.hearth) private var hearth
    var body: some View {
        LinearGradient(colors: [hearth.ember.opacity(0.14), .clear], startPoint: .top, endPoint: .bottom)
            .frame(height: 320)
            .allowsHitTesting(false)
            .ignoresSafeArea()
    }
}

struct ShelfHeader_tvOS: View {
    let title: String
    @Environment(\.hearth) private var hearth
    var body: some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 3)
                .fill(hearth.ember)
                .overlay { RoundedRectangle(cornerRadius: 3).stroke(hearth.outline, lineWidth: 1.5) }
                .frame(width: 8, height: 26)
            Text(title)
                .font(.hearthDisplay(26, weight: .semibold))
                .foregroundStyle(hearth.text)
                .lineLimit(1)
            Spacer()
        }
        .frame(height: 26)
    }
}

// Draw outside layout to preserve remote-focus geometry.
struct ShelfLedge_tvOS: View {
    @Environment(\.hearth) private var hearth
    var body: some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(hearth.wood)
            .overlay(alignment: .top) {
                Capsule()
                    .fill(hearth.rust)
                    .frame(height: 3)
                    .padding(.horizontal, 22)
                    .padding(.top, 4)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(hearth.outline, lineWidth: 2)
            }
            .frame(height: 14)
            .shadow(color: .black.opacity(0.3), radius: 10, y: 6)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
