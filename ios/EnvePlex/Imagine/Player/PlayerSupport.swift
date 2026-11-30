import SwiftUI
import AVKit
import MediaPlayer

// A backend-neutral track entry for the picker. VLC supplies its runtime indices;
// the AVKit path supplies server stream ids.
struct PlayerTrack: Identifiable, Hashable {
    let id: Int
    let name: String
}

// System volume for the player's swipe gesture. Writing through MPVolumeView's
// slider is the only supported way to set output volume; it also suppresses the
// system volume HUD (the chrome shows its own). The slider ignores writes for a
// beat after creation, hence the tiny dispatch delay.
@MainActor
enum SystemVolume {
    private static let volumeView = MPVolumeView()

    static var current: Float { AVAudioSession.sharedInstance().outputVolume }

    static func set(_ value: Float) {
        guard let slider = volumeView.subviews.first(where: { $0 is UISlider }) as? UISlider else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
            slider.value = value
        }
    }
}

// AVKit's AirPlay route picker, used inside the shared overlay.
struct AirPlayRoutePickerView: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.activeTintColor = .white
        v.tintColor = .white
        v.prioritizesVideoDevices = true
        v.backgroundColor = .clear
        return v
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct HardwareKeyboardPlaybackCapture: UIViewRepresentable {
    let onToggle: () -> Void
    let onSeek: (TimeInterval) -> Void

    func makeUIView(context: Context) -> HardwareKeyboardPlaybackView {
        let view = HardwareKeyboardPlaybackView()
        view.onToggle = onToggle
        view.onSeek = onSeek
        return view
    }

    func updateUIView(_ uiView: HardwareKeyboardPlaybackView, context: Context) {
        uiView.onToggle = onToggle
        uiView.onSeek = onSeek
    }
}

final class HardwareKeyboardPlaybackView: UIView {
    var onToggle: (() -> Void)?
    var onSeek: ((TimeInterval) -> Void)?

    override var canBecomeFirstResponder: Bool { true }

    override var keyCommands: [UIKeyCommand]? {
        let playPause = UIKeyCommand(
            input: " ",
            modifierFlags: [],
            action: #selector(togglePlayPause)
        )
        playPause.discoverabilityTitle = "Play/Pause"
        playPause.wantsPriorityOverSystemBehavior = true

        let rewind = UIKeyCommand(
            input: UIKeyCommand.inputLeftArrow,
            modifierFlags: [],
            action: #selector(rewind)
        )
        rewind.discoverabilityTitle = "Rewind 15 Seconds"
        rewind.wantsPriorityOverSystemBehavior = true

        let fastForward = UIKeyCommand(
            input: UIKeyCommand.inputRightArrow,
            modifierFlags: [],
            action: #selector(fastForward)
        )
        fastForward.discoverabilityTitle = "Forward 15 Seconds"
        fastForward.wantsPriorityOverSystemBehavior = true
        return [playPause, rewind, fastForward]
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        activate()
    }

    func activate() {
        guard window != nil, !isFirstResponder else { return }
        DispatchQueue.main.async { [weak self] in
            self?.becomeFirstResponder()
        }
    }

    @objc private func togglePlayPause() {
        onToggle?()
    }

    @objc private func rewind() {
        onSeek?(-15)
    }

    @objc private func fastForward() {
        onSeek?(15)
    }
}
