import SwiftUI

@main
struct PlayerControlsFixtureApp: App {
    var body: some Scene {
        WindowGroup { PlayerControlsFixtureView() }
    }
}

private struct PlayerControlsFixtureView: View {
    @State private var playing = false
    private let useVLC = ProcessInfo.processInfo.arguments.contains("-useVLC")

    var body: some View {
        Button("Play fixture") { playing = true }
            .fullScreenCover(isPresented: $playing) {
                FilePlayerScreen(
                    source: PlaybackSource(
                        url: Bundle.main.url(forResource: "playback", withExtension: "mp4")!,
                        container: useVLC ? "mkv" : "mp4"
                    ),
                    title: "Playback controls regression"
                )
                .marqueeRoot()
            }
    }
}
