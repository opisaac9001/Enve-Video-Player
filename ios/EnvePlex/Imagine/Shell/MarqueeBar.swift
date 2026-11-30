import SwiftUI

struct MarqueeBar: View {
    @Binding var selectedTab: MarqueeTab
    var onHomeLongPress: () -> Void
    var onPillTap: (PlexHubItem) -> Void

    @Environment(\.marquee) private var marquee
    @Environment(\.marqueeShellStyle) private var shellStyle
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pillTint: Color?

    private var home: HomeViewModel { .shared }
    private var nowShowing: PlexHubItem? { home.onDeck.first }

    private static let contentHeight: CGFloat = 52
    private static let verticalPadding: CGFloat = 8
    private static let bottomMargin: CGFloat = 8
    private static let compactTabWidth: CGFloat = 36

    // The shell adds the safe area before publishing bottomBarInset.
    static var totalHeight: CGFloat {
        contentHeight + verticalPadding * 2 + bottomMargin
    }

    var body: some View {
        HStack(spacing: 0) {
            if let item = nowShowing {
                pill(item)
                    .transition(.move(edge: .leading).combined(with: .opacity))

                Rectangle()
                    .fill(marquee.outline)
                    .frame(width: 1.5, height: 28)
                    .padding(.leading, 8)
                    .padding(.trailing, 2)

                ForEach(MarqueeTab.allCases, id: \.self) { tab in
                    tabItem(tab, compact: true)
                }
            } else {
                ForEach(MarqueeTab.allCases, id: \.self) { tab in
                    tabItem(tab, compact: false)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, Self.verticalPadding)
        .background {
            MarqueeChrome(
                shape: .rounded(Marquee.radiusBar),
                fill: marquee.bgElevated,
                stroke: marquee.hairline,
                tint: marquee.bgElevated,
                shadow: true
            )
            .overlay {
                if shellStyle == .classic { dockLedge }
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: 560)
        .padding(.bottom, Self.bottomMargin)
        .sensoryFeedback(.selection, trigger: selectedTab)
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: nowShowing?.id)
    }

    private func tabItem(_ tab: MarqueeTab, compact: Bool) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            selectedTab = tab
        } label: {
            VStack(spacing: 3) {
                Image(systemName: isSelected ? tab.selectedGlyph : tab.glyph)
                    .font(.system(size: Marquee.scaled(compact ? 17 : 19)))
                    .symbolRenderingMode(.hierarchical)
                if !compact && dynamicTypeSize <= .xxxLarge {
                    Text(tab.title)
                        .font(.marqueeUI(9.5, weight: isSelected ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .foregroundStyle(isSelected ? marquee.ember : marquee.textSecondary)
            .frame(maxWidth: compact ? nil : .infinity)
            .frame(width: compact ? Self.compactTabWidth : nil, height: Self.contentHeight)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: Marquee.radiusInner, style: .continuous)
                        .fill(marquee.cream.opacity(marquee.isInk ? 0.10 : 0.55))
                        .overlay {
                            RoundedRectangle(cornerRadius: Marquee.radiusInner, style: .continuous)
                                .strokeBorder(marquee.ember.opacity(0.45), lineWidth: 1)
                        }
                        .padding(.horizontal, compact ? 0 : 4)
                        .padding(.vertical, 3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .simultaneousGesture(
            tab == .home
                ? LongPressGesture(minimumDuration: 0.5).onEnded { _ in onHomeLongPress() }
                : nil
        )
    }

    private var dockLedge: some View {
        RoundedRectangle(cornerRadius: Marquee.radiusBar, style: .continuous)
            .inset(by: Marquee.outlineWidth)
            .fill(marquee.wood)
            .mask(alignment: .bottom) {
                VStack(spacing: 0) {
                    Rectangle().fill(.clear)
                    Rectangle().frame(height: Self.verticalPadding - 2)
                }
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }

    // MARK: - Now-showing pill

    private func pill(_ item: PlexHubItem) -> some View {
        Button {
            onPillTap(item)
        } label: {
            HStack(spacing: 8) {
                VStack(spacing: 3) {
                    RemoteImage(url: pillArtURL(item)) {
                        ZStack {
                            marquee.bgSunken
                            Image(systemName: "play.rectangle")
                                .font(.marqueeUI(12))
                                .foregroundStyle(marquee.textTertiary)
                        }
                    }
                    .frame(width: 57, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(marquee.outline, lineWidth: 1)
                    }

                    Filmstrip(
                        progress: item.progressFraction ?? 0,
                        tint: pillTint ?? marquee.ember,
                        height: 2.5
                    )
                    .frame(width: 57)
                }

                VStack(alignment: .leading, spacing: 2) {
                    TickerText(
                        text: item.title,
                        size: 13,
                        color: marquee.text,
                        height: Marquee.scaled(17)
                    )
                    Text(pillCaption(item))
                        .font(.marqueeUI(11, weight: .medium))
                        .foregroundStyle(marquee.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "play.fill")
                    .font(.marqueeUI(15, weight: .semibold))
                    .foregroundStyle(pillTint ?? marquee.ember)
            }
            .padding(.leading, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Resume \(item.title), \(pillCaption(item))")
        .task(id: item.id) {
            pillTint = await AmbientColorStore.shared.resolve(id: item.id, artworkURL: pillArtURL(item))
        }
    }

    private func pillArtURL(_ item: PlexHubItem) -> URL? {
        home.imageURL(forItemID: item.id, path: item.wideArtKey, width: 200, height: 112)
    }

    private func pillCaption(_ item: PlexHubItem) -> String {
        switch item {
        case .movie(let m):
            if let off = m.viewOffsetMillis, let dur = m.durationMillis, dur > off {
                return MarqueeFormat.remaining(Double(dur - off) / 1000)
            }
        case .episode(let e):
            if let off = e.viewOffsetMillis, let dur = e.durationMillis, dur > off {
                return MarqueeFormat.remaining(Double(dur - off) / 1000)
            }
        case .show, .album:
            break
        }
        return item.subtitle ?? "Continue watching"
    }
}
