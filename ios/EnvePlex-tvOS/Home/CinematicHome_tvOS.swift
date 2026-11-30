import SwiftUI
import UIKit

struct CinematicHome_tvOS: View {
    enum Kind {
        case continueWatching, recentlyAdded

        var overline: String {
            switch self {
            case .continueWatching: return "Continue Watching"
            case .recentlyAdded:    return "Recently Added"
            }
        }
    }

    let kind: Kind
    let items: [PlexHubItem]
    let backdropURL: (PlexHubItem) -> URL?
    let onPlay: (PlexHubItem) -> Void
    let onDetails: (PlexHubItem) -> Void
    let onRestart: (PlexHubItem) -> Void
    let onToggleWatched: (PlexHubItem) -> Void

    private enum Focus: Hashable {
        case primary
        case card(String)
    }

    @Environment(\.hearth) private var hearth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focus: Focus?
    @State private var selectedID: String?
    @State private var backdropID: String?

    private static let heroTextHeight: CGFloat = 250

    private var selectedItem: PlexHubItem? {
        items.first { $0.id == selectedID } ?? items.first
    }

    private var backdropItem: PlexHubItem? {
        items.first { $0.id == backdropID } ?? selectedItem
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Color.clear.frame(height: 130)
            if let item = selectedItem {
                heroText(item)
                    .id(item.id)
                    .transition(.opacity)
                    .frame(height: Self.heroTextHeight, alignment: .bottomLeading)
                    .padding(.horizontal, 60)
                heroActions(item)
                    .padding(.horizontal, 60)
                    .focusSection()
            }
            cardsRow
                .focusSection()
        }
        .frame(maxWidth: .infinity, alignment: .bottomLeading)
        .background(alignment: .top) { backdrop }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: selectedItem?.id)
        .onChange(of: focus) { _, newValue in
            if case .card(let id) = newValue { selectedID = id }
        }
        .task(id: selectedItem?.id) {
            guard backdropID != nil else {
                backdropID = selectedItem?.id
                return
            }
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            backdropID = selectedItem?.id
        }
    }

    private func heroActions(_ item: PlexHubItem) -> some View {
        HStack(spacing: 16) {
            if item.isPlayableDirectly {
                Button { onPlay(item) } label: {
                    Label(isResumable(item) ? "Resume" : "Play", systemImage: "play.fill")
                }
                .buttonStyle(.envePrimary)
                .focused($focus, equals: .primary)
                .accessibilityIdentifier("home.hero.play")

                Button { onDetails(item) } label: {
                    Label("Details", systemImage: "info.circle")
                }
                .buttonStyle(.enveSecondary)
                .accessibilityIdentifier("home.hero.details")
            } else {
                Button { onDetails(item) } label: {
                    Label("View Show", systemImage: "tv")
                }
                .buttonStyle(.envePrimary)
                .focused($focus, equals: .primary)
                .accessibilityIdentifier("home.hero.details")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func isResumable(_ item: PlexHubItem) -> Bool {
        (item.progressFraction ?? 0) > 0.01
    }

    private func heroText(_ item: PlexHubItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Overline_tvOS(kind.overline, color: hearth.ember)
            HeroTitleMarquee(text: item.title, color: hearth.text)
            if let meta = heroMeta(item), !meta.isEmpty {
                Text(meta)
                    .font(.hearthUI(24, weight: .medium))
                    .foregroundStyle(hearth.textSecondary)
                    .lineLimit(1)
            }
            if let summary = item.summary, !summary.isEmpty {
                Text(summary)
                    .font(.hearthUI(22))
                    .foregroundStyle(hearth.text.opacity(0.86))
                    .lineLimit(2)
                    .frame(maxWidth: 1000, alignment: .leading)
            }
        }
        .frame(maxWidth: 1100, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.hero.title")
    }

    private func heroMeta(_ item: PlexHubItem) -> String? {
        var parts: [String] = []
        if let subtitle = item.subtitle { parts.append(subtitle) }
        else if let year = item.year { parts.append(String(year)) }
        let genres = item.genres.prefix(2).joined(separator: ", ")
        if !genres.isEmpty { parts.append(genres) }
        return parts.joined(separator: "  ·  ")
    }

    private var cardsRow: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 30) {
                ForEach(items) { item in
                    Button {
                        if kind == .continueWatching { onPlay(item) } else { onDetails(item) }
                    } label: {
                        LandscapeCard_tvOS(
                            title: item.title,
                            subtitle: item.subtitle,
                            imageURL: backdropURL(item),
                            progress: item.progressFraction
                        )
                    }
                    .buttonStyle(.posterFocus)
                    .focused($focus, equals: .card(item.id))
                    .accessibilityIdentifier("home.card.\(item.id)")
                    .contextMenu {
                        if kind == .recentlyAdded, item.isPlayableDirectly {
                            Button { onPlay(item) } label: {
                                Label(isResumable(item) ? "Resume" : "Play", systemImage: "play.fill")
                            }
                        }
                        if kind == .continueWatching {
                            Button { onDetails(item) } label: {
                                Label("Details", systemImage: "info.circle")
                            }
                        }
                        if isResumable(item) {
                            Button { onRestart(item) } label: {
                                Label("Start Over", systemImage: "gobackward")
                            }
                        }
                        Button { onToggleWatched(item) } label: {
                            Label(
                                item.isWatched ? "Mark Unwatched" : "Mark Watched",
                                systemImage: item.isWatched ? "eye.slash" : "eye"
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 28)
        }
        .scrollClipDisabled()
        .background(alignment: .bottom) {
            ShelfLedge_tvOS()
                .padding(.horizontal, 40)
                .padding(.bottom, 6)
        }
    }

    private var backdrop: some View {
        ZStack {
            if let item = backdropItem, let url = backdropURL(item) {
                RemoteImage_tvOS(url: url) { hearth.bg }
                    .id(item.id)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: backdropItem?.id)
        .frame(maxWidth: .infinity, minHeight: 980)
        .clipped()
        // Scrims fade the art into the warm canvas and keep the left-hand text/actions legible.
        .overlay {
            ZStack {
                LinearGradient(
                    colors: [hearth.bg.opacity(0.45), .clear, hearth.bg.opacity(0.6), hearth.bg],
                    startPoint: .top, endPoint: .bottom
                )
                LinearGradient(
                    stops: [
                        .init(color: hearth.bg.opacity(0.88), location: 0),
                        .init(color: hearth.bg.opacity(0.5), location: 0.45),
                        .init(color: .clear, location: 0.8)
                    ],
                    startPoint: .leading, endPoint: .trailing
                )
            }
        }
        .ignoresSafeArea()
    }
}

extension PlexHubItem {
    var isPlayableDirectly: Bool {
        switch self {
        case .movie, .episode: return true
        case .show, .album: return false
        }
    }

    fileprivate var summary: String? {
        switch self {
        case .movie(let m):   return m.summary
        case .episode(let e): return e.summary
        case .show(let s):    return s.summary
        case .album:          return nil
        }
    }
}

struct LandscapeCard_tvOS: View {
    let title: String
    let subtitle: String?
    let imageURL: URL?
    var progress: Double? = nil

    @Environment(\.hearth) private var hearth
    private let width: CGFloat = 460
    private let height: CGFloat = 258

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottom) {
                RemoteImage_tvOS(url: imageURL) {
                    ZStack {
                        hearth.bgElevated
                        Image(systemName: "play.rectangle")
                            .font(.system(size: 44))
                            .foregroundStyle(hearth.textTertiary)
                    }
                }
                .frame(width: width, height: height)
                .clipped()

                if let progress, progress > 0.01, progress < 0.99 {
                    TVProgressBar_tvOS(fraction: progress)
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .dvdCase(cornerRadius: 14)
            .posterFocusRim(cornerRadius: 14)
            .shadow(color: .black.opacity(0.45), radius: 16, y: 12)

            Text(title)
                .font(.hearthUI(20, weight: .medium))
                .foregroundStyle(hearth.text)
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel([title, subtitle].compactMap { $0 }.joined(separator: ", "))
    }
}

private struct HeroTitleMarquee: View {
    let text: String
    let color: Color
    var fontSize: CGFloat = 76

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var containerWidth: CGFloat = 0
    @State private var textWidth: CGFloat = 0
    @State private var offset: CGFloat = 0

    private let endPad: CGFloat = 12
    private var font: Font { .system(size: fontSize, weight: .bold, design: .serif) }
    private var lineHeight: CGFloat { ceil(fontSize * 1.22) }

    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: lineHeight)
            .overlay(alignment: .leading) {
                line.offset(x: offset)
            }
            .clipped()
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear { setWidth(geo.size.width) }
                        .onChange(of: geo.size.width) { _, width in setWidth(width) }
                }
            )
            .onChange(of: text) { _, _ in restart() }
            .accessibilityLabel(text)
    }

    private var line: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .shadow(color: .black.opacity(0.6), radius: 14, y: 6)
    }

    private func setWidth(_ width: CGFloat) {
        guard containerWidth != width else { return }
        containerWidth = width
        restart()
    }

    private func restart() {
        textWidth = Self.measure(text, fontSize: fontSize)
        withAnimation(.none) { offset = 0 }
        let overflow = textWidth - containerWidth + endPad
        guard overflow > 4, containerWidth > 0, !reduceMotion else { return }
        let duration = max(3, Double(overflow) / 80)
        withAnimation(.easeInOut(duration: duration).delay(1.6).repeatForever(autoreverses: true)) {
            offset = -overflow
        }
    }

    private static func measure(_ text: String, fontSize: CGFloat) -> CGFloat {
        var uiFont = UIFont.systemFont(ofSize: fontSize, weight: .bold)
        if let descriptor = uiFont.fontDescriptor.withDesign(.serif) {
            uiFont = UIFont(descriptor: descriptor, size: fontSize)
        }
        return (text as NSString).size(withAttributes: [.font: uiFont]).width
    }
}
