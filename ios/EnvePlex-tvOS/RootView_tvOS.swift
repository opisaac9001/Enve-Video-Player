import SwiftUI

// Auth gate for tvOS. Mirrors the iOS RootView state machine: the Plex PIN flow
// and the manual-server flow both end by writing a ServerConnection, after which
// `AuthViewModel.state` becomes `.authenticated` and the tab shell appears.
struct RootView_tvOS: View {
    @State private var auth = AuthViewModel.shared
    @State private var didChoosePlexProfile = false

    var body: some View {
        Group {
#if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-EnveDebugPlayer") {
                DebugVideoPlayerHarness_tvOS()
            } else {
                authRoot
            }
#else
            authRoot
#endif
        }
        .onChange(of: isAuthenticated) { _, authenticated in
            if !authenticated {
                didChoosePlexProfile = false
            }
        }
    }

    @ViewBuilder
    private var authRoot: some View {
        switch auth.state {
        case .checking:
            ZStack {
                DynamicBackground_tvOS()
                ProgressView()
                    .scaleEffect(1.6)
            }
        case .signedOut:
            WelcomeView_tvOS()
        case .signingIn(let url, let code):
            PlexLoginView_tvOS(authURL: url, pinCode: code)
        case .pickingServer(let servers):
            PlexServerPickerView_tvOS(servers: servers)
        case .authenticated:
            if PlexAuthStore.shared.isAuthenticated && !didChoosePlexProfile {
                PlexProfilePickerView_tvOS {
                    didChoosePlexProfile = true
                }
            } else {
                MainTabView_tvOS()
            }
        }
    }

    private var isAuthenticated: Bool {
        if case .authenticated = auth.state { return true }
        return false
    }
}
