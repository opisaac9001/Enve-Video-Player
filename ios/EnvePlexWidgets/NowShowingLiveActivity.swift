#if canImport(ActivityKit)
import ActivityKit
import WidgetKit
import SwiftUI

private func remainingLabel(_ seconds: Int) -> String {
    let total = max(0, seconds)
    let h = total / 3600, m = (total % 3600) / 60
    if h > 0 { return "\(h)h \(m)m left" }
    return "\(m)m left"
}

private func nowShowingImage(_ file: String?) -> UIImage? {
    file.flatMap { SharedContinueWatchingStore.imageURL(for: $0) }
        .flatMap { UIImage(contentsOfFile: $0.path) }
}

struct NowShowingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NowShowingAttributes.self) { context in
            LockScreenView(context: context)
                .activityBackgroundTint(Color(hexValue: 0x0C0A09))
                .activitySystemActionForegroundColor(WidgetPalette.accent)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    poster(context.attributes.title, file: context.state.imageFile)
                        .frame(width: 42, height: 42)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(context.attributes.title)
                            .font(.widgetSerif(15))
                            .foregroundStyle(WidgetPalette.ink.text)
                            .lineLimit(1)
                        Text(remainingLabel(context.state.remainingSeconds))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(WidgetPalette.ink.textSecondary)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Image(systemName: context.state.isPlaying ? "play.fill" : "pause.fill")
                        .foregroundStyle(WidgetPalette.accent)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    WidgetFilmstrip(
                        progress: context.state.progress,
                        tint: WidgetPalette.accent,
                        trackFill: WidgetPalette.ink.trackFill
                    )
                    .padding(.top, 2)
                }
            } compactLeading: {
                Image(systemName: "film")
                    .foregroundStyle(WidgetPalette.accent)
            } compactTrailing: {
                Image(systemName: context.state.isPlaying ? "play.fill" : "pause.fill")
                    .foregroundStyle(WidgetPalette.accent)
            } minimal: {
                Image(systemName: context.state.isPlaying ? "play.fill" : "pause.fill")
                    .foregroundStyle(WidgetPalette.accent)
            }
            .widgetURL(URL(string: "enveplex://resume/\(context.attributes.ratingKey)"))
        }
    }

    private func poster(_ title: String, file: String?) -> some View {
        Group {
            if let image = nowShowingImage(file) {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    WidgetPalette.ink.bgElevated
                    Image(systemName: "film").foregroundStyle(WidgetPalette.ink.textSecondary)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<NowShowingAttributes>

    private var palette: WidgetPalette { WidgetPalette.ink }

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let image = nowShowingImage(context.state.imageFile) {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        palette.bgElevated
                        Image(systemName: "film").foregroundStyle(palette.textSecondary)
                    }
                }
            }
            .frame(width: 52, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Now Showing")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(1.4)
                        .foregroundStyle(palette.ember)
                    Spacer()
                    Image(systemName: context.state.isPlaying ? "play.fill" : "pause.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.ember)
                }
                Text(context.attributes.title)
                    .font(.widgetSerif(16))
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                WidgetFilmstrip(progress: context.state.progress, tint: palette.ember, trackFill: palette.trackFill)
                Text(remainingLabel(context.state.remainingSeconds))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .padding(14)
    }
}
#endif
