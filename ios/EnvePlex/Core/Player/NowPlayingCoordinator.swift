import Foundation
import MediaPlayer
import UIKit

@MainActor
final class NowPlayingCoordinator {
    static let shared = NowPlayingCoordinator()
    private init() {}

    private weak var activeTarget: (any RemoteCommandTarget)?
    private var lastArtworkURL: URL?
    private var artworkCache: [URL: UIImage] = [:]
    private let session = URLSession.makeMediaSession(timeoutRequest: 15, timeoutResource: 30)

    func setActive(_ target: any RemoteCommandTarget) {
        activeTarget = target
        UIApplication.shared.beginReceivingRemoteControlEvents()
        armCommands()
        let center = MPRemoteCommandCenter.shared()
        center.skipForwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.preferredIntervals = [15]
    }

    func resignIfActive(_ target: any RemoteCommandTarget) {
        if activeTarget === target { activeTarget = nil }
    }

    func updateNowPlaying(_ info: NowPlayingInfo) {
        var dict: [String: Any] = [
            MPMediaItemPropertyTitle: info.title,
            MPNowPlayingInfoPropertyPlaybackRate: info.rate,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: info.elapsed,
        ]
        if let artist = info.artist { dict[MPMediaItemPropertyArtist] = artist }
        if let duration = info.duration { dict[MPMediaItemPropertyPlaybackDuration] = duration }
        let center = MPNowPlayingInfoCenter.default()
        // Keep any artwork already attached while we update times.
        if let existing = center.nowPlayingInfo?[MPMediaItemPropertyArtwork] {
            dict[MPMediaItemPropertyArtwork] = existing
        }
        center.nowPlayingInfo = dict
        center.playbackState = info.rate > 0 ? .playing : .paused

        if let url = info.artworkURL, url != lastArtworkURL || center.nowPlayingInfo?[MPMediaItemPropertyArtwork] == nil {
            lastArtworkURL = url
            loadArtwork(from: url)
        }
    }

    func clearNowPlaying(if target: any RemoteCommandTarget) {
        guard activeTarget === target || activeTarget == nil else { return }
        lastArtworkURL = nil
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = nil
        center.playbackState = .stopped
    }

    private func loadArtwork(from url: URL) {
        if let cached = artworkCache[url] { attachArtwork(cached); return }
        Task { [weak self] in
            guard let self,
                  let data = try? await session.data(from: url).0,
                  let image = UIImage(data: data) else { return }
            artworkCache[url] = image
            if lastArtworkURL == url { attachArtwork(image) }
        }
    }

    private func attachArtwork(_ image: UIImage) {
        // MediaPlayer invokes this handler on a background queue, so it must be a
        // non-isolated @Sendable closure — a main-actor closure traps off-thread.
        let handler: @Sendable (CGSize) -> UIImage = { _ in image }
        let artwork = MPMediaItemArtwork(boundsSize: image.size, requestHandler: handler)
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPMediaItemPropertyArtwork] = artwork
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func armCommands() {
        let center = MPRemoteCommandCenter.shared()
        for command in [
            center.playCommand, center.pauseCommand, center.togglePlayPauseCommand,
            center.nextTrackCommand, center.previousTrackCommand,
            center.skipForwardCommand, center.skipBackwardCommand,
            center.changePlaybackPositionCommand,
        ] {
            command.removeTarget(nil)
            command.isEnabled = true
        }

        center.playCommand.addTarget { [weak self] _ in self?.run { $0.remotePlay() } ?? .noActionableNowPlayingItem }
        center.pauseCommand.addTarget { [weak self] _ in self?.run { $0.remotePause() } ?? .noActionableNowPlayingItem }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in self?.run { $0.remoteToggle() } ?? .noActionableNowPlayingItem }
        center.nextTrackCommand.addTarget { [weak self] _ in self?.run { $0.remoteNext() } ?? .noActionableNowPlayingItem }
        center.previousTrackCommand.addTarget { [weak self] _ in self?.run { $0.remotePrevious() } ?? .noActionableNowPlayingItem }
        center.skipForwardCommand.addTarget { [weak self] _ in self?.run { $0.remoteSkip(by: 15) } ?? .noActionableNowPlayingItem }
        center.skipBackwardCommand.addTarget { [weak self] _ in self?.run { $0.remoteSkip(by: -15) } ?? .noActionableNowPlayingItem }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self, let target = self.activeTarget,
                  let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            target.remoteSeek(to: e.positionTime)
            return .success
        }
    }

    private func run(_ action: (any RemoteCommandTarget) -> Void) -> MPRemoteCommandHandlerStatus {
        guard let target = activeTarget else { return .noActionableNowPlayingItem }
        action(target)
        return .success
    }
}

@MainActor
protocol RemoteCommandTarget: AnyObject {
    func remotePlay()
    func remotePause()
    func remoteToggle()
    func remoteNext()
    func remotePrevious()
    func remoteSkip(by seconds: TimeInterval)
    func remoteSeek(to positionTime: TimeInterval)
}

struct NowPlayingInfo {
    var title: String
    var artist: String?
    var duration: TimeInterval?
    var elapsed: TimeInterval
    var rate: Double
    var artworkURL: URL?
}
