import SwiftUI

// Uses the presenting Home or Libraries NavigationStack; do not nest another stack.
struct SettingsScreen: View {
    @StateObject private var vm = SettingsViewModel()

    var body: some View {
        MarqueeSettingsLayout(title: "Settings") {
            MarqueeSettingsHero(
                title: "Settings",
                subtitle: "Customize your sources, playback, and app experience."
            )

            MarqueeSettingsCard {
                MarqueeSettingsSection(
                    title: "Sources & Servers",
                    subtitle: "Media servers, cloud storage, and local files"
                )
                MarqueeSettingsNavRow(
                    title: "Sources & Servers",
                    subtitle: "Connect sources and manage each platform",
                    icon: "server.rack"
                ) {
                    SourcesHubScreen(vm: vm)
                }
            }

            MarqueeSettingsCard {
                MarqueeSettingsSection(
                    title: "Playback & Experience",
                    subtitle: "Quality, player engine, and appearance"
                )
                MarqueeSettingsNavRow(
                    title: "Playback",
                    subtitle: "Default quality and the video player",
                    icon: "play.circle.fill"
                ) {
                    SettingsPlaybackScreen(vm: vm)
                }
                MarqueeDivider()
                MarqueeSettingsNavRow(
                    title: "Appearance",
                    subtitle: "Theme, accent color, and shell style",
                    icon: "paintpalette.fill"
                ) {
                    SettingsAppearanceScreen()
                }
            }

            MarqueeSettingsCard {
                MarqueeSettingsSection(
                    title: "About",
                    subtitle: "Version, links, and support"
                )
                MarqueeSettingsNavRow(
                    title: "About",
                    subtitle: "App version, features, and Discord",
                    icon: "info.circle.fill",
                    iconColor: .blue
                ) {
                    SettingsAboutScreen()
                }
                MarqueeDivider()
                MarqueeSettingsNavRow(
                    title: "Tip Jar",
                    subtitle: "Support development — 100% optional",
                    icon: "heart.circle.fill",
                    iconColor: .pink
                ) {
                    TipJarScreen()
                }
            }
        }
    }
}
