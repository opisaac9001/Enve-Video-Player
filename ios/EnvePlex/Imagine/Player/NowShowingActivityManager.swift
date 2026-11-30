import Foundation
import UIKit

#if canImport(ActivityKit)
import ActivityKit
#endif

// Keep ActivityKit ownership outside the view model shared with tvOS.
@MainActor
final class NowShowingActivityManager {
    static let shared = NowShowingActivityManager()
    private init() {}

    private static let imageFile = "nowshowing.jpg"

    #if canImport(ActivityKit)
    private var activity: Activity<NowShowingAttributes>?
    private var artworkKey: String?

    var isSupported: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    /// Starts (or restarts) the activity for a newly presented item. Idempotent
    /// per ratingKey — re-presenting the same item just refreshes it.
    func start(title: String, subtitle: String, ratingKey: String, progress: Double, remainingSeconds: Int, artworkURL: URL?) {
        guard isSupported else { return }
        if activity?.attributes.ratingKey == ratingKey { return }
        end()

        writeArtwork(from: artworkURL, key: ratingKey)
        let attributes = NowShowingAttributes(title: title, subtitle: subtitle, ratingKey: ratingKey)
        let state = NowShowingAttributes.ContentState(
            progress: progress,
            isPlaying: true,
            remainingSeconds: remainingSeconds,
            imageFile: artworkURL == nil ? nil : Self.imageFile
        )
        activity = try? Activity.request(
            attributes: attributes,
            content: .init(state: state, staleDate: nil)
        )
    }

    func update(progress: Double, isPlaying: Bool, remainingSeconds: Int) {
        guard let activity else { return }
        let state = NowShowingAttributes.ContentState(
            progress: progress,
            isPlaying: isPlaying,
            remainingSeconds: remainingSeconds,
            imageFile: activity.content.state.imageFile
        )
        // Activity is thread-safe but not Sendable; the update runs off the main
        // actor, so hand it a local reference explicitly.
        nonisolated(unsafe) let target = activity
        Task { await target.update(.init(state: state, staleDate: nil)) }
    }

    func end() {
        guard let activity else { return }
        self.activity = nil
        artworkKey = nil
        nonisolated(unsafe) let target = activity
        Task { await target.end(nil, dismissalPolicy: .immediate) }
    }

    private func writeArtwork(from url: URL?, key: String) {
        guard let url,
              let dest = SharedContinueWatchingStore.containerURL?.appendingPathComponent(Self.imageFile) else { return }
        artworkKey = key
        Task.detached(priority: .utility) {
            guard let data = try? await URLSession.makeMediaSession().data(from: url).0,
                  let image = UIImage(data: data) else { return }
            let resized = Self.downsample(image, maxWidth: 300)
            try? resized.jpegData(compressionQuality: 0.85)?.write(to: dest)
        }
    }

    private nonisolated static func downsample(_ image: UIImage, maxWidth: CGFloat) -> UIImage {
        guard image.size.width > maxWidth else { return image }
        let scale = maxWidth / image.size.width
        let size = CGSize(width: maxWidth, height: image.size.height * scale)
        return UIGraphicsImageRenderer(size: size).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
    #else
    var isSupported: Bool { false }
    func start(title: String, subtitle: String, ratingKey: String, progress: Double, remainingSeconds: Int, artworkURL: URL?) {}
    func update(progress: Double, isPlaying: Bool, remainingSeconds: Int) {}
    func end() {}
    #endif
}
