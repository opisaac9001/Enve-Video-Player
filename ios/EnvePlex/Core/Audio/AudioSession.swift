import AVFoundation

// Playback must ignore the silent switch and continue while the app is backgrounded.
@MainActor
enum AudioSession {
    static func configureForPlayback() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay, .allowBluetoothHFP, .allowBluetoothA2DP])
            try session.setActive(true, options: [])
        } catch {
            // Failing to configure is non-fatal — playback may still work via
            // the default category, just at lower volume and respecting silent.
        }
    }

    /// Releases the session when playback ends so other apps' audio (music,
    /// podcasts) can resume. `.notifyOthersOnDeactivation` is what prompts them.
    static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }
}
