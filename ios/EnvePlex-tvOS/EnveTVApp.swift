import SwiftUI

@main
struct EnveTVApp: App {
    @StateObject private var themeManager = ThemeManager.shared

    init() {
        AudioSession.configureForPlayback()
        ProviderBootstrap.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView_tvOS()
                .environmentObject(themeManager)
                .environment(\.theme, themeManager)
                .hearthRoot()
                .tint(themeManager.themeColor)
                .preferredColorScheme(resolvedColorScheme)
        }
    }

    private var resolvedColorScheme: ColorScheme? {
        switch themeManager.selectedTheme {
        case .system: return nil
        case .light:  return .light
        case .dark, .oled: return .dark
        }
    }
}
