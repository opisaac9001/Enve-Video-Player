import SwiftUI

struct SettingsAboutScreen: View {
    @Environment(\.marquee) private var marquee

    var body: some View {
        MarqueeSettingsLayout(title: "About") {
            MarqueeSettingsHero(
                title: "About",
                subtitle: "Enve Video Player — a cleaner way to watch your media."
            )

            MarqueeSettingsCard {
                MarqueeSettingsSection(title: "App Info")
                infoRow(title: "Version",
                        value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—",
                        icon: "number", color: .blue)
                MarqueeDivider()
                infoRow(title: "Build",
                        value: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—",
                        icon: "hammer.fill", color: marquee.ember)
                MarqueeDivider()
                infoRow(title: "Platform", value: "iPhone & iPad",
                        icon: "iphone.gen3", color: marquee.statusOK)
            }

            MarqueeSettingsCard {
                HStack(spacing: 12) {
                    Image("EnveLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 64, height: 64)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enve Video Player")
                            .font(.marqueeDisplay(18))
                            .foregroundStyle(marquee.text)
                        Text("Plex, Jellyfin, Emby, WebDAV, and local files")
                            .font(.marqueeUI(13))
                            .foregroundStyle(marquee.textSecondary)
                    }
                }
                Text("Enve Video Player is a multi-provider media client built for watching your library across Plex, Jellyfin, Emby, WebDAV-based cloud storage, and locally stored files — all from one app with a consistent OLED-dark design.")
                    .font(.marqueeUI(14))
                    .foregroundStyle(marquee.textSecondary)
                    .lineSpacing(2)
            }

            MarqueeSettingsCard {
                MarqueeSettingsSection(title: "Features")
                VStack(alignment: .leading, spacing: 12) {
                    featureRow(icon: "externaldrive.connected.to.line.below",
                               title: "Multi-Provider",
                               description: "Plex, Jellyfin, Emby, WebDAV, TorBox, Premiumize, and local files all in one app.")
                    featureRow(icon: "arrow.down.circle.fill",
                               title: "Downloads & Offline",
                               description: "Download movies and episodes to watch without a connection.")
                    featureRow(icon: "play.circle.fill",
                               title: "VLC + AVKit Playback",
                               description: "Native AVKit for HLS/MP4; VLC for MKV, AVI, and other containers.")
                    featureRow(icon: "magnifyingglass",
                               title: "Unified Search",
                               description: "Search across all connected servers and libraries at once.")
                    featureRow(icon: "paintpalette.fill",
                               title: "OLED Dark Design",
                               description: "Orange accent, pure-black OLED mode, and animated gradient backgrounds.")
                }
            }

            MarqueeSettingsCard {
                MarqueeSettingsSection(title: "Community")
                MarqueeSettingsActionRow(
                    title: "Discord",
                    subtitle: "discord.gg/nXtASwRkQy",
                    icon: "message.fill",
                    iconColor: Color(red: 0.345, green: 0.396, blue: 0.949)
                ) {
                    if let url = URL(string: "https://discord.gg/nXtASwRkQy") {
                        UIApplication.shared.open(url)
                    }
                }
            }
        }
    }

    private func infoRow(title: String, value: String, icon: String, color: Color) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color.opacity(0.15))
                    .frame(width: 32, height: 32)
                Image(systemName: icon)
                    .font(.marqueeUI(14, weight: .medium))
                    .foregroundStyle(color)
            }
            Text(title)
                .font(.marqueeUI(15, weight: .medium))
                .foregroundStyle(marquee.text)
            Spacer()
            Text(value)
                .font(.marqueeUI(14))
                .foregroundStyle(marquee.textSecondary)
        }
        .padding(.vertical, 4)
    }

    private func featureRow(icon: String, title: String, description: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(marquee.emberSoft)
                    .frame(width: 32, height: 32)
                Image(systemName: icon)
                    .font(.marqueeUI(14, weight: .medium))
                    .foregroundStyle(marquee.ember)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.marqueeUI(14, weight: .medium))
                    .foregroundStyle(marquee.text)
                Text(description)
                    .font(.marqueeUI(12))
                    .foregroundStyle(marquee.textSecondary)
                    .lineLimit(2)
            }
        }
    }
}
