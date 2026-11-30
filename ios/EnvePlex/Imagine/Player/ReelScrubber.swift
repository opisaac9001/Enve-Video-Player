import SwiftUI

struct ReelScrubber: View {
    let currentTimeMs: Int
    let durationMs: Int
    @Binding var isScrubbing: Bool
    @Binding var scrubMs: Double
    var ticks: [Double] = []
    var onScrubChanged: () -> Void
    var onSeek: (Int) -> Void
    var onScrubEnded: () -> Void

    @Environment(\.marquee) private var marquee

    var body: some View {
        let total = max(durationMs, 1)
        let displayMs = isScrubbing ? Int(scrubMs) : currentTimeMs
        HStack(spacing: 12) {
            Text(MarqueeFormat.clockMs(displayMs))
                .foregroundStyle(.white.opacity(0.85))
            bar(displayMs: displayMs, total: total)
            Text("-" + MarqueeFormat.clockMs(max(total - displayMs, 0)))
                .foregroundStyle(.white.opacity(0.55))
        }
        .font(.system(size: 12, weight: .semibold).monospacedDigit())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(MarqueeFormat.clockMs(displayMs)) of \(MarqueeFormat.clockMs(total))")
        .accessibilityAdjustableAction { direction in
            let step = 15_000
            switch direction {
            case .increment: onSeek(min(durationMs, currentTimeMs + step))
            case .decrement: onSeek(max(0, currentTimeMs - step))
            @unknown default: break
            }
        }
    }

    private func bar(displayMs: Int, total: Int) -> some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let progress = total > 0 ? min(max(Double(displayMs) / Double(total), 0), 1) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.28))
                Capsule().fill(marquee.ember).frame(width: progress * width)
                ForEach(ticks.filter { $0 > 0.005 && $0 < 0.995 }, id: \.self) { tick in
                    Rectangle()
                        .fill(Color.black.opacity(0.65))
                        .frame(width: 1.5)
                        .offset(x: width * tick)
                }
            }
            .clipShape(Capsule())
            .frame(height: isScrubbing ? 10 : 5)
            .frame(maxHeight: .infinity, alignment: .center)
            .animation(.easeInOut(duration: 0.15), value: isScrubbing)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isScrubbing = true
                        onScrubChanged()
                        let x = min(max(value.location.x, 0), width)
                        scrubMs = (x / width) * Double(total)
                    }
                    .onEnded { _ in
                        isScrubbing = false
                        onSeek(Int(scrubMs))
                        onScrubEnded()
                    }
            )
        }
        .frame(height: 30)
    }
}

extension MarqueeFormat {
    /// Millisecond clock with the old overlay's truncating-division semantics,
    /// so displayed times match the previous chrome exactly.
    static func clockMs(_ ms: Int) -> String {
        let s = ms / 1_000
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}
