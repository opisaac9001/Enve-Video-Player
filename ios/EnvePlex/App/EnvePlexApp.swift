import SwiftUI

@main
struct EnvePlexApp: App {
    @UIApplicationDelegateAdaptor(DownloadAppDelegate.self) private var appDelegate
    @StateObject private var themeManager = ThemeManager.shared

    init() {
        // Activate audio only during playback so browsing does not interrupt other apps.
        ProviderBootstrap.register()
        _ = PlexDownloadService.shared
        Self.configureGlobalAppearance()
    }

    // Keep system bars transparent behind the custom navigation chrome.
    @MainActor
    private static func configureGlobalAppearance() {
        UITabBar.appearance().isHidden = true

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithTransparentBackground()
        navAppearance.backgroundColor = .clear
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
    }

    var body: some Scene {
        WindowGroup {
            ImagineRootView()
                .environmentObject(themeManager)
                .environment(\.theme, themeManager)
        }
    }
}

final class DownloadAppDelegate: NSObject, UIApplicationDelegate {
    func applicationDidBecomeActive(_ application: UIApplication) {
        PlexDownloadService.shared.resumePendingDownloads()
        Task { await OfflineProgressSync.flush() }
    }

    func application(_ application: UIApplication,
                     handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        guard identifier == PlexDownloadService.backgroundSessionIdentifier else {
            completionHandler()
            return
        }
        PlexDownloadService.shared.handleBackgroundEvents(completion: completionHandler)
    }
}
