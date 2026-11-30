import SwiftUI

/// Switches the active Silo profile on an existing connection, verifying the
/// profile PIN when one is set.
struct SiloProfileSwitcherScreen: View {
    let connection: ServerConnection

    @Environment(\.dismiss) private var dismiss
    @Environment(\.marquee) private var marquee

    @State private var profiles: [SiloProfile] = []
    @State private var selectedProfile: SiloProfile?
    @State private var pin = ""
    @State private var isLoading = true
    @State private var isBusy = false
    @State private var errorMessage: String?

    private var provider: SiloMediaProvider? {
        ProviderRegistry.shared.mediaProvider(for: connection) as? SiloMediaProvider
    }

    var body: some View {
        NavigationStack {
            MarqueeSettingsLayout(title: "Silo Profile") {
                MarqueeSettingsHero(
                    title: "Switch Profile",
                    subtitle: "Choose the Silo profile this device watches as."
                )
                if isLoading {
                    MarqueeSettingsCard {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Loading profiles...")
                                .font(.marqueeUI(14))
                                .foregroundStyle(marquee.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                } else {
                    profilesCard
                }
                if let errorMessage { MarqueeConnectErrorBanner(message: errorMessage) }
                if selectedProfile?.hasPIN == true {
                    MarqueeConnectButton(
                        title: "Unlock",
                        isBusy: isBusy,
                        isDisabled: isBusy || pin.isEmpty,
                        action: { Task { await applySelection() } }
                    )
                }
            }
            .navigationTitle("Silo Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(marquee.ember)
                }
            }
        }
        .task { await loadProfiles() }
    }

    private var profilesCard: some View {
        MarqueeSettingsCard {
            ForEach(Array(profiles.enumerated()), id: \.element.id) { index, profile in
                if index > 0 { MarqueeDivider() }
                profileRow(profile)
            }
            if selectedProfile?.hasPIN == true {
                MarqueeDivider()
                MarqueeConnectField(
                    label: "Profile PIN",
                    text: $pin,
                    isSecure: true,
                    keyboard: .numberPad,
                    icon: "lock"
                )
                .padding(.top, 6)
            }
        }
    }

    private func profileRow(_ profile: SiloProfile) -> some View {
        let isActive = profile.id == provider?.currentProfileID
        return Button {
            errorMessage = nil
            pin = ""
            selectedProfile = profile
            if !profile.hasPIN {
                Task { await applySelection() }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: profile.hasPIN ? "lock.circle" : "person.circle")
                    .font(.system(size: Marquee.scaled(22)))
                    .foregroundStyle(isActive || selectedProfile == profile ? marquee.ember : marquee.textSecondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name)
                        .font(.marqueeUI(15, weight: .medium))
                        .foregroundStyle(marquee.text)
                    if isActive {
                        Text("Current")
                            .font(.marqueeUI(12))
                            .foregroundStyle(marquee.textSecondary)
                    } else if profile.isPrimary {
                        Text("Primary")
                            .font(.marqueeUI(12))
                            .foregroundStyle(marquee.textSecondary)
                    }
                }
                Spacer()
                if selectedProfile == profile {
                    Image(systemName: "checkmark")
                        .foregroundStyle(marquee.ember)
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
    }

    private func loadProfiles() async {
        guard let provider else {
            errorMessage = "Silo connection unavailable."
            isLoading = false
            return
        }
        do {
            profiles = try await provider.fetchProfiles()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func applySelection() async {
        guard let provider, let selectedProfile else { return }
        errorMessage = nil
        isBusy = true
        defer { isBusy = false }
        do {
            try await provider.selectProfile(selectedProfile, pin: selectedProfile.hasPIN ? pin : nil)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
