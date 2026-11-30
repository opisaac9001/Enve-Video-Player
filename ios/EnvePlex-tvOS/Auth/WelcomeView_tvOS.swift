import SwiftUI

struct WelcomeView_tvOS: View {
    @State private var auth = AuthViewModel.shared
    @Environment(\.hearth) private var hearth

    var body: some View {
        NavigationStack {
            ZStack {
                DynamicBackground_tvOS()

                HStack(spacing: 72) {
                    VStack(alignment: .leading, spacing: 26) {
                        EnveLogoMark_tvOS(size: 160)
                            .background(alignment: .bottom) {
                                ShelfLedge_tvOS()
                                    .frame(width: 220)
                                    .offset(y: 22)
                            }

                        VStack(alignment: .leading, spacing: 14) {
                            Overline_tvOS("Movies & TV Shows", color: hearth.ember)
                            Text("Enve Video Player")
                                .font(.hearthDisplay(68))
                                .foregroundStyle(hearth.text)
                            Text("Connect Plex, Jellyfin, Emby, and Silo in one place.")
                                .font(.title3)
                                .foregroundStyle(hearth.textSecondary)
                                .frame(maxWidth: 760, alignment: .leading)
                            Text("Sources power Home, Libraries, and Search after they connect.")
                                .font(.callout)
                                .foregroundStyle(hearth.textTertiary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(spacing: 22) {
                        Button {
                            Task { await auth.startSignIn() }
                        } label: {
                            actionTile(
                                title: "Sign in with Plex",
                                subtitle: "Fastest path if Plex is your main server",
                                systemImage: "play.tv"
                            )
                        }
                        .buttonStyle(.card)

                        NavigationLink {
                            AddSourceView_tvOS()
                        } label: {
                            actionTile(
                                title: "Add a different source",
                                subtitle: "Jellyfin, Emby, or Silo",
                                systemImage: "plus.circle"
                            )
                        }
                        .buttonStyle(.card)
                    }
                    .frame(width: 520)
                }
                .frame(maxWidth: 1320)
                .padding(.horizontal, 84)
                .padding(.vertical, 80)
            }
        }
    }

    private func actionTile(title: String, subtitle: String, systemImage: String) -> some View {
        HStack(spacing: 20) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(hearth.ember)
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(hearth.outline, lineWidth: 2)
                    }
                    .frame(width: 72, height: 72)
                Image(systemName: systemImage)
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(hearth.readableOnEmber)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(hearth.text)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(hearth.textSecondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 16)
        }
        .padding(24)
        .frame(width: 520, alignment: .leading)
        .frame(minHeight: 138, alignment: .leading)
        .enveGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
