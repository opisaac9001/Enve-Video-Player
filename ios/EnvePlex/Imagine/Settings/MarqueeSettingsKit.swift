import SwiftUI

struct MarqueeSettingsLayout<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    @Environment(\.marquee) private var marquee
    @Environment(\.bottomBarInset) private var bottomBarInset

    var body: some View {
        ZStack {
            marquee.bg.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    content()
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, bottomBarInset + 28)
                .marqueeReadable()
            }
        }
        // The hero is the visible heading; the nav bar stays empty so only the
        // back chevron shows on pushed screens.
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .tint(marquee.ember)
    }
}

struct MarqueeSettingsCard<Content: View>: View {
    @ViewBuilder var content: () -> Content

    @Environment(\.marquee) private var marquee

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background {
            MarqueeChrome(
                shape: .rounded(Marquee.radiusCard),
                fill: marquee.bgElevated,
                stroke: marquee.hairline,
                tint: marquee.bgElevated,
                interactive: false
            )
        }
    }
}

struct MarqueeSettingsHero: View {
    let title: String
    let subtitle: String?
    var badge: String?
    var trailing: AnyView?

    @Environment(\.marquee) private var marquee

    init(title: String, subtitle: String? = nil, badge: String? = nil, trailing: AnyView? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.badge = badge
        self.trailing = trailing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.marqueeDisplay(28))
                        .foregroundStyle(marquee.text)
                    if let subtitle {
                        Text(subtitle)
                            .font(.marqueeUI(14))
                            .foregroundStyle(marquee.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                if let trailing { trailing }
            }
            if let badge {
                HStack(spacing: 6) {
                    Circle()
                        .fill(marquee.ember)
                        .frame(width: 7, height: 7)
                    Text(badge)
                        .font(.marqueeUI(12, weight: .semibold))
                        .foregroundStyle(marquee.ember)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background {
                    MarqueeChrome(
                        shape: .capsule,
                        fill: marquee.emberSoft,
                        stroke: marquee.ember.opacity(0.4),
                        tint: marquee.ember,
                        interactive: false
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .padding(.top, 4)
        .padding(.bottom, 6)
    }
}

struct MarqueeSettingsSection: View {
    let title: String
    var subtitle: String?

    @Environment(\.marquee) private var marquee

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Overline(title)
            if let subtitle {
                Text(subtitle)
                    .font(.marqueeUI(13))
                    .foregroundStyle(marquee.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MarqueeIconCircle: View {
    let systemName: String
    var tint: Color?
    var size: CGFloat = 36

    @Environment(\.marquee) private var marquee

    var body: some View {
        ZStack {
            Circle()
                .fill((tint ?? marquee.ember).opacity(0.15))
                .overlay(Circle().strokeBorder((tint ?? marquee.ember).opacity(0.35), lineWidth: 1))
                .frame(width: size, height: size)
            Image(systemName: systemName)
                .font(.marqueeUI(size * 0.44, weight: .medium))
                .foregroundStyle(tint ?? marquee.ember)
        }
    }
}

struct MarqueeSettingsRowLabel: View {
    let title: String
    var subtitle: String?
    let icon: String
    var iconColor: Color?

    @Environment(\.marquee) private var marquee

    var body: some View {
        HStack(spacing: 14) {
            MarqueeIconCircle(systemName: icon, tint: iconColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.marqueeUI(15, weight: .medium))
                    .foregroundStyle(marquee.text)
                if let subtitle {
                    Text(subtitle)
                        .font(.marqueeUI(12))
                        .foregroundStyle(marquee.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct MarqueeSettingsNavRow<Destination: View>: View {
    let title: String
    var subtitle: String?
    let icon: String
    var iconColor: Color?
    @ViewBuilder let destination: () -> Destination

    @Environment(\.marquee) private var marquee

    var body: some View {
        NavigationLink(destination: destination()) {
            HStack {
                MarqueeSettingsRowLabel(title: title, subtitle: subtitle, icon: icon, iconColor: iconColor)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.marqueeUI(12, weight: .semibold))
                    .foregroundStyle(marquee.textTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct MarqueeSettingsActionRow: View {
    let title: String
    var subtitle: String?
    let icon: String
    var iconColor: Color?
    var role: ButtonRole?
    let action: () -> Void

    @Environment(\.marquee) private var marquee

    var body: some View {
        Button(role: role, action: action) {
            HStack {
                MarqueeSettingsRowLabel(
                    title: title,
                    subtitle: subtitle,
                    icon: icon,
                    iconColor: role == .destructive ? (iconColor ?? marquee.statusError) : iconColor
                )
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(role == .destructive ? marquee.statusError : marquee.text)
    }
}

struct MarqueeSettingsToggleRow: View {
    let title: String
    var subtitle: String?
    let icon: String
    @Binding var isOn: Bool

    @Environment(\.marquee) private var marquee

    var body: some View {
        Toggle(isOn: $isOn) {
            MarqueeSettingsRowLabel(title: title, subtitle: subtitle, icon: icon)
        }
        .tint(marquee.ember)
    }
}

struct MarqueeDivider: View {
    @Environment(\.marquee) private var marquee

    var body: some View {
        Rectangle()
            .fill(marquee.hairline)
            .frame(height: 1)
    }
}

/// Small status capsule ("Connected", "Owned", "Shared"…).
struct MarqueeStatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.marqueeUI(11, weight: .medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.35), lineWidth: 1))
    }
}
