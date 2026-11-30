import SwiftUI

// `.sheet(item:)` needs Identifiable; ProviderType is unique by raw value.
extension ProviderType: Identifiable {
    var id: String { rawValue }
}

// UI-only brand color per provider (kept out of Core/ to honor the
// provider-agnostic rule). Used to tint the icon circle on source tiles.
extension ProviderType {
    var brandColor: Color {
        switch self {
        case .plex:       return Color(red: 0.96, green: 0.57, blue: 0.10) // Plex amber
        case .silo:       return Color(red: 0.18, green: 0.62, blue: 0.72) // Silo cyan
        case .jellyfin:   return Color(red: 0.47, green: 0.36, blue: 0.78) // Jellyfin purple
        case .emby:        return Color(red: 0.32, green: 0.71, blue: 0.36) // Emby green
        case .premiumize: return Color(red: 0.90, green: 0.18, blue: 0.18) // Premiumize red
        case .torbox:     return Color(red: 0.20, green: 0.55, blue: 0.95) // blue
        case .webdav:     return Color(red: 0.30, green: 0.64, blue: 0.78) // teal
        case .local:      return Color(red: 0.25, green: 0.55, blue: 0.95) // blue
        }
    }
}

// Shows a provider's brand logo when one is bundled (Plex, Jellyfin, Emby,
// Premiumize), otherwise its accent-tinted SF Symbol. Logos render at their
// own colors; the SF Symbol fallback uses the theme accent.
struct ProviderIcon: View {
    let type: ProviderType
    var size: CGFloat = 28

    @ObservedObject private var theme = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme
    private var colors: ColorSet { theme.colors(for: colorScheme) }

    var body: some View {
        if let asset = type.assetIconName {
            Image(asset)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: type.systemImage)
                .font(.system(size: size * 0.72))
                .foregroundStyle(colors.accent)
                .frame(width: size, height: size)
        }
    }
}

// One tappable tile in the inline source picker grid: a brand-tinted icon
// circle over a label, on a rounded card. Matches the Enve book player.
struct SourceTile: View {
    let type: ProviderType
    let action: () -> Void

    @ObservedObject private var theme = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme
    private var colors: ColorSet { theme.colors(for: colorScheme) }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(type.brandColor.opacity(0.12))
                        .frame(width: 60, height: 60)
                    if type.assetIconName != nil {
                        ProviderIcon(type: type, size: 34)
                    } else {
                        Image(systemName: type.systemImage)
                            .font(.system(size: 26, weight: .medium))
                            .foregroundStyle(type.brandColor)
                    }
                }
                Text(type.displayName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(colors.text)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(colors.cardBackground.opacity(0.6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(colors.text.opacity(0.05), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

// The full inline picker: category sub-headers + 2-column tile grid.
struct SourceTileGrid: View {
    let onSelect: (ProviderType) -> Void

    @ObservedObject private var theme = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme
    private var colors: ColorSet { theme.colors(for: colorScheme) }

    private let importFiles: [ProviderType] = [.local]
    private let mediaServers: [ProviderType] = [.plex, .silo, .jellyfin, .emby]
    private let networkStorage: [ProviderType] = [.webdav]

    var body: some View {
        VStack(spacing: 32) {
            category("Import Files", importFiles)
            category("Media Servers", mediaServers)
            category("Network Storage", networkStorage)
        }
    }

    private func category(_ title: String, _ types: [ProviderType]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title.uppercased())
                .font(.caption.weight(.bold))
                .foregroundStyle(colors.secondaryText)
                .padding(.leading, 4)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                ForEach(types, id: \.self) { type in
                    SourceTile(type: type) { onSelect(type) }
                }
            }
        }
    }
}
