import SwiftUI

struct DownloadButtonIcon: View {
    let download: PlexDownload?
    let accent: Color

    var body: some View {
        ZStack {
            switch download?.status {
            case .completed:
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(accent)
            case .downloading, .pending:
                ZStack {
                    Circle()
                        .stroke(accent.opacity(0.25), lineWidth: 2.5)
                        .frame(width: 26, height: 26)
                    Circle()
                        .trim(from: 0, to: max(0.02, download?.progress ?? 0))
                        .stroke(accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .frame(width: 26, height: 26)
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.2), value: download?.progress)
                    Image(systemName: "stop.fill")
                        .font(.caption2)
                        .foregroundStyle(accent)
                }
                .frame(width: 28, height: 28)
            case .failed:
                Image(systemName: "exclamationmark.arrow.circlepath")
                    .font(.title2)
                    .foregroundStyle(.red)
            case .none:
                Image(systemName: "arrow.down.circle")
                    .font(.title2)
                    .foregroundStyle(accent)
            }
        }
        .frame(width: 32, height: 32)
    }
}
