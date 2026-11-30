import SwiftUI

// Wrapping this auth switch in Group recreates the tab shell and loses its state.
struct ImagineRootView: View {
    @State private var auth = AuthViewModel.shared
    @ObservedObject private var theme = ThemeManager.shared
    @AppStorage(MarqueeShellStyle.storageKey) private var shellStyleRaw = MarqueeShellStyle.classic.rawValue

    var body: some View {
        switch auth.state {
        case .checking:
            MarqueeBootView()
                .modifier(MarqueeShellEnvironment(theme: theme, shellStyleRaw: shellStyleRaw))
        case .signedOut:
            SignInScreen()
                .modifier(MarqueeShellEnvironment(theme: theme, shellStyleRaw: shellStyleRaw))
        case .signingIn(let url, let code):
            SignInProgressScreen(pinCode: code, authURL: url)
                .modifier(MarqueeShellEnvironment(theme: theme, shellStyleRaw: shellStyleRaw))
        case .pickingServer(let servers):
            ServerPickerScreen(servers: servers)
                .modifier(MarqueeShellEnvironment(theme: theme, shellStyleRaw: shellStyleRaw))
        case .authenticated:
            ImagineShellView(
                initialTab: Self.debugInitialTab ?? .home,
                presentSettingsOnLaunch: Self.debugPresentsSettings
            )
                .modifier(MarqueeShellEnvironment(theme: theme, shellStyleRaw: shellStyleRaw))
        }
    }

    /// DEBUG launch-arg router for headless screenshots:
    /// `simctl launch <udid> com.enveplex.EnvePlex -imagineScreen libraries`
    static var debugInitialTab: MarqueeTab? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-imagineScreen"), args.indices.contains(index + 1) else {
            return nil
        }
        return MarqueeTab.allCases.first { $0.debugName == args[index + 1] }
        #else
        return nil
        #endif
    }

    /// Settings is no longer a tab; `-imagineScreen settings` presents it as a
    /// full-screen cover over the home tab so headless screenshots still work.
    static var debugPresentsSettings: Bool {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-imagineScreen"), args.indices.contains(index + 1) else {
            return false
        }
        return args[index + 1] == "settings"
        #else
        return false
        #endif
    }
}

/// Shared per-branch environment: Marquee palette, shell style, color scheme,
/// accent tint. Applied per switch-branch (not around the switch) to preserve
/// branch identity.
private struct MarqueeShellEnvironment: ViewModifier {
    let theme: ThemeManager
    let shellStyleRaw: String

    func body(content: Content) -> some View {
        content
            .marqueeRoot()
            .environment(\.marqueeShellStyle, MarqueeShellStyle(rawValue: shellStyleRaw) ?? .classic)
            .preferredColorScheme(resolvedColorScheme)
            .tint(theme.themeColor)
    }

    private var resolvedColorScheme: ColorScheme? {
        switch theme.selectedTheme {
        case .system: return nil
        case .light: return .light
        case .dark, .oled: return .dark
        }
    }
}

/// Launch gate: a dark room with a faint ember glow while the keychain wakes.
private struct MarqueeBootView: View {
    @Environment(\.marquee) private var marquee

    var body: some View {
        ZStack {
            marquee.bg.ignoresSafeArea()
            ScreenGlow(tint: marquee.ember, isBreathing: false, intensity: 0.4)
                .ignoresSafeArea()
            ProgressView()
                .tint(marquee.ember)
        }
    }
}
