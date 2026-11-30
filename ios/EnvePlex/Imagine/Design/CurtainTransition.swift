import SwiftUI

extension View {
    func curtainCover<Item: Identifiable, Cover: View>(
        item: Binding<Item?>,
        @ViewBuilder content: @escaping (Item) -> Cover
    ) -> some View {
        modifier(CurtainCover(item: item, cover: content))
    }
}

private struct CurtainCover<Item: Identifiable, Cover: View>: ViewModifier {
    @Binding var item: Item?
    @ViewBuilder var cover: (Item) -> Cover

    @State private var staged: Item?
    @State private var dimmed = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.marquee) private var marquee

    func body(content: Content) -> some View {
        content
            .overlay {
                marquee.bgSunken
                    .ignoresSafeArea()
                    .opacity(dimmed ? 1 : 0)
                    .allowsHitTesting(dimmed)
                    .animation(.easeIn(duration: 0.25), value: dimmed)
            }
            .fullScreenCover(item: $staged, onDismiss: { item = nil }) { staged in
                cover(staged)
            }
            .onChange(of: item?.id) { _, newID in
                if newID == nil {
                    staged = nil
                    dimmed = false
                } else if staged?.id != newID {
                    lowerCurtain()
                }
            }
    }

    private func lowerCurtain() {
        if reduceMotion {
            staged = item
            return
        }
        dimmed = true
        Task {
            try? await Task.sleep(for: .seconds(0.25))
            guard let item else {
                dimmed = false
                return
            }
            staged = item
            // Lift the dim once the cover fully owns the screen.
            try? await Task.sleep(for: .seconds(0.6))
            var lift = Transaction()
            lift.disablesAnimations = true
            withTransaction(lift) { dimmed = false }
        }
    }
}
