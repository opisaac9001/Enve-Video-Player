import SwiftUI

// Plex PIN/link-code sign-in for tvOS. AuthViewModel.startSignIn() already issued
// the PIN and is polling plex.tv in the background; this view just surfaces the
// code and the plex.tv/link instructions. When the user links, AuthViewModel
// flips to `.pickingServer` / `.authenticated` and RootView swaps us out.
struct PlexLoginView_tvOS: View {
    let authURL: URL
    let pinCode: String
    @State private var auth = AuthViewModel.shared

    var body: some View {
        ZStack {
            DynamicBackground_tvOS()

            HStack(spacing: 48) {
                VStack(alignment: .leading, spacing: 18) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .fill(ThemeManager.shared.themeColor.opacity(0.16))
                            .frame(width: 120, height: 120)
                        Image(systemName: "play.tv")
                            .font(.system(size: 60, weight: .medium))
                            .foregroundStyle(ThemeManager.shared.themeColor)
                    }

                    Text("Link your Plex account")
                        .font(.hearthDisplay(56))
                    Text("On your phone or computer, open Plex and approve this Apple TV session.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 700, alignment: .leading)

                    VStack(alignment: .leading, spacing: 14) {
                        stepRow("Open [plex.tv/link](https://plex.tv/link) or the Plex app", systemImage: "1.circle.fill")
                        stepRow("Sign in to the same Plex account you want here", systemImage: "2.circle.fill")
                        stepRow("Enter the code shown on the right", systemImage: "3.circle.fill")
                    }
                    .padding(.top, 12)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: 24) {
                    VStack(spacing: 12) {
                        Text("plex.tv/link")
                            .font(.system(size: 36, weight: .semibold, design: .rounded))
                        Text(pinCode)
                            .font(.system(size: 88, weight: .bold, design: .monospaced))
                            .tracking(10)
                            .foregroundStyle(ThemeManager.shared.themeColor)
                            .lineLimit(1)
                            .fixedSize()
                    }

                    HStack(spacing: 12) {
                        ProgressView().controlSize(.small)
                        Text("Waiting for approval…")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }

                    Button("Cancel") { auth.cancelSignIn() }
                        .buttonStyle(.enveSecondary)
                }
                .frame(width: 430)
                .padding(.horizontal, 30)
                .padding(.vertical, 42)
                .enveGlass(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .stroke(.white.opacity(0.06), lineWidth: 1)
                }
            }
            .frame(maxWidth: 1320)
            .padding(.horizontal, 84)
            .padding(.vertical, 70)
        }
    }

    private func stepRow(_ text: LocalizedStringKey, systemImage: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: systemImage)
                .foregroundStyle(ThemeManager.shared.themeColor)
                .frame(width: 36)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.title3)
        .frame(maxWidth: 700, alignment: .leading)
    }
}
